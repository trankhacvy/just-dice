// Plays matches: sends the instructions and follows the account across both chains.
import { Connection, Keypair, PublicKey, SYSVAR_CLOCK_PUBKEY, SystemProgram, Transaction } from "@solana/web3.js";
import { Buffer } from "buffer";
import * as program from "./protocol.js";
import { Ix, Phase, QUEUE_FRESH_SECONDS, WAITING } from "./protocol.js";

const TIMEOUT_MS = 30_000;
const BASE_POLL_MS = 400;
const ER_POLL_MS = 30;
/** Read the account if no push arrives for this long. */
const PUSH_WAIT_MS = 600;
/** The crank pays out within seconds of the last move. */
const PAYOUT_WAIT_MS = 8_000;
/** A crank that has not acted for this long has stopped. */
const STALLED_MS = 12_000;
/** Rounds of reading the queue and trying a stranger's match or one's own. */
const FIND_ROUNDS = 5;
/** An entry this close to going stale is not joined: it may be gone before the join lands. */
const FRESH_MARGIN_SECONDS = 10;
/** A match nobody joined asks the queue again this often, so its entry stays fresh. */
const ENQUEUE_EVERY_SECONDS = 60;
/** The creator starts before the deadline. Others wait this long past it, then end the match. */
const START_GRACE_SECONDS = 5;
/** How long a player waits for a rival to accept a rematch. */
export const REMATCH_SECONDS = 60;
/** What tendRematch asks for: join the rival, who offered too, or stop waiting. */
export const MEET = "meet";
export const EXPIRE = "expire";
/** The program's errors for a match past its deadline, and for a queue that another player holds. */
const WRONG_PHASE = 0;
const TOO_LATE = 9;
const QUEUE_TAKEN = 13;
const SEAT_KEPT = 14;
const OTHER_STAKE = 15;
/** After this a transaction we lost sight of can no longer land: its blockhash is too old. */
export const LANDING_MS = 90_000;
/** Where the clock sysvar keeps the unix time. */
const CLOCK_TIME_AT = 32;
/** What keepWaiting says when our match no longer holds its place in the queue. */
export const DISPLACED = "displaced";

const ERRORS = [
  "Not possible right now", "That choice is not allowed", "Not your move",
  "Stake must be 0.05 to 0.1 SOL", "Too early", "Already paid out", "Stale randomness",
  "Unknown validator", "Unknown oracle", "Too late", "",
  "Your session ran out. Approve again", "Your session budget is used up. Approve again",
  "Another player already waits there", "This seat is kept for someone else", "The stake changed. Look again",
];

/** The session pays network fees. */
const GAS_TARGET = 15_000_000;
const GAS_MIN = 6_000_000;
/** Why a device may no longer stake. */
const Lapse = Object.freeze({ NEW_DEVICE: "device", EXPIRED: "expired", SPENT: "spent" });
/** How long one approval lets this device stake. */
export const SESSION_SECONDS = 7 * 24 * 60 * 60;
/** The most one approval lets this device stake in total, whatever the purse holds. */
export const SESSION_BUDGET = 1_000_000_000;
/** A session with less budget left cannot stake the lowest stake. */
const MIN_BUDGET = 50_000_000;
/** A rollup that has not shown the match for this long is not answering. */
const SILENT_MS = 20_000;
/** About how long Solana takes to make a slot. */
const SLOT_SECONDS = 0.4;

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

/** The chain ran the transaction and the program said no. The code is its Custom error. */
function refusal(error) {
  const code = error?.InstructionError?.[1]?.Custom;
  const failure = new Error(ERRORS[code] ?? JSON.stringify(error));
  failure.code = code;
  failure.refused = true;
  return failure;
}

/** Whether two reads of a queue show the same entry, in the same state. */
function sameEntry(a, b) {
  if (!a || !b) return a === b;

  return a.match.equals(b.match) && a.at === b.at && !!a.state === !!b.state;
}

export class Client {
  /**
   * owner: { publicKey, sign(transaction) } adds money to its purse and takes it out.
   * session: Keypair that stakes from the purse and signs moves, with no prompts.
   */
  constructor({ owner, session, baseRpc = program.BASE_RPC, erRpc = program.ER_RPC }) {
    this.session = session;
    this.useOwner(owner);
    this.base = new Connection(baseRpc, "confirmed");
    this.er = new Connection(erRpc, "confirmed");
    this.forget();
  }

