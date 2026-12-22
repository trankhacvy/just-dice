// Chain giả để thử giao diện: cùng giao diện với Client, luật chép từ program/rules.
// ?fake bật; thêm &hp=20 cho trận ngắn, &broke cho ví rỗng, &invite cho màn được mời.
import { Keypair, LAMPORTS_PER_SOL, PublicKey } from "@solana/web3.js";
import { INVITED_START_SECONDS, KEEP, Phase, QUEUED_START_SECONDS } from "./protocol.js";

const Face = { BLANK: 0, SWORD: 1, MAGIC: 2, SHIELD: 3, HEAL: 4, POISON: 5, BOMB: 6 };
const POWER = [0, 6, 4, 5, 8, 3, 0];
const SNAKE = [0, 1, 1, 0, 0, 1];
const WANTED = [1, 2, 5, 4, 3, 6];
const MAX_HP = 60;
const MAX_TURNS = 30;
const TURN_SECONDS = 60;
const REMATCH_SECONDS = 60;
const TX_MS = 1500;
const VRF_MS = 300;
const RIVAL_MS = 1100;
// Bot chờ lâu hơn trước khi gieo, để lượt trước diễn xong.
const BOT_ROLL_MS = 4000;
const PAYOUT_MS = 1500;
const JOIN_MS = 4000;
const AIRDROP = 0.5 * LAMPORTS_PER_SOL;
const POCKET = 2 * LAMPORTS_PER_SOL;
// Thời gian người chơi bấm đồng ý trong Phantom.
const APPROVE_MS = 2200;

const pause = (ms) => new Promise((done) => setTimeout(done, ms));
const random = (bound) => Math.floor(Math.random() * bound);
const anyone = () => Keypair.generate().publicKey;

export class FakeClient {
  constructor(params) {
    this.broke = params.has("broke");
    this.offers = params.has("offer");
    this.joinMs = Number(params.get("join") ?? JOIN_MS);
    this.maxHp = Number(params.get("hp") ?? MAX_HP);
    this.invited = params.has("invite");
    this.pockets = new Map();
    this.purses = new Map();
    this.useOwner({ publicKey: anyone() });
    this.forget();
  }

  /** Mỗi chủ có ví game và ví riêng. Ở chain giả ví game chính là khoá của chủ. */
  useOwner(owner) {
    this.owner = owner;
    this.purse = owner.publicKey;
  }

  forget() {
    this.match = null;
    this.state = null;
    this.delegated = false;
    this.vrfMs = 0;
    this.payout = "";
    this.rematching = null;
    this.offered = false;
    this.unanswered = false;
    this.changed = Date.now();
  }

  get seat() {
    if (!this.state) return -1;
    return this.state.players.findIndex((player) => player.wallet.equals(this.purse));
  }

  get key() {
    return this.purse.toBase58();
  }

  get lamports() {
    return this.purses.get(this.key)?.lamports ?? 0;
  }

  set lamports(value) {
    this.purses.set(this.key, { lamports: value });
  }

  async balance() {
    return this.lamports;
  }

  async pocket() {
    return this.pockets.get(this.key) ?? POCKET;
  }

  async ready() {
    return this.purses.has(this.key);
  }

  async fund(lamports) {
    await pause(APPROVE_MS);
    const held = await this.pocket();
    if (lamports > held) throw new Error("Not enough SOL in Phantom");
    this.pockets.set(this.key, held - lamports);
    this.lamports += this.broke ? 0 : lamports;
  }

  async cashOut() {
    await pause(APPROVE_MS);
    this.pockets.set(this.key, (await this.pocket()) + this.lamports);
    this.lamports = 0;
  }

  player(wallet) {
    const die = () => [1, 1, 3, 3, 0, 0];
    return { wallet, hp: this.maxHp, shield: 0, poison: 0, poisonTurns: 0, faces: [die(), die(), die()] };
  }

  fresh(creator, joiner, stake, vsBot) {
    this.forget();
    this.match = anyone();
    this.delegated = vsBot;
    this.state = {
      phase: Phase.LOBBY, outcome: 0, turn: 0, turnCount: 0, firstPicker: 0, picksMade: 0,
      pool: [0, 0, 0, 0, 0, 0], rolled: [0, 1, 2], steps: [], vsBot, queued: false, matchId: Date.now(),
      settled: false, stake,
      deadline: Math.floor(Date.now() / 1000) + TURN_SECONDS,
      players: [this.player(creator), this.player(joiner)],
    };
    this.changed = Date.now();
  }

