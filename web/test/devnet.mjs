// Staked matches on devnet, through the same client the web build uses. Nothing
// here moves the bot or asks for a payout: the crank has to.
// Usage: node test/devnet.mjs [bot|friend|abandon]
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { Keypair, LAMPORTS_PER_SOL, SystemProgram } from "@solana/web3.js";
import { Client } from "../src/client.js";
import { HOUSE, KEEP, PROGRAM, Phase, decode, purseAddress, vaultAddress } from "../src/protocol.js";

/** The house keeps at least this much so it can match the next stake. */
const HOUSE_FLOOR = 0.2 * LAMPORTS_PER_SOL;
const STAKE = 0.02 * LAMPORTS_PER_SOL;
/** What the second player needs for one stake, its fees and its session. */
const RIVAL_FUNDS = 0.06 * LAMPORTS_PER_SOL;
/** A bot turn is a few seconds of pauses and two VRF answers. */
const WAIT_MS = 45_000;
/** A silent player has a turn limit of 60 seconds. */
const ABANDON_MS = 180_000;
const RESULT = [null, "seat A wins", "seat B wins", "draw"];

const secret = JSON.parse(readFileSync(`${homedir()}/.config/solana/id.json`));
const funder = Keypair.fromSecretKey(Uint8Array.from(secret));
const walletOf = (keypair) => ({
  publicKey: keypair.publicKey,
  sign: async (transaction) => {
    transaction.sign(keypair);
    return transaction;
  },
});
const newClient = (keypair = funder) =>
  new Client({ owner: walletOf(keypair), session: Keypair.generate() });
const client = newClient();
const sol = (lamports) => (lamports / LAMPORTS_PER_SOL).toFixed(4);
const pause = (ms) => new Promise((done) => setTimeout(done, ms));

const transfer = (toPubkey, lamports) =>
  client.send(client.base,
    [SystemProgram.transfer({ fromPubkey: funder.publicKey, toPubkey, lamports })], client.owner);

if ((await client.base.getBalance(HOUSE)) < HOUSE_FLOOR) await transfer(HOUSE, HOUSE_FLOOR);

/** Tops the purse up to one stake. */
async function prepare(player) {
  const missing = Math.max(0, STAKE - (await player.balance()));
  if (missing || !(await player.ready())) await player.fund(missing);
}

async function report(player) {
  console.log(`purse ${sol(await player.balance())}, session fees ${sol(await player.base.getBalance(player.session.publicKey))} SOL`);
}

/** Slots 4 and 5 are blank on a new die. */
const move = {
  [Phase.DRAFT]: (player, state) =>
    player.pick(state.pool.findIndex((face) => face !== 0), state.picksMade % 3, 4),
  [Phase.TURN_START]: (player) => player.roll(),
  [Phase.CHOOSING]: (player) => player.commit(KEEP),
};

/** Each human plays its own seat until the match ends. */
async function play(players) {
  const [watcher] = players;
  const canMove = () => {
    const { phase, turn } = watcher.state;
    return phase === Phase.FINISHED || (move[phase] && players[turn]);
  };

  const waits = [];
  while (true) {
    const start = Date.now();
    await watcher.until(canMove, "the other side", WAIT_MS);
    const { phase, turn } = watcher.state;
    if (phase === Phase.FINISHED) break;

    if (players.length === 1) waits.push(Date.now() - start);
    const player = players[turn];
    await player.until(() => player.state.turn === turn && player.state.phase === phase, "sync");
    await move[phase](player, player.state);
  }

  const { turnCount, players: seats, outcome } = watcher.state;
  console.log(`${RESULT[outcome]} after ${turnCount} turns, hp ${seats[0].hp} - ${seats[1].hp}`);
  if (waits.length) console.log(`longest wait for the bot: ${Math.max(...waits)} ms`);
}

async function paidByItself(match, timeout) {
  const start = Date.now();
  while (Date.now() - start < timeout) {
    const account = await client.base.getAccountInfo(match, "confirmed");
    const state = account.owner.equals(PROGRAM) && decode(account.data);
    if (state?.settled) {
      const vault = vaultAddress(match);
      const [payout] = await client.base.getSignaturesForAddress(vault, { limit: 1 });
      console.log(`paid without a call after ${Date.now() - start} ms, ${RESULT[state.outcome]}, vault ${sol(await client.base.getBalance(vault))} SOL`);
      console.log(`https://explorer.solana.com/tx/${payout.signature}?cluster=devnet`);
      return;
    }
    await pause(1000);
  }
  throw new Error("the match was never paid");
}

const scenarios = {
  async bot() {
    await prepare(client);
    await report(client);
    await client.create(STAKE, true);
    console.log("match", client.match.toBase58());
    await client.start();
    await play([client]);
    await paidByItself(client.match, WAIT_MS);
    await report(client);
  },

  async friend() {
    const second = Keypair.generate();
    await transfer(second.publicKey, RIVAL_FUNDS);
    const rival = newClient(second);
    await prepare(client);
    await prepare(rival);
    await client.create(STAKE, false);
    console.log("match", client.match.toBase58());
    await rival.open(client.match.toBase58());
    await rival.join();
    await client.until(() => client.delegated, "rival joined");
    await client.start();
    await play([client, rival]);
    await paidByItself(client.match, WAIT_MS);
    await report(client);
    await report(rival);
    await rival.cashOut();
    console.log(`rival cashed out, purse ${sol(await rival.balance())} SOL`);
    rival.forget();
  },

  async abandon() {
    await prepare(client);
    await client.create(STAKE, true);
    const match = client.match;
    console.log("match", match.toBase58());
    await client.start();
    client.forget();
    console.log("started, then walked away");
    await paidByItself(match, ABANDON_MS);
  },
};

await scenarios[process.argv[2] ?? "bot"]();
// Open sockets would keep Node running.
client.forget();
process.exit(0);