  useOwner(owner) {
    this.owner = owner;
    this.purse = program.purseAddress(owner.publicKey);
  }

  /** Unix seconds on the chain's clock. A phone's own clock may be minutes off. */
  now() {
    return Date.now() / 1000 + (this.skew ?? 0);
  }

  /** Learns how far this device's clock is from the chain's, once. */
  async syncClock() {
    if (this.skew !== undefined) return;

    const clock = await this.base.getAccountInfo(SYSVAR_CLOCK_PUBKEY, "processed").catch(() => null);
    if (clock) this.skew = Number(clock.data.readBigInt64LE(CLOCK_TIME_AT)) - Date.now() / 1000;
  }

  /** What the purse can stake or pay out. */
  async balance() {
    const account = await this.base.getAccountInfo(this.purse, "confirmed");
    if (!account) return 0;

    this.rent ??= await this.base.getMinimumBalanceForRentExemption(program.PURSE_LEN);
    return account.lamports - this.rent;
  }

  /** What the owner's own wallet holds. */
  pocket() {
    return this.base.getBalance(this.owner.publicKey);
  }

  /** Whether this device's session may stake from the purse. */
  async ready() {
    this.lapse = await this.findLapse();
    return !this.lapse;
  }

  /** Why the owner has to approve this device again, or "" when they do not. */
  async findLapse() {
    const account = await this.base.getAccountInfo(this.purse, "confirmed");
    if (account?.data.length !== program.PURSE_LEN) return Lapse.NEW_DEVICE;

    const held = program.sessionOf(account.data);
    if (!held.key.equals(this.session.publicKey)) return Lapse.NEW_DEVICE;
    if (held.expiresAt <= this.now()) return Lapse.EXPIRED;
    return held.budget < MIN_BUDGET ? Lapse.SPENT : "";
  }

  /**
   * One approval: allows this session, moves lamports into the purse and tops up
   * its fees.
   */
  async fund(lamports) {
    const owner = this.owner.publicKey;
    const session = this.session.publicKey;
    const transfer = (from, toPubkey, amount) =>
      SystemProgram.transfer({ fromPubkey: from, toPubkey, lamports: amount });

    const held = await this.base.getBalance(session);
    const gas = held < GAS_MIN ? GAS_TARGET - held : 0;
    const expiresAt = Math.floor(this.now()) + SESSION_SECONDS;
    const instructions = [program.fund(owner, session, expiresAt, SESSION_BUDGET)];
    if (lamports > 0) instructions.push(transfer(owner, this.purse, lamports));
    if (gas > 0) instructions.push(transfer(owner, session, gas));

    return this.send(this.base, instructions, this.owner);
  }

  async cashOut() {
    const lamports = await this.balance();
    await this.send(this.base, [program.withdraw(this.owner.publicKey, lamports)], this.owner);
  }

  forget() {
    this.unsubscribe();
    // Slots of the two chains are unrelated, so each has its own high-water mark.
    this.slots = { base: 0, er: 0 };
    this.wakers = [];
    this.match = null;
    this.state = null;
    this.held = null;
    this.raw = null;
    this.delegated = false;
    this.vrfMs = 0;
    this.payout = "";
    this.enqueuedAt = 0;
    this.placedAt = 0;
    this.silentSince = 0;
    this.takeAt = 0;
    this.rematching = null;
    this.offered = false;
    this.unanswered = false;
    /** The key of an invite link: it opens the seat of the match we look at. */
    this.guestKey = null;
    this.changedAt = Date.now();
  }

  /** `guestKey` is the key of an invite link. It is known before the first read, which may fail. */
  async open(address, guestKey = null) {
    await this.syncClock();
    this.forget();
    this.guestKey = guestKey;
    this.follow(new PublicKey(address));
    return this.refresh();
  }

  /** Both chains push the account: Solana covers the lobby and payout, the rollup the match. */
  follow(match) {
    this.match = match;
    this.subscriptions = ["base", "er"].map((chain) => {
      const connection = this[chain];
      const id = connection.onAccountChange(
        match,
        (info, { slot }) => this.receive(chain, info, slot),
        { commitment: "processed" },
      );
      return [connection, id];
    });
  }

