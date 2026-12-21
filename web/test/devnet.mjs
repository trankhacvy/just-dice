// Staked matches on devnet, through the same client the web build uses. Nothing
// here asks for a payout: the crank has to.
// Usage: node test/devnet.mjs [friend|abandon|cancel|refuse|rescue-open|rescue-finish]
import assert from "node:assert/strict";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { Keypair, LAMPORTS_PER_SOL, PublicKey, SystemProgram, Transaction } from "@solana/web3.js";
import { Client } from "../src/client.js";
import * as program from "../src/protocol.js";
import {
  FEE_SHARE, HOUSE, KEEP, MATCH_COST, PROGRAM, Phase, TREASURY, decode, vaultAddress,
} from "../src/protocol.js";

/** The house keeps at least this much so it can match the next stake. */
const HOUSE_FLOOR = 0.2 * LAMPORTS_PER_SOL;
const STAKE = 0.05 * LAMPORTS_PER_SOL;
const POT = 2 * STAKE;
/** On a win only. */
const FEE = POT * FEE_SHARE;
/** What the second player needs for one stake, its fees and its session. */
const RIVAL_FUNDS = 0.08 * LAMPORTS_PER_SOL;
/** A turn is a few moves and two VRF answers. */
const WAIT_MS = 45_000;
/** A silent player has a turn limit of 60 seconds. */
const ABANDON_MS = 180_000;
const RESULT = [null, "seat A wins", "seat B wins", "draw"];
/** The local test validator: only a test build of the program accepts it, and nobody runs it on devnet. */
const SILENT_VALIDATOR = new PublicKey("mAGicPQYBMvcYveUZA5F5UNNwyHvfYh5xkLS2Fr1mev");
/** The program's answers, from its Error enum. */
const Refusal = Object.freeze({
  WRONG_PHASE: 0, NOT_YOURS: 2, BAD_STAKE: 3, UNKNOWN_VALIDATOR: 7,
  BOT_STAKE: 10, SESSION_EXPIRED: 11, OVER_BUDGET: 12,
});
const WITHDRAW_FEES = 19;
/** How long the rent and the unused deposit may take to reach the house. */
const SETTLED_WAIT_MS = 20_000;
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

/** Tops the purse up to one stake and its match cost. */
async function prepare(player) {
  const missing = Math.max(0, STAKE + MATCH_COST - (await player.balance()));
  if (missing || !(await player.ready())) await player.fund(missing);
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

  while (true) {
    await watcher.until(canMove, "the other side", WAIT_MS);
    const { phase, turn } = watcher.state;
    if (phase === Phase.FINISHED) break;

    const player = players[turn];
    await player.until(() => player.state.turn === turn && player.state.phase === phase, "sync");
    await move[phase](player, player.state);
  }

  const { turnCount, players: seats, outcome } = watcher.state;
  console.log(`${RESULT[outcome]} after ${turnCount} turns, hp ${seats[0].hp} - ${seats[1].hp}`);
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
      return state;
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
  await creator.create(STAKE);
  await rival.open(creator.match.toBase58());
  return { creator, rival };
}

/** The program's error code for instructions it should refuse, undefined if it takes them. Sends nothing. */
async function refusal(instructions, signers) {
  const transaction = new Transaction().add(...instructions);
  transaction.feePayer = signers[0].publicKey;
  transaction.recentBlockhash = (await client.base.getLatestBlockhash()).blockhash;
  transaction.sign(...signers);
  const { value } = await client.base.simulateTransaction(transaction);
  if (!value.err) return undefined;

  return value.err.InstructionError?.[1]?.Custom ?? JSON.stringify(value.err);
}

/** Every balance a match moves. */
async function money(players) {
  const [house, treasury, ...purses] = await Promise.all(
    [HOUSE, TREASURY, ...players.map((player) => player.purse)].map((key) => client.base.getBalance(key)));
  return { house, treasury, purses };
}

/** Closes a paid match, as leaving the result screen does, and checks where its rent went. */
async function closeAndCheck(player, watcher) {
  const { match } = player;
  const rent = await client.base.getBalance(match);
  const before = await client.base.getBalance(HOUSE);
  await player.refresh();
  await player.closeMatch();
  assert.equal(await client.base.getAccountInfo(match, "confirmed"), null, "the match is still open");
  assert.equal(await client.base.getBalance(HOUSE), before + rent, "the rent did not reach the house");
  console.log(`closed, ${rent} lamports of rent back to the house`);

  // The other player may still be on the result screen, and may have missed the payout.
  watcher.delegated = true;
  watcher.state = { ...watcher.state, settled: false };
  await watcher.refresh();
  assert.equal(watcher.state?.settled, true, "the other player never learns the match was paid");
  assert.equal(watcher.delegated, false, "the other player still waits for the rollup");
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
    stakesBack: purses.every((lamports, i) => lamports >= before.purses_after_stake[i] + STAKE + MATCH_COST),
    requestClosed: !request,
    vaultEmpty: vault === 0,
  };
  console.log(label, JSON.stringify(result));
  rescuer.forget();
  return result;
}

