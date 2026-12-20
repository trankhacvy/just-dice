// Plays matches: sends the instructions and follows the account across both chains.
import { Connection, PublicKey, Transaction } from "@solana/web3.js";
import { Buffer } from "buffer";
import * as program from "./protocol.js";
import { Ix, Phase, WAITING } from "./protocol.js";

const TIMEOUT_MS = 30_000;
const BASE_POLL_MS = 400;
const ER_POLL_MS = 30;

const ERRORS = [
  "Not possible right now", "That choice is not allowed", "Not your move",
  "Stake must be 0.01 to 0.1 SOL", "Too early", "Already paid out", "Stale randomness",
  "Unknown validator", "Unknown oracle",
];

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

function explain(error) {
  const code = error?.InstructionError?.[1]?.Custom;
  return ERRORS[code] ?? JSON.stringify(error);
}

export class Client {
  /**
   * wallet: { publicKey, sign(transaction) } pays stakes on Solana.
   * session: Keypair that signs moves on the rollup, with no SOL and no prompts.
   */
  constructor({ wallet, session, baseRpc = program.BASE_RPC, erRpc = program.ER_RPC }) {
    this.wallet = wallet;
    this.session = session;
    this.base = new Connection(baseRpc, "confirmed");
    this.er = new Connection(erRpc, "confirmed");
    this.forget();
  }

  balance() {
    return this.base.getBalance(this.wallet.publicKey);
  }

  async airdrop(lamports) {
    const signature = await this.base.requestAirdrop(this.wallet.publicKey, lamports);
    await this.base.confirmTransaction(signature, "confirmed");
  }

  forget() {
    this.match = null;
    this.state = null;
    this.raw = null;
    this.delegated = false;
    this.vrfMs = 0;
    this.payout = "";
  }

  async open(address) {
    this.forget();
    this.match = new PublicKey(address);
    return this.refresh();
  }

  /** Reads the match from wherever it lives now. */
  async refresh() {
    if (!this.match) return null;
    const match = this.match;
    const onBase = await this.base.getAccountInfo(match, "processed");
    if (!onBase) return this.state;

    this.delegated = onBase.owner.equals(program.DELEGATION);
    const info = this.delegated ? await this.er.getAccountInfo(match, "processed") : onBase;
    if (info && match === this.match) this.load(info.data);
    return this.state;
  }

  /** The cheap read for a delegated match. */
  async peek() {
    const info = await this.er.getAccountInfo(this.match, "processed");
    if (info) this.load(info.data);
    return this.state;
  }

  load(data) {
    this.raw = Buffer.from(data);
    this.state = program.decode(this.raw);
  }

  get seat() {
    if (!this.state) return -1;
    return this.state.players.findIndex((player) => player.wallet.equals(this.wallet.publicKey));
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

  onBase(...instructions) {
    return this.send(this.base, instructions, this.wallet);
  }

  onRollup(instruction) {
    const session = this.session;
    return this.send(this.er, [instruction], {
      publicKey: session.publicKey,
      sign: async (transaction) => {
        transaction.sign(session);
        return transaction;
      },
    });
  }

  async until(check, label) {
    const start = Date.now();
    while (Date.now() - start < TIMEOUT_MS) {
      if (await check()) return this.state;
      await pause(ER_POLL_MS);
    }
    throw new Error(`Timed out: ${label}`);
  }

  async create(stake, vsBot) {
    const matchId = Date.now();
    const wallet = this.wallet.publicKey;
    const match = program.matchAddress(wallet, matchId);
    const instructions = [
      program.create(wallet, match, matchId, stake, this.session.publicKey, vsBot),
    ];
    // A bot match needs nobody else, so one approval covers both.
    if (vsBot) instructions.push(program.delegate(wallet, match));

    await this.onBase(...instructions);
    this.forget();
    this.match = match;
    return this.until(async () => (await this.refresh()) && this.delegated === vsBot, "new match");
  }

  async join() {
    const wallet = this.wallet.publicKey;
    await this.onBase(
      program.join(wallet, this.match, this.session.publicKey),
      program.delegate(wallet, this.match),
    );
    return this.until(async () => (await this.refresh()) && this.delegated, "joining");
  }

  async cancel() {
    await this.onBase(program.cancel(this.wallet.publicKey, this.match, this.state));
    return this.until(async () => (await this.refresh()).phase === Phase.FINISHED, "refund");
  }

  async move(ix, data) {
    const before = this.raw;
    await this.onRollup(program.move(ix, this.session.publicKey, this.match, data));
    return this.until(async () => (await this.peek()) && !this.raw.equals(before), "move");
  }

  async draw(ix, data) {
    const start = Date.now();
    await this.onRollup(program.draw(ix, this.session.publicKey, this.match, data));
    const state = await this.until(
      async () => !WAITING.includes((await this.peek()).phase), "randomness");
    this.vrfMs = Date.now() - start;
    return state;
  }

  start() {
    return this.draw(Ix.START);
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
    return this.until(async () => (await this.refresh()).phase === Phase.FINISHED, "timeout");
  }

  /** Brings a finished match back to Solana. */
  async close() {
    await this.onRollup(program.close(this.session.publicKey, this.match));
    return this.until(async () => (await this.refresh()) && !this.delegated, "commit to Solana");
  }

  /** Pays the vault out, closing first if the match is still on the rollup. */
  async collect() {
    await this.refresh();
    if (this.delegated) await this.tolerate(() => this.close(), () => !this.delegated);
    if (this.state.settled) return this.state;

    const pay = async () => {
      this.payout = await this.onBase(program.settle(this.match, this.state));
      await this.until(async () => (await this.refresh()).settled, "payout");
    };
    await this.tolerate(pay, () => this.state.settled);
    return this.state;
  }

  /** The other player may do the same step first: that is success too. */
  async tolerate(step, done) {
    try {
      await step();
    } catch (failure) {
      await this.refresh();
      if (!done()) throw failure;
    }
  }
}