  unsubscribe() {
    for (const [connection, id] of this.subscriptions ?? []) {
      connection.removeAccountChangeListener(id).catch(() => {});
    }
    this.subscriptions = [];
  }

  /** One account update, pushed or read. Older slots are dropped. */
  receive(chain, info, slot) {
    if (slot < this.slots[chain]) return;
    this.slots[chain] = slot;

    if (chain === "base" && !info?.data.length) {
      this.closed();
    } else if (chain === "base") {
      this.delegated = info.owner.equals(program.DELEGATION);
      // While delegated, the copy on Solana is stale. It still says who plays and
      // when the match ends, which is all a rescue needs.
      if (this.delegated) this.held = program.decode(Buffer.from(info.data));
      else this.load(info.data);
    } else if (this.delegated && info.owner.equals(program.PROGRAM)) {
      this.load(info.data);
    }
    this.wakers.splice(0).forEach((wake) => wake(true));
  }

  /**
   * The account is gone. Only a paid match can be closed, and either player may close it
   * while the other still looks at the result, so the result stays. A match whose end we
   * never saw has nothing left to show.
   */
  closed() {
    this.delegated = false;
    if (!this.state) return;

    this.state = this.state.phase === Phase.FINISHED ? { ...this.state, settled: true } : null;
  }

  /** Resolves true on the next update, false if none came in time. */
  nextUpdate(ms) {
    return new Promise((done) => {
      this.wakers.push(done);
      setTimeout(() => done(false), ms);
    });
  }

  async read(chain) {
    const match = this.match;
    const { value, context } = await this[chain].getAccountInfoAndContext(match, "processed");
    if (match !== this.match) return;
    // Nothing on the rollup only means the match is not there yet.
    if (value || chain === "base") this.receive(chain, value, context.slot);
    if (value && chain === "er") this.silentSince = 0;
  }

  /** Reads the match from wherever it lives now. */
  async refresh() {
    if (!this.match) return null;
    await this.read("base");
    if (this.delegated) {
      this.silentSince ||= Date.now();
      await this.read("er").catch((failure) => {
        if (!this.overdue()) throw failure;
      });
      // A validator that stopped answering must not hide a match to rescue.
      if (this.overdue()) this.state ??= this.held;
    }
    return this.state;
  }

  /**
   * What the player waits for when the rollup stops answering: to ask for the match back,
   * or to get it. `at` is when, in unix seconds. Null while all is well.
   */
  get stalled() {
    const silent = this.silentSince && Date.now() - this.silentSince > SILENT_MS;
    if (!this.delegated || !this.held || this.seat < 0 || !(silent || this.overdue())) return null;

    const { stake, endsAt } = this.held;
    return { asked: !!this.takeAt, at: this.takeAt || endsAt + program.RESCUE_MARGIN_SECONDS, stake };
  }

  /** Whether a delegated match has waited long enough to be taken back. */
  overdue() {
    const end = this.held?.endsAt;
    return !!end && this.now() > end + program.RESCUE_MARGIN_SECONDS;
  }

  load(data) {
    if (!this.raw?.equals(data)) this.changedAt = Date.now();
    this.raw = Buffer.from(data);
    this.state = program.decode(this.raw);
  }

  get seat() {
    // Solana still says who plays when the rollup cannot be read.
    const state = this.state ?? this.held;
    if (!state) return -1;
    return state.players.findIndex((player) => player.wallet.equals(this.purse));
  }

  /** `others` are keys that sign besides the payer. */
  async send(connection, instructions, sign, others = []) {
    const transaction = new Transaction().add(...instructions);
    transaction.feePayer = sign.publicKey;
    transaction.recentBlockhash = (await connection.getLatestBlockhash()).blockhash;
    const signed = await sign.sign(transaction);
    if (others.length) signed.partialSign(...others);
    const raw = signed.serialize();

    // Polls for the status: websocket confirmation expires on transactions that landed.
    const start = Date.now();
    let signature;
    while (Date.now() - start < TIMEOUT_MS) {
      signature = await connection.sendRawTransaction(raw, { skipPreflight: true });
      for (let i = 0; i < 10; i++) {
        const [status] = (await connection.getSignatureStatuses([signature])).value;
        const final = status && status.confirmationStatus !== "processed";
        // An error in a block that is dropped is not a refusal yet.
        if (final && status.err) throw refusal(status.err);
        if (final) return signature;
        await pause(connection === this.er ? ER_POLL_MS : BASE_POLL_MS);
      }
    }
    throw new Error("The network did not confirm in time");
  }