const scenarios = {
  /** One paid match, played to the end, with every lamport accounted for. */
  async friend() {
    const start = await client.base.getBalance(HOUSE);
    const { creator, rival } = await seated();
    const { match } = creator;
    console.log("match", match.toBase58());
    await rival.join();
    await creator.until(() => creator.delegated, "rival joined");
    const staked = await money([creator, rival]);
    await creator.start();
    await play([creator, rival]);
    const { outcome } = await paidByItself(match, WAIT_MS);
    await pause(SETTLED_WAIT_MS);

    const paid = await money([creator, rival]);
    const gains = paid.purses.map((lamports, seat) => lamports - staked.purses[seat]);
    const expected = [null, [POT - FEE, 0], [0, POT - FEE], [STAKE, STAKE]][outcome];
    const fee = outcome === 3 ? 0 : FEE;
    console.log(`purses ${gains}, treasury +${paid.treasury - staked.treasury}, house ${paid.house - staked.house}`);
    assert.deepEqual(gains, expected, "the purses");
    assert.equal(paid.treasury - staked.treasury, fee, "the treasury");
    assert.equal(await client.base.getBalance(vaultAddress(match)), 0, "the vault");

    await closeAndCheck(creator, rival);
    console.log(`house over the whole match: ${(await client.base.getBalance(HOUSE)) - start} lamports`);

    await rival.cashOut();
    assert.equal(await rival.balance(), 0, "the rival's purse");
    creator.forget();
    rival.forget();
  },

  /** A cancelled match gives back stake and cost, takes no fee, and can be closed. */
  async cancel() {
    const { creator, rival } = await seated();
    await rival.onBase(program.join(rival.session.publicKey, rival.purse, creator.match));
    await creator.refresh();
    const staked = await money([creator, rival]);
    await creator.cancel();

    const paid = await money([creator, rival]);
    const back = paid.purses.map((lamports, seat) => lamports - staked.purses[seat]);
    console.log(`purses ${back}, treasury +${paid.treasury - staked.treasury}`);
    assert.deepEqual(back, [STAKE + MATCH_COST, STAKE + MATCH_COST], "the purses");
    assert.equal(paid.treasury, staked.treasury, "the treasury");
    await closeAndCheck(creator, rival);
    creator.forget();
    rival.forget();
  },

  /** What the deployed program must refuse. Everything is simulated, so nothing moves. */
  async refuse() {
    const { creator, rival } = await seated();
    await rival.onBase(program.join(rival.session.publicKey, rival.purse, creator.match));

    const { session, purse, match } = creator;
    const id = Date.now();
    const next = program.matchAddress(purse, id);
    const stake = (lamports) => program.create(session.publicKey, purse, next, id, lamports);
    const bot = stake(STAKE);
    bot.data[bot.data.length - 1] = 1;
    const now = Math.floor(Date.now() / 1000);
    const limit = (expiresAt, budget) => program.fund(funder.publicKey, session.publicKey, expiresAt, budget);
    const top = SystemProgram.transfer({ fromPubkey: funder.publicKey, toPubkey: purse, lamports: STAKE + MATCH_COST });
    const fees = (authority, lamports) => ({
      programId: PROGRAM,
      keys: [
        { pubkey: authority, isSigner: true, isWritable: true },
        { pubkey: TREASURY, isSigner: false, isWritable: true },
        { pubkey: authority, isSigner: false, isWritable: true },
        { pubkey: SystemProgram.programId, isSigner: false, isWritable: false },
      ],
      data: Buffer.concat([program.u64(WITHDRAW_FEES), program.u64(lamports)]),
    });
    const both = [funder, session];

    const cases = [
      ["a match on the test validator", Refusal.UNKNOWN_VALIDATOR,
        [program.delegate(session.publicKey, match, SILENT_VALIDATOR)], [session]],
      ["a stake against the bot", Refusal.BOT_STAKE, [bot], [session]],
      ["a stake under 0.05 SOL", Refusal.BAD_STAKE, [stake(STAKE - 1)], [session]],
      ["a stake past the budget", Refusal.OVER_BUDGET, [limit(now + 600, STAKE - 1), top, stake(STAKE)], both],
      ["a stake after the session ended", Refusal.SESSION_EXPIRED, [limit(now - 600, STAKE), top, stake(STAKE)], both],
      ["closing a match that is not paid", Refusal.WRONG_PHASE, [program.closeMatch(match)], [session]],
      ["fees to a stranger", Refusal.NOT_YOURS, [fees(session.publicKey, 1)], [session]],
      // The same transactions with nothing wrong in them, so a refusal above means what it says.
      ["a stake within the limits", undefined, [limit(now + 600, STAKE), top, stake(STAKE)], both],
      ["fees to the authority", undefined, [fees(funder.publicKey, 1)], [funder]],
    ];
    let wrong = 0;
    for (const [label, expected, instructions, signers] of cases) {
      const code = await refusal(instructions, signers);
      if (code !== expected) wrong++;
      console.log(code === expected ? "ok   " : "WRONG", label, "->", code ?? "accepted");
    }

    await creator.cancel();
    creator.forget();
    rival.forget();
    if (wrong) process.exit(1);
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
        purses_after_stake: [stakes[0], stakes[1] - STAKE - MATCH_COST],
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
    const { creator, rival } = await seated();
    const match = creator.match;
    console.log("match", match.toBase58());
    await rival.join();
    await creator.until(() => creator.delegated, "rival joined");
    await creator.start();
    creator.forget();
    rival.forget();
    console.log("started, then both walked away");
    await paidByItself(match, ABANDON_MS);
  },
};

await scenarios[process.argv[2] ?? "friend"]();
// Open sockets would keep Node running.
client.forget();
process.exit(0);
