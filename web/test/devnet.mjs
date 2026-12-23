// Staked matches on devnet, through the same client the web build uses. Nothing
// here asks for a payout: the crank has to.
// Usage: node test/devnet.mjs [friend|abandon|cancel|refuse|strangers|waiting|absent|held|rematch|rematch-race|rematch-timeout|rescue-open|rescue-finish]
// The queue of a stake is shared by everyone on devnet. A scenario that uses it leaves it dead.
import "../src/steady-fetch.js";
import assert from "node:assert/strict";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { Keypair, LAMPORTS_PER_SOL, PublicKey, SystemProgram, Transaction } from "@solana/web3.js";
import { Client, EXPIRE, MEET } from "../src/client.js";
import * as program from "../src/protocol.js";
import {
  FEE_SHARE, HOUSE, KEEP, MATCH_COST, PROGRAM, Phase, QUEUE_FRESH_SECONDS, TREASURY, decode,
  vaultAddress,
} from "../src/protocol.js";

/** The house keeps at least this much so it can match the next stake. */
const HOUSE_FLOOR = 0.2 * LAMPORTS_PER_SOL;
const STAKE = 0.05 * LAMPORTS_PER_SOL;
const POT = 2 * STAKE;
/** On a win only. */
const FEE = POT * FEE_SHARE;
/** What a new player needs on top of its stake: the match cost, fees and its session. */
const PLAYER_EXTRA = 0.03 * LAMPORTS_PER_SOL;
/** What the second player needs for one stake, its fees and its session. */
const RIVAL_FUNDS = 0.08 * LAMPORTS_PER_SOL;
/** Inside the range the program takes, but not one of its tiers. */
const OFF_TIER_STAKE = 0.07 * LAMPORTS_PER_SOL;
/** A turn is a few moves and two VRF answers. */
const WAIT_MS = 45_000;
/** A silent player has a turn limit of 60 seconds. */
const ABANDON_MS = 180_000;
/** The creator has 60 seconds to start, then the joiner ends the match. Claim and payout follow. */
const ABSENT_MS = 180_000;
const ABSENT_POLL_MS = 2_000;
/** Longer than a rematch waits for an answer. */
const TEND_MS = 90_000;
const RESULT = [null, "seat A wins", "seat B wins", "draw"];
/** The local test validator: only a test build of the program accepts it, and nobody runs it on devnet. */
const SILENT_VALIDATOR = new PublicKey("mAGicPQYBMvcYveUZA5F5UNNwyHvfYh5xkLS2Fr1mev");
/** The program's answers, from its Error enum. */
const Refusal = Object.freeze({
  WRONG_PHASE: 0, NOT_YOURS: 2, BAD_STAKE: 3, UNKNOWN_VALIDATOR: 7,
  SESSION_EXPIRED: 11, OVER_BUDGET: 12, QUEUE_TAKEN: 13, SEAT_KEPT: 14, OTHER_STAKE: 15,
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
/** Every player made here, to take the money back at the end. */
const players = [];
const newClient = (keypair = funder) => {
  const player = new Client({ owner: walletOf(keypair), session: Keypair.generate() });
  players.push({ player, keypair });
  return player;
};
const client = newClient();
const sol = (lamports) => (lamports / LAMPORTS_PER_SOL).toFixed(4);
const pause = (ms) => new Promise((done) => setTimeout(done, ms));

const transfer = (toPubkey, lamports) =>
  client.send(client.base,
    [SystemProgram.transfer({ fromPubkey: funder.publicKey, toPubkey, lamports })], client.owner);

if ((await client.base.getBalance(HOUSE)) < HOUSE_FLOOR) await transfer(HOUSE, HOUSE_FLOOR);

/** Tops the purse up to one stake and its match cost. */
async function prepare(player, stake = STAKE) {
  const missing = Math.max(0, stake + MATCH_COST - (await player.balance()));
  if (missing || !(await player.ready())) await player.fund(missing);
}

/** A new player with its own wallet, ready to stake. */
async function stranger(stake = STAKE) {
  const keypair = Keypair.generate();
  await transfer(keypair.publicKey, stake + PLAYER_EXTRA);
  const player = newClient(keypair);
  await prepare(player, stake);
  return player;
}

/** Stops a scenario that needs an empty queue while someone else waits in it. */
async function assertQueueFree() {
  const entry = await client.queueEntry(STAKE);
  if (!entry?.state) return;

  const left = Math.ceil(QUEUE_FRESH_SECONDS - entry.age);
  throw new Error(`someone waits in the queue (${entry.match.toBase58()}). Try again in ${left} seconds`);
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
async function seated(purse = STAKE) {
  const second = Keypair.generate();
  await transfer(second.publicKey, RIVAL_FUNDS + purse - STAKE);
  const rival = newClient(second);
  const creator = newClient();
  await prepare(creator, purse);
  await prepare(rival, purse);
  await creator.create(STAKE);
  await rival.open(creator.match.toBase58());
  // What the invite link carries.
  rival.guestKey = creator.guestKey;
  return { creator, rival };
}

/** Joins without delegating, which the client never does. */
const joinOnly = (player, match, key) =>
  player.send(player.base, [
    program.join(player.session.publicKey, player.purse, match, STAKE, key?.publicKey),
  ], player.signer, key ? [key] : []);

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

/** Every purse got what the outcome says, the treasury its fee, and the vault is empty. */
async function assertPaid(match, players, staked, outcome) {
  const paid = await money(players);
  const gains = paid.purses.map((lamports, seat) => lamports - staked.purses[seat]);
  const expected = [null, [POT - FEE, 0], [0, POT - FEE], [STAKE, STAKE]][outcome];
  const fee = outcome === 3 ? 0 : FEE;
  console.log(`purses ${gains}, treasury +${paid.treasury - staked.treasury}, house ${paid.house - staked.house}`);
  assert.deepEqual(gains, expected, "the purses");
  assert.equal(paid.treasury - staked.treasury, fee, "the treasury");
  assert.equal(await client.base.getBalance(vaultAddress(match)), 0, "the vault");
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

/** Two players with money for two matches, after their first one was paid. Seat 0 comes first. */
async function playedMatch() {
  const { creator, rival } = await seated(2 * STAKE + MATCH_COST);
  await rival.join(STAKE);
  await creator.until(() => creator.delegated, "rival joined");
  await creator.start();
  await play([creator, rival]);
  await paidByItself(creator.match, WAIT_MS);
  for (const player of [creator, rival]) {
    await player.until(() => player.state.settled, "payout seen");
    assert.equal(player.canRematch, true, "no rematch offered");
  }
  await pause(SETTLED_WAIT_MS);
  return [creator, rival];
}

/** Does what the page does every few seconds, until `done` says so. */
async function untilTend(player, done, problem) {
  const start = Date.now();
  while (Date.now() - start < TEND_MS) {
    await player.refresh();
    const step = await player.tendRematch();
    if (done(step)) return;
    await pause(ABSENT_POLL_MS);
  }
  throw new Error(problem);
}

/** Plays the second match to its payout. */
async function playRematch(creator, rival) {
  await creator.until(() => creator.delegated, "rematch joined");
  assert.ok(creator.match.equals(rival.match), "two matches");
  assert.deepEqual([creator.seat, rival.seat], [0, 1], "two different seats");
  console.log("rematch", creator.match.toBase58());
  const staked = await money([creator, rival]);
  await creator.start();
  await play([creator, rival]);
  const { outcome } = await paidByItself(creator.match, WAIT_MS);
  await pause(SETTLED_WAIT_MS);
  await assertPaid(creator.match, [creator, rival], staked, outcome);
  await closeAndCheck(creator, rival);
}

const scenarios = {
  /** One paid match, played to the end, with every lamport accounted for. */
  async friend() {
    const start = await client.base.getBalance(HOUSE);
    const { creator, rival } = await seated();
    const { match } = creator;
    console.log("match", match.toBase58());
    await rival.join(STAKE);
    await creator.until(() => creator.delegated, "rival joined");
    const staked = await money([creator, rival]);
    await creator.start();
    await play([creator, rival]);
    const { outcome } = await paidByItself(match, WAIT_MS);
    await pause(SETTLED_WAIT_MS);
    await assertPaid(match, [creator, rival], staked, outcome);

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
    await joinOnly(rival, creator.match, creator.guestKey);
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
    await assertQueueFree();
    const { creator, rival } = await seated();
    await joinOnly(rival, creator.match, creator.guestKey);

    // A stranger holds the queue. Two more have an open match that never went through it.
    const holder = await stranger();
    await holder.find(STAKE);
    const lone = await stranger();
    await lone.create(STAKE);
    const open = await stranger();
    await open.place(STAKE);
    const offTier = await stranger(OFF_TIER_STAKE);
    await offTier.place(OFF_TIER_STAKE);
    const enqueue = (player, stake, queued) =>
      program.enqueue(player.session.publicKey, player.match, stake, queued);

    const { session, purse, match } = creator;
    const id = Date.now();
    const next = program.matchAddress(purse, id);
    const stake = (lamports) => program.create(session.publicKey, purse, next, id, lamports);
    const sit = (match, lamports, guest) =>
      program.join(holder.session.publicKey, holder.purse, match, lamports, guest);
    const top2 = SystemProgram.transfer({
      fromPubkey: funder.publicKey, toPubkey: holder.purse, lamports: STAKE + MATCH_COST,
    });
    const wrongKey = Keypair.generate();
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
      ["a seat kept for the holder of a link", Refusal.SEAT_KEPT, [sit(lone.match, STAKE)], [holder.session]],
      ["another key than the one in the link", Refusal.SEAT_KEPT,
        [sit(lone.match, STAKE, wrongKey.publicKey)], [holder.session, wrongKey]],
      ["joining at another stake", Refusal.OTHER_STAKE,
        [sit(lone.match, STAKE * 2, lone.guestKey.publicKey)], [holder.session, lone.guestKey]],
      ["a stake under 0.05 SOL", Refusal.BAD_STAKE, [stake(STAKE - 1)], [session]],
      ["a stake past the budget", Refusal.OVER_BUDGET, [limit(now + 600, STAKE - 1), top, stake(STAKE)], both],
      ["a stake after the session ended", Refusal.SESSION_EXPIRED, [limit(now - 600, STAKE), top, stake(STAKE)], both],
      ["closing a match that is not paid", Refusal.WRONG_PHASE, [program.closeMatch(match)], [session]],
      ["a kept match in the queue", Refusal.WRONG_PHASE,
        [enqueue(lone, STAKE, holder.match)], [lone.session]],
      ["a queue another player holds", Refusal.QUEUE_TAKEN,
        [enqueue(open, STAKE, holder.match)], [open.session]],
      ["a queue at a stake that is not a tier", Refusal.BAD_STAKE,
        [enqueue(offTier, OFF_TIER_STAKE, offTier.match)], [offTier.session]],
      ["fees to a stranger", Refusal.NOT_YOURS, [fees(session.publicKey, 1)], [session]],
      // The same transactions with nothing wrong in them, so a refusal above means what it says.
      ["a stake within the limits", undefined, [limit(now + 600, STAKE), top, stake(STAKE)], both],
      ["the right key and stake", undefined,
        [top2, sit(lone.match, STAKE, lone.guestKey.publicKey)], [funder, holder.session, lone.guestKey]],
      ["fees to the authority", undefined, [fees(funder.publicKey, 1)], [funder]],
    ];
    let wrong = 0;
    for (const [label, expected, instructions, signers] of cases) {
      const code = await refusal(instructions, signers);
      if (code !== expected) wrong++;
      console.log(code === expected ? "ok   " : "WRONG", label, "->", code ?? "accepted");
    }

    // Leave the queue dead.
    const players = [creator, holder, lone, open, offTier];
    for (const player of players) await player.cancel();
    for (const player of [...players, rival]) player.forget();
    assert.equal(wrong, 0, "the program answered wrong");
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
      await rival.join(STAKE, validator);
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

  /** Two players tap PLAY at the same moment and end up in one match, which is played and paid. */
  async strangers() {
    await assertQueueFree();
    const players = await Promise.all([stranger(), stranger()]);
    await Promise.all(players.map((player) => player.find(STAKE)));

    const [creator, rival] = players.sort((a, b) => a.seat - b.seat);
    assert.deepEqual([creator.seat, rival.seat], [0, 1], "two different seats");
    assert.ok(creator.match.equals(rival.match), "two matches");
    assert.equal(creator.state.queued, true, "the match did not go through the queue");
    const { match } = creator;
    console.log("match", match.toBase58());

    await creator.until(() => creator.delegated, "rival joined");
    const staked = await money([creator, rival]);
    await creator.start();
    await play([creator, rival]);
    const { outcome } = await paidByItself(match, WAIT_MS);
    await pause(SETTLED_WAIT_MS);
    await assertPaid(match, [creator, rival], staked, outcome);

    await closeAndCheck(creator, rival);
    creator.forget();
    rival.forget();
  },

  /** Waiting in the queue, then cancelling, gives everything back and leaves the entry dead. */
  async waiting() {
    await assertQueueFree();
    const player = await stranger();
    const before = await money([player]);
    await player.find(STAKE);
    const { match } = player;
    assert.equal(player.state.queued, true, "queued");
    assert.equal(player.seat, 0, "the creator sits first");
    assert.equal(player.delegated, false, "delegated with nobody in it");
    assert.ok((await player.readQueue(STAKE)).match.equals(match), "the queue does not name the match");

    const staked = await money([player]);
    assert.equal(before.purses[0] - staked.purses[0], STAKE + MATCH_COST, "what the stake cost");
    await player.cancel();
    const paid = await money([player]);
    console.log(`purse ${paid.purses[0] - staked.purses[0]}, treasury +${paid.treasury - staked.treasury}`);
    assert.equal(paid.purses[0], before.purses[0], "stake and match cost back");
    assert.equal(paid.treasury, staked.treasury, "the treasury");

    // The entry still names the cancelled match until another player replaces it.
    const next = await stranger();
    await next.find(STAKE);
    assert.ok(!next.match.equals(match), "joined a cancelled match");
    assert.equal(next.delegated, false, "joined a cancelled match");
    assert.ok((await next.readQueue(STAKE)).match.equals(next.match), "the dead entry stays");
    await next.cancel();

    for (const closing of [player, next]) {
      await closing.refresh();
      await closing.closeMatch();
      closing.forget();
    }
  },

  /** The creator waits, someone joins, and the creator is gone. The joiner ends it in a draw. */
  async absent() {
    await assertQueueFree();
    const [creator, joiner] = await Promise.all([stranger(), stranger()]);
    await creator.find(STAKE);
    const { match } = creator;
    // From here the creator does nothing: its tab is closed.
    await joiner.find(STAKE);
    assert.ok(joiner.match.equals(match), "the joiner went to another match");
    assert.equal(joiner.seat, 1, "the joiner sits second");
    const staked = await money([creator, joiner]);

    const start = Date.now();
    while (!joiner.state?.settled) {
      assert.ok(Date.now() - start < ABSENT_MS, "nobody ended the match");
      await joiner.refresh();
      await joiner.nudge();
      await pause(ABSENT_POLL_MS);
    }
    console.log(`ended after ${Math.round((Date.now() - start) / 1000)} s, ${RESULT[joiner.state.outcome]}`);

    assert.equal(joiner.state.outcome, 3, "not a draw");
    await assertPaid(match, [creator, joiner], staked, 3);
    await closeAndCheck(joiner, creator);
    creator.forget();
    joiner.forget();
  },

  /** A joiner who does not delegate cannot hold the match: the creator's client does it. */
  async held() {
    await assertQueueFree();
    const [creator, joiner] = await Promise.all([stranger(), stranger()]);
    await creator.find(STAKE);
    await joiner.open(creator.match);
    await joinOnly(joiner, creator.match);

    const start = Date.now();
    while (!creator.delegated) {
      assert.ok(Date.now() - start < WAIT_MS, "the match is still held back");
      await creator.refresh();
      await creator.nudge();
      await pause(ABSENT_POLL_MS);
    }
    console.log(`handed over after ${Math.round((Date.now() - start) / 1000)} s`);

    await creator.start();
    const staked = await money([creator, joiner]);
    // The joiner never moves. The creator plays on, so the joiner loses on the timer.
    while (creator.state.phase !== Phase.FINISHED) {
      assert.ok(Date.now() - start < ABANDON_MS, "the match never ended");
      await creator.refresh();
      const { phase, turn } = creator.state;
      if (turn === 0 && move[phase]) await move[phase](creator, creator.state);
      else await pause(ABSENT_POLL_MS);
    }
    const { outcome } = await paidByItself(creator.match, WAIT_MS);
    assert.equal(outcome, 1, "the one who held the match did not lose");
    await assertPaid(creator.match, [creator, joiner], staked, outcome);
    await closeAndCheck(creator, joiner);
    creator.forget();
    joiner.forget();
  },

  /** One player asks for a rematch, the other accepts, and the second match is played and paid. */
  async rematch() {
    const [first, second] = await playedMatch();
    await second.rematch();
    await untilTend(first, () => first.offered, "the offer never showed");
    await first.rematch();
    await playRematch(second, first);
  },

  /** Both ask at the same moment. They still end up in one match, with one stake each. */
  async "rematch-race"() {
    const [first, second] = await playedMatch();
    const before = await money([first, second]);
    await Promise.all([first.rematch(), second.rematch()]);
    assert.ok(!first.match.equals(second.match), "no race happened: run it again");

    await untilTend(second, (step) => step === MEET, "the second offer never gave way");
    await second.meetRival();
    const after = await money([first, second]);
    const paid = after.purses.map((lamports, i) => before.purses[i] - lamports);
    assert.deepEqual(paid, [STAKE + MATCH_COST, STAKE + MATCH_COST], "one stake each");
    await playRematch(first, second);
  },

  /** Nobody answers: the stake and the match cost come back, and the offer is closed. */
  async "rematch-timeout"() {
    const [first] = await playedMatch();
    const before = await money([first]);
    await first.rematch();
    const { match } = first;
    await untilTend(first, (step) => step === EXPIRE, "the offer never ran out");
    await first.expireRematch();

    const after = await money([first]);
    assert.equal(after.purses[0], before.purses[0], "the purse");
    assert.equal(after.treasury, before.treasury, "the treasury");
    assert.equal(await client.base.getAccountInfo(match, "confirmed"), null, "the offer is still open");
    console.log("nobody answered, everything came back");
  },

  async abandon() {
    const { creator, rival } = await seated();
    const match = creator.match;
    console.log("match", match.toBase58());
    await rival.join(STAKE);
    await creator.until(() => creator.delegated, "rival joined");
    await creator.start();
    creator.forget();
    rival.forget();
    console.log("started, then both walked away");
    await paidByItself(match, ABANDON_MS);
  },
};

/** What one signature costs. */
const FEE_LAMPORTS = 5_000;

async function drain(keypair) {
  const lamports = (await client.base.getBalance(keypair.publicKey)) - FEE_LAMPORTS;
  if (lamports <= 0) return 0;

  const instruction = SystemProgram.transfer({ fromPubkey: keypair.publicKey, toPubkey: funder.publicKey, lamports });
  await client.send(client.base, [instruction], walletOf(keypair));
  return lamports;
}

/** Sends what the players still hold back to the funder. */
async function sweep() {
  let total = 0;
  for (const { player, keypair } of players) {
    try {
      if ((await player.balance()) > 0) await player.cashOut();
      total += await drain(player.session);
      if (keypair !== funder) total += await drain(keypair);
    } catch (failure) {
      console.log("not swept:", keypair.publicKey.toBase58(), failure.message);
    }
  }
  console.log(`${sol(total)} SOL back to the funder`);
}

const scenario = process.argv[2] ?? "friend";
try {
  await scenarios[scenario]();
} catch (failure) {
  console.error(failure);
  process.exitCode = 1;
}
// The matches these leave open need their sessions later.
if (!scenario.startsWith("rescue")) await sweep();
// Open sockets would keep Node running.
client.forget();
process.exit(process.exitCode ?? 0);