  get signer() {
    const session = this.session;
    return {
      publicKey: session.publicKey,
      sign: async (transaction) => {
        transaction.sign(session);
        return transaction;
      },
    };
  }

  onBase(...instructions) {
    return this.send(this.base, instructions, this.signer);
  }

  onRollup(instruction) {
    return this.send(this.er, [instruction], this.signer);
  }

  async until(check, label, timeout = TIMEOUT_MS) {
    const start = Date.now();
    while (Date.now() - start < timeout) {
      if (this.state && check()) return this.state;
      if (!(await this.nextUpdate(PUSH_WAIT_MS))) await this.refresh();
    }
    throw new Error(`Timed out: ${label}`);
  }

  /** A match for a friend: only who has the link, with its key, can join. */
  create(stake) {
    return this.place(stake, { guestKey: Keypair.generate() });
  }

  /** Whether the empty seat waits for someone else. */
  get kept() {
    const guest = this.state?.guest;
    if (!guest || guest.equals(this.purse)) return false;

    return !this.guestKey?.publicKey.equals(guest);
  }

  /**
   * Stakes on a new match. `before` and `after` make instructions for its address, in the
   * same transaction. The id is when it was made, unless both players must know it. The
   * second seat is kept for the rival of a rematch, or for whoever holds `guestKey`.
   */
  async place(stake, { id, rematch = null, guestKey = null, before = () => [], after = () => [] } = {}) {
    await this.syncClock();
    const matchId = id ?? Math.round(this.now() * 1000);
    const session = this.session.publicKey;
    const match = program.matchAddress(this.purse, matchId);
    const guest = rematch?.rival ?? guestKey?.publicKey;
    const instructions = [
      ...before(match), program.create(session, this.purse, match, matchId, stake, guest), ...after(match),
    ];
    await this.settleLast();

    // Follow it before the stake leaves: a transaction we lose sight of may still land.
    this.forget();
    this.follow(match);
    this.rematching = rematch;
    this.guestKey = guestKey;
    this.placed();
    try {
      await this.onBase(...instructions);
    } catch (failure) {
      if (!failure.refused) throw failure;

      // Another tab may have made this very match. Then the page must keep its address.
      const there = await this.matchAt(match).catch(() => true);
      if (!there) this.unplaced();
      this.forget();
      throw failure;
    }
    await this.refresh();
    return this.until(() => !this.delegated, "new match");
  }

  /** A stake is about to leave for the match we follow. The page keeps its address for a reload. */
  placed() {
    this.placedAt = Date.now();
    this.onPlaced?.(this.match);
  }

  /** The program refused the stake, so nothing is on its way. */
  unplaced() {
    this.placedAt = 0;
    this.onPlaced?.(null);
  }

  /** Refuses to drop a match or stake again while the last stake may still be on its way. */
  async settleLast() {
    if (this.match && !this.state && this.seat >= 0) throw new Error("Your match is still loading");
    if (!this.match || !this.placedAt || this.seat >= 0) return;

    await this.refresh();
    if (this.seat >= 0) throw new Error("Your match just opened");
    if (Math.abs(Date.now() - this.placedAt) < LANDING_MS) throw new Error("Still checking your last stake. Try again in a minute");
  }

  /** Any match at `address`, as Solana last saw it, also while the rollup has it. */
  async matchAt(address) {
    const account = await this.base.getAccountInfo(address, "confirmed");
    const ours = account && [program.PROGRAM, program.DELEGATION].some((owner) => account.owner.equals(owner));
    return ours && account.data.length === program.MATCH_LEN ? program.decode(Buffer.from(account.data)) : null;
  }

  /** The match at `address` if it still waits for a second player on Solana. */
  async waiting(address) {
    const account = await this.base.getAccountInfo(address, "confirmed");
    if (!account?.owner.equals(program.PROGRAM) || account.data.length !== program.MATCH_LEN) return null;

    const state = program.decode(Buffer.from(account.data));
    const open = state.phase === Phase.LOBBY && !state.settled
      && state.players[1].wallet.equals(PublicKey.default);
    return open ? state : null;
  }

