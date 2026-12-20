// Plays matches: sends the instructions and follows the account across both chains.
import { Connection, PublicKey, SystemProgram, Transaction } from "@solana/web3.js";
import { Buffer } from "buffer";
import * as program from "./protocol.js";
import { Ix, Phase, WAITING } from "./protocol.js";

const TIMEOUT_MS = 30_000;
const BASE_POLL_MS = 400;
const ER_POLL_MS = 30;
/** Read the account if no push arrives for this long. */
const PUSH_WAIT_MS = 600;
/** The crank pays out within seconds of the last move. */
const PAYOUT_WAIT_MS = 8_000;
/** A crank that has not acted for this long has stopped. */
const STALLED_MS = 12_000;
/** The phases in which the bot has a move to make. */
/** Left on a demo owner so it can pay its own fees and purse rent. */
const DEMO_SPARE = 3_000_000;
const BOT_MOVES = [Phase.DRAFT, Phase.TURN_START, Phase.CHOOSING];

const ERRORS = [
  "Not possible right now", "That choice is not allowed", "Not your move",
  "Stake must be 0.01 to 0.1 SOL", "Too early", "Already paid out", "Stale randomness",
  "Unknown validator", "Unknown oracle",
];

/** The session pays network fees and fronts the rent of a delegation. */
const GAS_TARGET = 15_000_000;
const GAS_MIN = 6_000_000;

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

function explain(error) {
  const code = error?.InstructionError?.[1]?.Custom;
  return ERRORS[code] ?? JSON.stringify(error);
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
    const account = await this.base.getAccountInfo(this.purse, "confirmed");
    return !!account && Buffer.from(account.data).equals(this.session.publicKey.toBuffer());
  }

  /**
   * One approval: allows this session, moves lamports into the purse and tops up
   * its fees. `bank` is a keypair that first gives a demo owner the money.
   */
  async fund(lamports, bank) {
    const owner = this.owner.publicKey;
    const session = this.session.publicKey;
    const transfer = (from, toPubkey, amount) =>
      SystemProgram.transfer({ fromPubkey: from, toPubkey, lamports: amount });

    const held = await this.base.getBalance(session);
    const gas = held < GAS_MIN ? GAS_TARGET - held : 0;
    const instructions = [program.fund(owner, session)];
    if (lamports > 0) instructions.push(transfer(owner, this.purse, lamports));
    if (gas > 0) instructions.push(transfer(owner, session, gas));

    if (!bank) return this.send(this.base, instructions, this.owner);

    instructions.unshift(transfer(bank.publicKey, owner, lamports + gas + DEMO_SPARE));
    return this.send(this.base, instructions, {
      publicKey: bank.publicKey,
      sign: async (transaction) => {
        transaction.partialSign(bank);
        return this.owner.sign(transaction);
      },
    });
  }

  async airdrop(lamports) {
    const signature = await this.base.requestAirdrop(this.owner.publicKey, lamports);
    await this.base.confirmTransaction(signature, "confirmed");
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
    this.raw = null;
    this.delegated = false;
    this.vrfMs = 0;
    this.payout = "";
    this.changedAt = Date.now();
  }

  async open(address) {
    this.forget();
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

    if (chain === "base") {
      this.delegated = info.owner.equals(program.DELEGATION);
      // While delegated, the copy on Solana is stale.
      if (!this.delegated) this.load(info.data);
    } else if (this.delegated && info.owner.equals(program.PROGRAM)) {
      this.load(info.data);
    }
    this.wakers.splice(0).forEach((wake) => wake(true));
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
    if (value && match === this.match) this.receive(chain, value, context.slot);
  }

  /** Reads the match from wherever it lives now. */
  async refresh() {
    if (!this.match) return null;
    await this.read("base");
    if (this.delegated) await this.read("er");
    return this.state;
  }

  load(data) {
    if (!this.raw?.equals(data)) this.changedAt = Date.now();
    this.raw = Buffer.from(data);
    this.state = program.decode(this.raw);
  }

  get seat() {
    if (!this.state) return -1;
    return this.state.players.findIndex((player) => player.wallet.equals(this.purse));
  }

  async send(connection, instructions, sign) {
    const transaction = new Transaction().add(...instructions);
    transaction.feePayer = sign.publicKey;
    transaction.recentBlockhash = (await connection.getLatestBlockhash()).blockhash;
    const raw = (await sign.sign(transaction)).serialize();

    // Polls for the status: websocket confirmation expires on transactions that landed.
    const start = Date.now();
    let signature;
    while (Date.now() - start < TIMEOUT_MS) {
      signature = await connection.sendRawTransaction(raw, { skipPreflight: true });
      for (let i = 0; i < 10; i++) {
        const [status] = (await connection.getSignatureStatuses([signature])).value;
        if (status?.err) throw new Error(explain(status.err));
        if (status && status.confirmationStatus !== "processed") return signature;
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

  async create(stake, vsBot) {
    const matchId = Date.now();
    const session = this.session.publicKey;
    const match = program.matchAddress(this.purse, matchId);
    const instructions = [program.create(session, this.purse, match, matchId, stake, vsBot)];
    // A bot match needs nobody else, so it goes to the rollup at once.
    if (vsBot) instructions.push(program.delegate(session, match));

    await this.onBase(...instructions);
    this.forget();
    this.follow(match);
    await this.refresh();
    return this.until(() => this.delegated === vsBot, "new match");
  }

  async join() {
    const session = this.session.publicKey;
    await this.onBase(
      program.join(session, this.purse, this.match),
      program.delegate(session, this.match),
    );
    await this.refresh();
    return this.until(() => this.delegated, "joining");
  }

  async cancel() {
    await this.onBase(program.cancel(this.session.publicKey, this.match, this.state));
    return this.until(() => this.state.phase === Phase.FINISHED, "refund");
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

  /** Also schedules the crank that plays the bot, ends idle matches and pays out. */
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

  /** Does the crank's job if it has stopped: move the bot, or close and pay. */
  async nudge() {
    if (!this.delegated || Date.now() - this.changedAt < STALLED_MS) return;

    const { phase, turn, vsBot } = this.state;
    const botWaits = vsBot && turn === 1 && BOT_MOVES.includes(phase);
    if (!botWaits && phase !== Phase.FINISHED) return;

    this.changedAt = Date.now();
    await this.onRollup(program.tick(this.match));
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