  async open() {
    if (!this.invited) return null;
    this.fresh(anyone(), PublicKey.default, 0.05 * LAMPORTS_PER_SOL, false);
    return this.state;
  }

  async create(stake, vsBot) {
    await pause(TX_MS);
    this.lamports -= stake;
    this.fresh(this.purse, PublicKey.default, stake, vsBot);
  }

  /** Waits in the queue for a stranger. ?join=<ms> says how long until one comes. */
  async find(stake) {
    await this.create(stake, false);
    this.state.queued = true;
  }

  now() {
    return Date.now() / 1000;
  }

  /** The fake rollup always answers. */
  get stalled() {
    return null;
  }

  async settleLast() {}

  get canRematch() {
    return this.state?.settled && !this.state.vsBot && this.state.turnCount > 0;
  }

  /** The rival of the last match comes back after ?join=<ms>. ?offer makes the rival ask first. */
  async rematch() {
    const { stake, players } = this.state;
    const rival = players[1 - this.seat].wallet;
    if (this.offered) {
      await pause(TX_MS);
      this.lamports -= stake;
      this.fresh(rival, this.purse, stake, false);
      return this.seated();
    }
    await this.create(stake, false);
    this.rematching = { at: this.now(), rival };
  }

  async tendRematch() {
    if (this.canRematch) this.offered = this.offers;
    const open = this.state.phase === Phase.LOBBY && this.state.players[1].wallet.equals(PublicKey.default);
    return this.rematching && open && this.now() - this.rematching.at > REMATCH_SECONDS ? "expire" : "";
  }

  async expireRematch() {
    await this.cancel();
    this.unanswered = true;
  }

  async keepWaiting() {
    return "";
  }

  async join(stake = this.state.stake) {
    if (stake !== this.state.stake) throw new Error("The stake changed. Look again");

    await pause(TX_MS);
    this.lamports -= this.state.stake;
    this.state.players[1].wallet = this.purse;
    this.seated();
  }

  /** Someone joined: the match is delegated and its creator has a while to start it. */
  seated() {
    const state = this.state;
    const seconds = state.queued ? QUEUED_START_SECONDS : INVITED_START_SECONDS;
    state.deadline = Math.floor(Date.now() / 1000) + seconds;
    this.delegated = true;
    this.changed = Date.now();
  }

  async cancel() {
    await pause(TX_MS);
    this.lamports += this.state.stake;
    Object.assign(this.state, { phase: Phase.FINISHED, outcome: 1, settled: true });
  }

  /** Phần việc của đối thủ và của crank: nhận kèo, đi lượt, trả thưởng. */
  async refresh() {
    const state = this.state;
    if (!state) return null;
    const waited = Date.now() - this.changed;
    if (state.phase === Phase.FINISHED) {
      if (!state.settled && waited > PAYOUT_MS) this.payOut();
      return state;
    }
    const joined = state.vsBot || !state.players[1].wallet.equals(PublicKey.default);

    if (!joined && this.seat === 0 && waited > this.joinMs) {
      state.players[1].wallet = anyone();
      this.seated();
      return state;
    }
    const rival = 1 - Math.max(this.seat, 0);
    const rolls = state.vsBot && state.phase === Phase.TURN_START;
    if (!joined || waited < (rolls ? BOT_ROLL_MS : RIVAL_MS)) return state;
    if (state.phase === Phase.LOBBY && this.seat === 1) await this.start();
    else if (state.turn !== rival) return state;
    else if (state.phase === Phase.DRAFT) await this.pick();
    else if (state.phase === Phase.TURN_START) await this.roll();
    else if (state.phase === Phase.CHOOSING) await this.commit(KEEP);
    return state;
  }

  async set(phase, ms = VRF_MS) {
    this.state.phase = phase;
    await pause(ms);
    this.changed = Date.now();
    this.state.deadline = Math.floor(Date.now() / 1000) + TURN_SECONDS;
  }

  async start() {
    const state = this.state;
    if (state.phase !== Phase.LOBBY) return;
    await this.set(Phase.DEALING);
    state.firstPicker = random(2);
    state.pool = Array.from({ length: 6 }, () => 1 + random(6));
    state.turn = state.firstPicker;
    state.phase = Phase.DRAFT;
    this.vrfMs = VRF_MS;
  }