  async readQueue(stake) {
    await this.syncClock();
    const account = await this.base.getAccountInfo(program.queueAddress(stake), "confirmed");
    return account ? program.decodeQueue(account.data) : null;
  }

  /**
   * What the queue of a stake says: the match it names, its age in seconds, and that
   * match's state if it still waits and the entry is fresh. Without a state the entry
   * is dead, and an enqueue may replace it. Null when no one ever queued at this stake.
   */
  async queueEntry(stake) {
    const entry = await this.readQueue(stake);
    if (!entry) return null;

    const age = this.now() - entry.at;
    const state = age < QUEUE_FRESH_SECONDS ? await this.queuedAt(entry.match, stake) : null;
    return { ...entry, age, state };
  }

  /** A match that waits for anyone at this stake. Its creator may have swapped it for another. */
  async queuedAt(address, stake) {
    const state = await this.waiting(address);
    return state?.queued && state.stake === stake && !state.guest ? state : null;
  }

  /**
   * Joins the match that waits at this stake, or waits in the queue for someone else.
   * It stakes once: another round starts only after the transaction before it was
   * refused. Anything else, a timeout included, may have landed, so it throws.
   */
  async find(stake) {
    await this.settleLast();

    // The program refused to replace an entry, so it is fresh whatever our own clock says.
    let taken = false;
    for (let round = 0; round < FIND_ROUNDS; round++) {
      const entry = await this.queueEntry(stake);
      if (taken && entry && !entry.state) entry.state = await this.queuedAt(entry.match, stake);
      if (!taken && this.fading(entry)) {
        await pause((QUEUE_FRESH_SECONDS - entry.age + 1) * 1000);
        continue;
      }

      try {
        await (entry?.state ? this.meet(entry, stake) : this.queueUp(stake, entry));
        return;
      } catch (failure) {
        if (!failure.refused) throw failure;

        // Never keep following a match that was not ours to join.
        this.forget();
        taken = failure.code === QUEUE_TAKEN;
        if (!taken && sameEntry(entry, await this.queueEntry(stake))) throw failure;
      }
    }
    throw new Error("Too many players at once. Try again");
  }

  /** An entry too old to join and too fresh to replace: it is about to go stale. Our own is not. */
  fading(entry) {
    if (!entry?.state || entry.age < QUEUE_FRESH_SECONDS - FRESH_MARGIN_SECONDS) return false;

    return !entry.state.players[0].wallet.equals(this.purse);
  }

  /** Opens the match in the queue, and joins it unless it is our own. */
  async meet(entry, stake) {
    const own = entry.state.players[0].wallet.equals(this.purse);
    await this.open(entry.match);
    if (own) {
      this.enqueuedAt = entry.at;
      return;
    }
    await this.join(stake);
  }

  /** Creates a match and takes the queue with it, in one transaction. */
  async queueUp(stake, entry) {
    const session = this.session.publicKey;
    // The program wants the match the queue names now, or the new one when it names none.
    const after = (match) => [program.enqueue(session, match, stake, entry?.match ?? match)];
    await this.place(stake, { after });
    this.enqueuedAt = this.now();
  }

  /** Whether our own match waits with nobody in it. */
  get waitsAlone() {
    const state = this.state;
    if (!state || this.delegated || state.phase !== Phase.LOBBY) return false;

    return this.seat === 0 && state.players[1].wallet.equals(PublicKey.default);
  }

  /** Whether it waits in the queue. */
  get alone() {
    return this.waitsAlone && this.state.queued;
  }

  /** Whether the match we look at was played and paid, so both players may want another. */
  get canRematch() {
    const state = this.state;
    if (!state?.settled || this.seat < 0 || state.players[1].wallet.equals(PublicKey.default)) return false;

    return state.turnCount > 0 || state.picksMade > 0;
  }

  /** What both players know without talking: who the rival is, and the id of the next match. */
  nextMatch() {
    const { stake, matchId, players } = this.state;
    return { stake, id: matchId + 1, seat: this.seat, rival: players[1 - this.seat].wallet, at: this.now() };
  }

