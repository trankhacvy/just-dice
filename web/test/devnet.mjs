// Staked matches on devnet, through the same client the web build uses. Nothing
// here moves the bot or asks for a payout: the crank has to.
// Usage: node test/devnet.mjs [bot|friend|abandon]
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { writeFileSync, existsSync } from "node:fs";
import { Keypair, LAMPORTS_PER_SOL, PublicKey, SystemProgram, Transaction } from "@solana/web3.js";
import { Client } from "../src/client.js";
import * as program from "../src/protocol.js";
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
/** The local test validator: only a test build of the program accepts it, and nobody runs it on devnet. */
const SILENT_VALIDATOR = new PublicKey("mAGicPQYBMvcYveUZA5F5UNNwyHvfYh5xkLS2Fr1mev");
/** Error::UnknownValidator, the program's answer to a validator it does not list. */
const UNKNOWN_VALIDATOR = 7;
const RESCUE_POLL_MS = 60_000;
const RESCUE_GIVE_UP_MS = 6 * 60 * 60 * 1000;
const RESCUE_STATE_FILE = process.env.RESCUE_STATE ?? "/tmp/dice-duel-rescue.json";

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

/** Two players put matching stakes in and the second joins, so a match is ready to delegate. */
async function seated() {
  const second = Keypair.generate();
  await transfer(second.publicKey, RIVAL_FUNDS);
  const rival = newClient(second);
  const creator = newClient();
  await prepare(creator);
  await prepare(rival);
  await creator.create(STAKE, false);
  await rival.open(creator.match.toBase58());
  return { creator, rival };
}

/** Whether the program refuses to delegate to a validator, without sending anything. */
async function refusal(creator, validator) {
  const session = creator.session.publicKey;
  const transaction = new Transaction().add(program.delegate(session, creator.match, validator));
  transaction.feePayer = session;
  transaction.recentBlockhash = (await creator.base.getLatestBlockhash()).blockhash;
  transaction.sign(creator.session);
  const { value } = await creator.base.simulateTransaction(transaction);
  return value.err?.InstructionError?.[1]?.Custom;
}

/** Waits until a delegated match has been taken back and paid, and says how it ended. */
async function takeBack(label, match, before, direct) {
  const rescuer = new Client({ owner: walletOf(funder), session: funder });
  await rescuer.open(match);
  const start = Date.now();
  while (Date.now() - start < RESCUE_GIVE_UP_MS) {
    await rescuer.refresh();
    if (rescuer.state?.settled && !rescuer.delegated) break;

    // `direct` asks the validator and nothing else, to see whether it answers.
    const step = direct && rescuer.delegated ? () => rescuer.overdue() && rescuer.reclaim() : () => rescuer.nudge();
    await Promise.resolve().then(step).catch((failure) => console.log(label, "step failed:", failure.message));
    console.log(label, new Date().toISOString(), rescuer.delegated ? "still delegated" : "back on Solana",
      "phase", rescuer.state?.phase);
    await pause(RESCUE_POLL_MS);
  }

  const { state } = rescuer;
  const purses = await Promise.all(before.purses.map((purse) => client.base.getBalance(new PublicKey(purse))));
  const request = await client.base.getAccountInfo(program.requestAddress(rescuer.match));
  const vault = await client.base.getBalance(vaultAddress(rescuer.match));
  const result = {
    settled: !!state?.settled, outcome: RESULT[state?.outcome], delegated: rescuer.delegated,
    stakesBack: purses.every((lamports, i) => lamports >= before.purses_after_stake[i] + STAKE),
    requestClosed: !request,
    vaultEmpty: vault === 0,
  };
  console.log(label, JSON.stringify(result));
  rescuer.forget();
  return result;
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

  /** A deployed build must not run a match on the public test validator. */
  async refuse() {
    const { creator, rival } = await seated();
    await rival.onBase(program.join(rival.session.publicKey, rival.purse, creator.match));
    const code = await refusal(creator, SILENT_VALIDATOR);
    console.log(code === UNKNOWN_VALIDATOR ? "refused: unknown validator" : `NOT refused (${code})`);
    await creator.cancel();
    if (code !== UNKNOWN_VALIDATOR) process.exit(1);
  },

  /**
   * Opens two matches and leaves them. One runs on a validator nobody runs, so it
   * needs a test build of the program. The other runs on the real validator, which
   * should hand it back when asked.
   */
  async "rescue-open"() {
    const matches = {};
    const kinds = { dead: SILENT_VALIDATOR, live: undefined, ask: undefined };
    const wanted = (process.env.RESCUE_KINDS ?? "dead,live").split(",");
    for (const [label, validator] of Object.entries(kinds).filter(([kind]) => wanted.includes(kind))) {
      const { creator, rival } = await seated();
      // The creator's stake already left its purse when the match was created.
      const stakes = await Promise.all([creator.balance(), rival.balance()]);
      await rival.join(validator);
      await creator.until(() => creator.delegated, "delegation");
      matches[label] = {
        match: creator.match.toBase58(),
        purses: [creator.purse.toBase58(), rival.purse.toBase58()],
        purses_after_stake: [stakes[0], stakes[1] - STAKE],
        endsAt: creator.state.endsAt,
      };
      console.log(label, matches[label]);
    }
    writeFileSync(RESCUE_STATE_FILE, JSON.stringify(matches));
    console.log("saved", RESCUE_STATE_FILE);
  },

  /** Run after the wait: asks for both matches back and checks everybody got their stake. */
  async "rescue-finish"() {
    if (!existsSync(RESCUE_STATE_FILE)) throw new Error("run rescue-open first");
    const matches = JSON.parse(readFileSync(RESCUE_STATE_FILE, "utf8"));
    const results = await Promise.all(
      Object.entries(matches).map(([label, saved]) => takeBack(label, saved.match, saved, label === "ask")));
    if (!results.every((r) => r.settled && r.stakesBack && r.requestClosed && r.vaultEmpty)) process.exit(1);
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