  async pick(index, die, slot) {
    const state = this.state;
    await pause(VRF_MS);
    // Lượt của máy thì tự chọn, như program làm với bot.
    if (state.turn !== this.seat) {
      index = WANTED.map((face) => state.pool.indexOf(face)).find((found) => found >= 0);
      die = state.picksMade % 3;
      slot = state.players[state.turn].faces[die].indexOf(Face.BLANK);
    }
    state.players[state.turn].faces[die][slot] = state.pool[index];
    state.pool[index] = Face.BLANK;
    state.picksMade += 1;
    this.changed = Date.now();

    if (state.picksMade < 6) {
      state.turn = SNAKE[state.picksMade] ? 1 - state.firstPicker : state.firstPicker;
      return;
    }
    Object.assign(state, { turn: 1 - state.firstPicker, turnCount: 1, phase: Phase.TURN_START });
  }

  async roll() {
    await this.set(Phase.ROLLING);
    this.state.rolled = [random(6), random(6), random(6)];
    this.state.steps = [];
    this.state.phase = Phase.CHOOSING;
    this.vrfMs = VRF_MS;
  }

  async commit(die) {
    await this.set(Phase.RESOLVING);
    if (die !== KEEP) this.state.rolled[die] = random(6);
    this.resolve();
    this.changed = Date.now();
  }

  apply(face, amount) {
    const actor = this.state.players[this.state.turn];
    const target = this.state.players[1 - this.state.turn];
    if (this.state.players.some((player) => player.hp === 0)) return;

    if (face === Face.SWORD) {
      const blocked = Math.min(amount, target.shield);
      target.shield -= blocked;
      target.hp = Math.max(0, target.hp - amount + blocked);
    }
    if (face === Face.MAGIC) target.hp = Math.max(0, target.hp - amount);
    if (face === Face.SHIELD) actor.shield = Math.min(60, actor.shield + amount);
    if (face === Face.HEAL) actor.hp = Math.min(this.maxHp, actor.hp + amount);
    if (face === Face.POISON) {
      target.poison = Math.min(12, target.poison + amount);
      target.poisonTurns = 4;
    }
  }

  resolve() {
    const state = this.state;
    const actor = state.players[state.turn];
    const faceOf = (die) => actor.faces[die][state.rolled[die]];
    const record = (die) => state.steps.push([die, state.rolled[die]]);
    const first = faceOf(0);
    state.steps = [];

    if (POWER[first] > 0 && faceOf(1) === first && faceOf(2) === first) {
      [0, 1, 2].forEach(record);
      this.apply(first, Math.floor((POWER[first] * 3 * 5) / 2));
    } else {
      const flipped = [false, false, false];
      for (let die = 0; die < 3; die++) {
        const face = faceOf(die);
        record(die);
        if (face !== Face.BOMB) {
          this.apply(face, POWER[face]);
          continue;
        }
        if (flipped[die]) continue;
        for (const other of [die - 1, die + 1].filter((next) => next >= 0 && next < 3)) {
          state.rolled[other] = random(6);
          flipped[other] = true;
          if (other < die) {
            record(other);
            this.apply(faceOf(other), POWER[faceOf(other)]);
          }
        }
      }
    }
    this.endTurn();
  }

  endTurn() {
    const state = this.state;
    const finish = (outcome) => Object.assign(state, { phase: Phase.FINISHED, outcome });
    if (state.players[1 - state.turn].hp === 0) return finish(state.turn + 1);

    if (state.turnCount >= MAX_TURNS) {
      const [a, b] = state.players.map((player) => player.hp);
      return finish(a > b ? 1 : a < b ? 2 : 3);
    }
    state.turn = 1 - state.turn;
    state.turnCount += 1;
    const next = state.players[state.turn];
    if (next.poisonTurns > 0) {
      next.hp = Math.max(0, next.hp - next.poison);
      next.poisonTurns -= 1;
      if (next.poisonTurns === 0) next.poison = 0;
    }
    if (next.hp === 0) return finish(2 - state.turn);
    state.phase = Phase.TURN_START;
  }

  async retry() {}

  async closeMatch() {}

  async claim() {
    Object.assign(this.state, { phase: Phase.FINISHED, outcome: this.seat + 1 });
  }

  async nudge() {}

  async findPayout() {}

  async collect() {
    await pause(TX_MS);
    if (!this.state.settled) this.payOut();
  }

  payOut() {
    const state = this.state;
    if (state.outcome === this.seat + 1) this.lamports += state.stake * 2;
    if (state.outcome === 3) this.lamports += state.stake;
    state.settled = true;
    this.payout = "fake";
  }
}