  /** The rival's offer of a rematch. One at another stake is not what the button says. */
  async rivalOffer({ rival, id, stake }) {
    const address = program.matchAddress(rival, id);
    const state = await this.waiting(address);
    if (state?.stake !== stake || !state.guest?.equals(this.purse)) return null;

    // An older one was left behind by a page that closed. Nobody would start that match.
    const madeAt = state.deadline - program.LOBBY_SECONDS;
    return this.now() < madeAt + REMATCH_SECONDS ? address : null;
  }

  /** Plays the same rival at the same stake: joins their offer, or makes one. */
  async rematch() {
    if (!this.canRematch) throw new Error("This match has no rematch");

    const next = this.nextMatch();
    const old = this.match;
    const theirs = program.matchAddress(next.rival, next.id);
    const joined = await this.matchAt(theirs);
    if (joined && !joined.settled && joined.players[1].wallet.equals(this.purse)) {
      // Another tab accepted already.
      await this.open(theirs);
      return;
    }
    const offer = await this.rivalOffer(next);
    // Its rent goes back to the house. Either player may do it, so losing the race is fine.
    this.onBase(program.closeMatch(old)).catch(() => {});
    if (offer) return this.joinOffer(offer, next.stake);

    const address = program.matchAddress(this.purse, next.id);
    const mine = await this.matchAt(address);
    if (mine && !mine.settled) {
      // Another tab made the offer already, so its minute has begun.
      await this.open(address);
      this.rematching = { ...next, at: mine.deadline - program.LOBBY_SECONDS };
      return;
    }
    // An offer we took back earlier still holds the address until it is closed.
    const before = (match) => (mine ? [program.closeMatch(match)] : []);
    await this.place(next.stake, { id: next.id, rematch: next, before });
  }

  async joinOffer(offer, stake) {
    await this.open(offer);
    if (this.state?.stake !== stake) {
      this.forget();
      throw new Error("Your rival left");
    }
    try {
      await this.join(stake);
    } catch (failure) {
      if (!failure.refused) throw failure;

      this.forget();
      if (await this.waiting(offer)) throw failure;
      throw new Error("Your rival left");
    }
  }

  /**
   * Looks after a rematch. On the result screen it notes whether the rival made an offer.
   * While ours waits, it says MEET when both offered and ours is the one to give up, or
   * EXPIRE when nobody answered.
   */
  async tendRematch() {
    if (this.canRematch) {
      this.offered = !!(await this.rivalOffer(this.nextMatch()));
      return "";
    }
    const next = this.rematching;
    if (!next || !this.waitsAlone) return "";
    if (next.seat === 1 && (await this.rivalOffer(next))) return MEET;
    return this.now() - next.at > REMATCH_SECONDS ? EXPIRE : "";
  }

  /** Takes our offer back. False when the rival was faster and the match is on. */
  async takeBack() {
    await this.refresh();
    if (!this.waitsAlone) return false;

    await this.cancel();
    return !!this.state?.settled;
  }

  /** Both players offered. The one who sat second gives up their own offer and joins the other. */
  async meetRival() {
    const next = this.rematching;
    if (!(await this.takeBack())) return;

    await this.closeMatch().catch(() => {});
    const offer = await this.rivalOffer(next);
    if (offer) return this.joinOffer(offer, next.stake);
    this.unanswered = true;
  }

  /** Nobody answered: the stake and the match cost come back. */
  async expireRematch() {
    if (!(await this.takeBack())) return;

    this.unanswered = true;
    await this.closeMatch().catch(() => {});
  }

  /**
   * Asks the queue again once a minute, so our match stays the one that waits. Says
   * DISPLACED when another player holds the queue, or when our match ran out while this
   * device slept.
   */
  async keepWaiting() {
    if (!this.alone || this.now() - this.enqueuedAt < ENQUEUE_EVERY_SECONDS) return "";

    // Set first, so that a failure waits the same minute before trying again.
    this.enqueuedAt = this.now();
    const { stake } = this.state;
    const entry = await this.readQueue(stake);
    // After a reload we do not know when we asked last: the queue does.
    const lastAt = entry?.match.equals(this.match) ? entry.at : 0;
    if (this.now() - lastAt < ENQUEUE_EVERY_SECONDS) {
      this.enqueuedAt = lastAt;
      return "";
    }

    try {
      await this.onBase(
        program.enqueue(this.session.publicKey, this.match, stake, entry?.match ?? this.match));
    } catch (failure) {
      if ([QUEUE_TAKEN, TOO_LATE].includes(failure.code)) return DISPLACED;
      throw failure;
    }
    return "";
  }

  /**
   * Gives up a match that lost its place in the queue. It does not look for another one:
   * the player may be away, and would lose a match that started without them.
   */
  async giveUp() {
    await this.refresh();
    // Someone joined while we were deciding: this match is the one to play.
    if (this.alone) await this.cancel();
  }

  /** `stake` is what the player saw. The match may be another one by now, at the same address. */
  async join(stake, validator) {
    await this.settleLast();
    // Someone sat down, or the match was taken back, between the look and this.
    if (!this.state) throw refusal({ InstructionError: [0, { Custom: WRONG_PHASE }] });
    if (this.kept) throw refusal({ InstructionError: [0, { Custom: SEAT_KEPT }] });
    if (this.state.stake !== stake) throw refusal({ InstructionError: [0, { Custom: OTHER_STAKE }] });

    const session = this.session.publicKey;
    // A key that is not for this seat has no business in the transaction.
    const { guest } = this.state;
    const key = guest && this.guestKey?.publicKey.equals(guest) ? this.guestKey : null;
    this.placed();
    try {
      await this.send(this.base, [
        program.join(session, this.purse, this.match, stake, key?.publicKey),
        program.delegate(session, this.match, validator),
      ], this.signer, key ? [key] : []);
    } catch (failure) {
      if (!failure.refused) throw failure;

      // Another tab of this player may have joined first. Then the match is on.
      await this.refresh().catch(() => {});
      if (this.seat !== 1) {
        this.unplaced();
        throw failure;
      }
    }
    await this.refresh();
    return this.until(() => this.delegated, "joining");
  }

  async cancel() {
    try {
      await this.onBase(program.cancel(this.session.publicKey, this.match, this.state));
    } catch (failure) {
      await this.refresh();
      // Someone joined first, so the match is on.
      if (failure.refused && this.delegated) return this.state;
      throw failure;
    }
    return this.until(() => this.state.phase === Phase.FINISHED, "refund");
  }

  /** Gives the rent of a paid match back to the house. Fails quietly if someone already did. */
  async closeMatch() {
    if (!this.state?.settled || this.delegated) return;

    await this.onBase(program.closeMatch(this.match));
  }

  async move(ix, data) {
    const before = this.raw;
    await this.onRollup(program.move(ix, this.session.publicKey, this.match, data));
    return this.until(() => !this.raw.equals(before), "move");
  }

  draw(ix, data) {
    return this.random(program.draw(ix, this.session.publicKey, this.match, data));
  }

  /** Sends a move that asks VRF and waits for the answer. */
  async random(instruction) {
    const start = Date.now();
    const before = this.raw;
    await this.onRollup(instruction);
    const state = await this.until(
      () => !this.raw.equals(before) && !WAITING.includes(this.state.phase), "randomness");
    this.vrfMs = Date.now() - start;
    return state;
  }

  /** Also schedules the crank that ends idle matches and pays out. */
  start() {
    return this.random(program.start(this.session.publicKey, this.match));
  }

  pick(index, die, slot) {
    return this.move(Ix.PICK, [index, die, slot]);
  }

  roll() {
    return this.draw(Ix.ROLL);
  }

  /** die: the one to reroll, or KEEP. */
  commit(die) {
    return this.draw(Ix.COMMIT, [die]);
  }

  retry() {
    return this.draw(Ix.RETRY);
  }

  async claim() {
    const instruction = program.claimTimeout(this.match);
    if (this.delegated) await this.onRollup(instruction);
    else await this.onBase(instruction);
    return this.until(() => this.state.phase === Phase.FINISHED, "timeout");
  }

  /** Brings a finished match back to Solana. */
  async close() {
    await this.onRollup(program.close(this.session.publicKey, this.match));
    return this.until(() => !this.delegated, "commit to Solana");
  }

  /** Waits for the crank's payout, and does it by hand if none comes. */
  async collect() {
    await this.refresh();
    await this.until(() => this.state.settled, "payout", PAYOUT_WAIT_MS).catch(() => {});
    if (!this.state.settled && this.delegated) {
      await this.tolerate(() => this.close(), () => !this.delegated);
    }
    if (this.state.settled) return this.state;

    const pay = async () => {
      this.payout = await this.onBase(program.settle(this.match, this.state));
      await this.until(() => this.state.settled, "payout");
    };
    await this.tolerate(pay, () => this.state.settled);
    return this.state;
  }

  /**
   * Gets a match moving again: does the crank's job if it has stopped, and takes
   * back a match that ran past its end with nobody to draw it.
   */
  async nudge() {
    if (Date.now() - this.changedAt < STALLED_MS) return;

    const { phase, endsAt } = this.state;
    if (phase === Phase.LOBBY && !this.delegated) return this.handOver();
    // A validator that stopped answering needs the rescue below instead.
    if (phase === Phase.LOBBY && this.delegated && !this.overdue()) return this.endUnstarted();

    const over = endsAt > 0 && this.now() > endsAt;
    if (!this.delegated) {
      // A validator asked for a match may return it unfinished.
      if (!over || phase === Phase.FINISHED) return;
      this.changedAt = Date.now();
      return this.onBase(
        program.claimTimeout(this.match), program.settle(this.match, this.state));
    }

    const overdue = this.overdue();
    if (!overdue && !over && phase !== Phase.FINISHED) return;

    this.changedAt = Date.now();
    if (overdue) return this.reclaim();
    await this.onRollup(program.tick(this.match));
  }

  /**
   * A joiner delegates in the same transaction. One who did not is holding the match back,
   * so do it for them, or take the stakes back once the program no longer allows it.
   */
  async handOver() {
    const joined = !this.state.players[1].wallet.equals(PublicKey.default);
    if (!joined || this.seat < 0) return;

    this.changedAt = Date.now();
    if (this.now() > this.state.deadline) return this.cancel();
    await this.onBase(program.delegate(this.session.publicKey, this.match));
  }

  /**
   * Only the creator starts a match, and the crank only exists once it has. When the
   * creator never does, the deadline passes and anyone may end it in a draw.
   */
  async endUnstarted() {
    const late = this.now() - this.state.deadline;
    if (late < START_GRACE_SECONDS) return;

    this.changedAt = Date.now();
    await this.tolerate(() => this.claim(), () => this.state?.phase === Phase.FINISHED);
    await this.collect();
  }

  /** Asks the validator for the match, and takes it when the wait for that is over. */
  async reclaim() {
    const match = this.match;
    const read = (address) => this.base.getAccountInfo(address, "confirmed");
    const request = await read(program.requestAddress(match));
    if (!request) return this.onBase(...(await this.houseTopUp()), program.requestRescue(match));
    const wait = program.expirySlot(request.data) - (await this.base.getSlot("confirmed"));
    this.takeAt = this.now() + Math.max(0, wait) * SLOT_SECONDS;
    if (wait > 0) return;

    const record = await read(program.commitRecordAddress(match));
    const reimbursement = record ? program.committer(record.data) : program.HOUSE;
    await this.onBase(program.rescue(match, this.held, reimbursement));
  }

  /** What the house lacks to pay the rent of a request. It gets that rent back. */
  async houseTopUp() {
    const [held, floor, rent] = await Promise.all([
      this.base.getBalance(program.HOUSE),
      this.base.getMinimumBalanceForRentExemption(0),
      this.base.getMinimumBalanceForRentExemption(program.REQUEST_LEN),
    ]);
    const lamports = floor + rent - held;
    if (lamports <= 0) return [];

    const fromPubkey = this.session.publicKey;
    return [SystemProgram.transfer({ fromPubkey, toPubkey: program.HOUSE, lamports })];
  }

  /** The crank's payout is not a transaction of ours: look it up for the receipt. */
  async findPayout() {
    if (this.payout || !this.state?.settled) return;

    const vault = program.vaultAddress(this.match);
    const [latest] = await this.base.getSignaturesForAddress(vault, { limit: 1 });
    this.payout = latest?.signature ?? "";
  }

  /** The other party may do the same step first: that is success too. */
  async tolerate(step, done) {
    try {
      await step();
    } catch (failure) {
      await this.refresh();
      if (!done()) throw failure;
    }
  }
}
