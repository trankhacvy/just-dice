// Cầu nối giữa Godot và chain. Godot đọc window.duel.snapshot() và gọi window.duel.run().
import "./engine.js";
import "./steady-fetch.js";
import { Keypair, LAMPORTS_PER_SOL, PublicKey } from "@solana/web3.js";
import { Buffer } from "buffer";
import {
  Client, DISPLACED, EXPIRE, LANDING_MS, MEET, REMATCH_SECONDS, SESSION_BUDGET, SESSION_SECONDS,
} from "./client.js";
import { explain } from "./errors.js";
import { FakeClient } from "./fake.js";
import {
  FEE_SHARE, INVITED_START_SECONDS, MATCH_COST, Phase, QUEUED_START_SECONDS, STALL_SECONDS, WAITING,
  matchAddress,
} from "./protocol.js";
import { connectWallet, listWallets, waitForWallet } from "./wallets.js";

const BALANCE_MS = 4000;
const DAY_SECONDS = 24 * 60 * 60;
/** A creator who waited longer than this starts by hand. */
const ASK_START_SECONDS = 60;
/** Offer to collect by hand once the crank is this late. */
const PAYOUT_LATE_MS = 8000;
/** How long a reload waits for the remembered extension to register. */
const WALLET_WAIT_MS = 1500;
/** Where an invite opens. The Android app is no web page, so it names the site. */
const SHARE_PAGE = window.DUEL_SITE ?? `${location.origin}${location.pathname}`;

// ?player=2 tách khoá, để thử hai người chơi trên cùng một trình duyệt.
const params = new URLSearchParams(location.search);
// Chain thật đẩy thay đổi qua WebSocket, đọc định kỳ chỉ để dự phòng.
// Chain giả cần gọi đều vì đối thủ giả đi lượt trong refresh().
const REFRESH_MS = params.has("fake") ? 350 : 3000;
const fake = params.has("fake");
const slot = (fake ? "fake-" : "") + (params.get("player") ?? "1");
const storageKey = (name) => `dice-duel-${name}-${slot}`;

/** A key as text for a link, and back. A damaged one is no key at all. */
const writeKey = (keypair) => Buffer.from(keypair.secretKey.subarray(0, 32)).toString("hex");
function readKey(text) {
  return /^[0-9a-f]{64}$/.test(text) ? Keypair.fromSeed(Uint8Array.from(Buffer.from(text, "hex"))) : null;
}

function savedKeypair(name) {
  const saved = localStorage.getItem(storageKey(name));
  if (saved) return Keypair.fromSecretKey(Uint8Array.from(JSON.parse(saved)));

  const keypair = Keypair.generate();
  localStorage.setItem(storageKey(name), JSON.stringify([...keypair.secretKey]));
  return keypair;
}

const burnerKey = savedKeypair("burner");
const burner = {
  publicKey: burnerKey.publicKey,
  sign: async (transaction) => {
    transaction.partialSign(burnerKey);
    return transaction;
  },
};
const chain = fake
  ? new FakeClient(params)
  : new Client({ owner: burner, session: savedKeypair("session") });
// Practice is a match against the bot that never touches a chain, so it needs no wallet and no SOL.
const practice = new FakeClient(params);
/** What the match actions talk to: the chain, or the practice match while one is on. */
let client = chain;

/** "" là chưa đăng nhập, hoặc "wallet". */
let mode = "";
let walletName = "";
let ready = false;
let balance = 0;
let pocket = 0;
let busy = "";
let error = "";
/** The key of an invite link. It follows the #, so it never reaches a server. */
const KEY_TAG = "#k=";
let inviteKey = location.hash.startsWith(KEY_TAG) ? readKey(location.hash.slice(KEY_TAG.length)) : null;
let invite = params.get("match") ?? (params.has("invite") ? "fake" : "");
// Ví extension đang nối.
let link = null;
// Trận đang chờ crank trả thưởng và thời điểm bắt đầu chờ.
let unpaid = { id: "", since: 0 };

async function refreshBalance() {
  if (!mode) return;
  const owner = chain.owner;
  const next = await Promise.all([chain.balance(), chain.pocket(), chain.ready()]);
  // Đổi ví giữa lúc đọc thì bỏ kết quả cũ.
  if (owner === chain.owner) [balance, pocket, ready] = next;
}

/** Each owner has its own purse and stakes, so the open match follows the owner. */
async function useAccount(next, owner) {
  mode = next;
  localStorage.setItem(storageKey("account"), next);
  chain.useOwner(owner);
  chain.forget();
  balance = pocket = 0;
  ready = false;
  await resume();
  await refreshBalance();
}

// Chain giả đóng vai Phantom, không cần cài gì.
const fakeWallet = { publicKey: Keypair.generate().publicKey };
const openWallet = fake
  ? async (name) => ({ signer: { ...fakeWallet, name }, close: async () => {} })
  : connectWallet;

async function signIn(name, options) {
  link = await openWallet(name, { ...options, onChange: switchAccount });
  walletName = name;
  localStorage.setItem(storageKey("wallet"), name);
  await useAccount("wallet", link.signer);
}

async function logOut() {
  localStorage.removeItem(storageKey("account"));
  await link?.close().catch((failure) => console.warn(failure));
  link = null;
  mode = "";
  chain.forget();
  balance = pocket = 0;
  ready = false;
}

// Đổi giữa lúc đang gửi lệnh sẽ làm lệnh đó ký nhầm ví, nên đợi xong.
function switchAccount(owner) {
  if (busy) return setTimeout(switchAccount, REFRESH_MS, owner);
  run(owner ? "account" : "logout", owner);
}

const matchKey = () => storageKey(`match-${chain.purse.toBase58()}`);

function remember() {
  if (chain.match) localStorage.setItem(matchKey(), chain.match.toBase58());
}

// Saved before the stake leaves, so that a reload in between does not lose the match.
chain.onPlaced = (match) => {
  if (!match) return localStorage.removeItem(matchKey());

  remember();
  localStorage.setItem(storageKey("placed"), String(Date.now()));
  rememberRematch();
  rememberKey();
};

const inviteKeyName = () => storageKey(`invite-key-${chain.purse.toBase58()}`);

/** Our own invite keeps its key, so that the link still works after a reload. */
function rememberKey() {
  const key = chain.guestKey;
  if (key) localStorage.setItem(inviteKeyName(), JSON.stringify({ match: chain.match.toBase58(), key: writeKey(key) }));
}

function savedKey(match) {
  const saved = JSON.parse(localStorage.getItem(inviteKeyName()) ?? "null");
  return saved?.match === match ? readKey(saved.key) : null;
}

const rematchKey = () => storageKey("rematch");

/** An offer of a rematch is saved, so that a reload still takes it back in time. */
function rememberRematch() {
  const next = chain.rematching;
  if (next) localStorage.setItem(rematchKey(), JSON.stringify({ ...next, rival: next.rival.toBase58() }));
}

async function rematch() {
  await client.rematch().finally(remember);
  dropInvite();
}

/** After a reload: whether the match we opened is an offer we made. */
function restoreRematch() {
  const saved = JSON.parse(localStorage.getItem(rematchKey()) ?? "null");
  if (saved && matchAddress(chain.purse, saved.id).equals(chain.match)) {
    chain.rematching = { ...saved, rival: new PublicKey(saved.rival) };
  }
}

/** The invite is used up. Left in the address, a reload would open it again. */
function dropInvite() {
  invite = "";
  inviteKey = null;
  const url = new URL(location.href);
  url.searchParams.delete("match");
  url.hash = "";
  history.replaceState(null, "", url);
}

/** Opens an invite link while the app runs. A page that loads with one takes it from its address. */
async function visit(match, key) {
  const same = chain.match?.toBase58() === match && client === chain;
  const held = chain.guestKey ? writeKey(chain.guestKey) : "";
  // A link without its key may come first, and the full one after it.
  if (same && (chain.seat >= 0 || held === key)) return;

  const placed = chain.match && (chain.seat >= 0 || chain.placedAt);
  if (placed && !chain.state?.settled) throw new Error("Finish your match first, then open the link again");

  if (client === practice) await leave();
  if (chain.match) await leave();

  invite = match;
  inviteKey = readKey(key);
  await reopen(match);
  checkInvite();
}

/** Says so when an invite leads nowhere. */
function checkInvite() {
  if (!invite || chain.match) return;

  dropInvite();
  throw new Error("This invite is no longer open");
}

/** Opens a match again if it is still ours to play, or ours to join. */
async function reopen(address) {
  await chain.open(address, inviteKey);
  // Trận đã trả thưởng, hoặc của người khác và hết chỗ, thì không mở lại.
  const full = chain.state && !chain.state.players[1].wallet.equals(PublicKey.default);
  if (!chain.state || chain.state.settled || (chain.seat < 0 && full)) chain.forget();
}

async function resume() {
  // Our own match comes before an invite: money is on it.
  const saved = mode && !fake ? localStorage.getItem(matchKey()) : null;
  if (saved) {
    await chain.open(saved, savedKey(saved)).catch((failure) => {
      // The rollup did not answer. A match of ours stays open and is read again.
      if (chain.seat < 0) throw failure;
    });
    if (chain.seat >= 0 && !chain.state?.settled) return restoreRematch();

    // The stake of a reload just now may still land: keep watching for it.
    const placedAt = Number(localStorage.getItem(storageKey("placed")) ?? 0);
    if (chain.seat < 0 && Math.abs(Date.now() - placedAt) < LANDING_MS) {
      chain.placedAt = placedAt;
      return restoreRematch();
    }
    chain.forget();
  }
  if (invite) await reopen(invite);
}

async function leave() {
  if (client === practice) {
    practice.forget();
    client = chain;
    return;
  }
  await chain.settleLast();
  localStorage.removeItem(matchKey());
  dropInvite();
  await chain.closeMatch().catch((failure) => console.warn(failure));
  chain.forget();
}

/** A free match against the bot. Nothing is staked and nothing leaves the browser. */
async function startPractice() {
  await chain.settleLast();
  practice.forget();
  client = practice;
  await practice.create(0, true);
}

/** Money moved, so read it again before the next frame shows. */
const paying = (step) => async (...args) => {
  await step(...args);
  await refreshBalance();
};

const lamports = (sol) => Math.round(sol * LAMPORTS_PER_SOL);

const actions = {
  signin: { label: "Check your wallet", run: (name) => signIn(name) },
  account: { label: "Switching account", run: (owner) => useAccount("wallet", owner) },
  logout: { label: "Logging out", run: logOut },
  add: { label: "Check your wallet", run: paying((sol) => chain.fund(lamports(sol))) },
  cashout: { label: "Check your wallet", run: paying(() => chain.cashOut()) },
  practice: { label: "Starting", run: startPractice },
  find: { label: "Staking", run: paying((sol) => client.find(lamports(sol)).finally(remember)) },
  giveup: { label: "Refunding", run: paying(() => client.giveUp()) },
  challenge: { label: "Staking", run: paying((sol) => client.create(lamports(sol), false).finally(remember)) },
  join: { label: "Joining", run: paying((sol) => client.join(lamports(sol)).then(remember)) },
  cancel: { label: "Refunding", run: paying(() => client.cancel()) },
  rematch: { label: "Staking", run: paying(rematch) },
  meet: { label: "Joining", run: paying(() => client.meetRival().finally(remember)) },
  expire: { label: "Refunding", run: paying(() => client.expireRematch()) },
  start: { label: "Shuffling the draft", run: () => client.start() },
  pick: { label: "Drafting", run: (index, die, face) => client.pick(index, die, face) },
  roll: { label: "Rolling", run: () => client.roll() },
  commit: { label: "Resolving", run: (die) => client.commit(die) },
  retry: { label: "Asking the oracle again", run: () => client.retry() },
  claim: { label: "Claiming timeout", run: () => client.claim() },
  collect: { label: "Paying out", run: paying(() => client.collect()) },
  visit: { label: "Opening the invite", run: visit },
  refresh: { label: "Reloading", run: () => client.refresh() },
  leave: { label: "", run: leave },
};

async function run(name, ...args) {
  if (busy) return;
  const action = actions[name];
  busy = action.label || name;
  error = "";
  try {
    await action.run(...args);
  } catch (failure) {
    console.error(name, failure);
    error = explain(failure);
    await client.refresh().catch(() => {});
  }
  busy = "";
}

function payoutLate(id, state) {
  if (state.phase !== Phase.FINISHED || state.settled) return false;
  if (unpaid.id !== id) unpaid = { id, since: Date.now() };
  return Date.now() - unpaid.since > PAYOUT_LATE_MS;
}

function matchSnapshot() {
  const state = client.state;
  if (!state) return null;

  const seat = client.seat;
  const now = Math.floor(client.now());
  const late = now - state.deadline;
  // Past the end of the whole match anyone may claim, and it is a draw.
  const overTime = state.endsAt > 0 && now > state.endsAt;
  const grace = WAITING.includes(state.phase) ? STALL_SECONDS : 0;
  const joined = state.vsBot || !state.players[1].wallet.equals(PublicKey.default);

  const id = client.match.toBase58();
  // Whoever waited this long may have looked away. Starting without them would cost their stake.
  // A rematch takes its id from the match before it, so there the tap counts.
  const since = client.rematching?.at ?? state.matchId / 1000;
  const waited = state.deadline - (state.queued ? QUEUED_START_SECONDS : INVITED_START_SECONDS) - since;
  const unstarted = joined && client.delegated && state.phase === Phase.LOBBY && !state.vsBot;
  // Lượt của bot không bao giờ hết hạn: không có gì để đòi.
  const botTurn = state.vsBot && state.turn === 1 && !WAITING.includes(state.phase);

  return {
    ...state,
    id,
    seat,
    joined,
    delegated: client.delegated,
    // Delegated once and never played: the match cost went to the rollup.
    unplayed: joined && state.endsAt > 0 && state.turnCount === 0 && state.picksMade === 0,
    costKept: state.endsAt > 0 && !client.takeAt,
    waitsForCreator: unstarted && seat === 1,
    kept: !joined && !!client.kept,
    askStart: unstarted && seat === 0 && waited > ASK_START_SECONDS,
    rematch: {
      can: client.canRematch,
      offered: client.offered,
      waiting: !!client.rematching && !joined && state.phase === Phase.LOBBY,
      secondsLeft: client.rematching ? Math.max(0, Math.ceil(client.rematching.at + REMATCH_SECONDS - client.now())) : 0,
      unanswered: client.unanswered,
    },
    stake: state.stake / LAMPORTS_PER_SOL,
    secondsLeft: Math.max(0, -late),
    // The match id is when the creator began to wait.
    queuedSeconds: state.queued && !joined ? Math.max(0, Math.floor(client.now() - state.matchId / 1000)) : 0,
    canClaim: state.phase !== Phase.FINISHED && (overTime || (!botTurn && late > grace)),
    payoutLate: payoutLate(id, state),
    players: state.players.map((player) => ({ ...player, wallet: player.wallet.toBase58() })),
  };
}

/** The rollup stopped answering: when the player gets the stake back, on their own clock. */
function stalledSnapshot() {
  const stalled = client.stalled;
  if (!stalled) return null;

  const local = Date.now() + (stalled.at - client.now()) * 1000;
  const clock = new Date(local).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
  return { asked: stalled.asked, due: local <= Date.now(), clock, stake: stalled.stake / LAMPORTS_PER_SOL };
}

function snapshot() {
  return JSON.stringify({
    wallet: {
      address: mode ? chain.owner.publicKey.toBase58() : "",
      sol: balance / LAMPORTS_PER_SOL,
    },
    account: { mode, ready, lapse: chain.lapse ?? "", name: walletName, pocket: pocket / LAMPORTS_PER_SOL },
    limits: { sol: SESSION_BUDGET / LAMPORTS_PER_SOL, days: SESSION_SECONDS / DAY_SECONDS },
    stalled: stalledSnapshot(),
    wallets: fake ? ["Phantom"] : listWallets(),
    busy,
    error,
    vrfMs: client.vrfMs,
    matchCost: MATCH_COST / LAMPORTS_PER_SOL,
    feeShare: FEE_SHARE,
    payout: client.payout,
    invite: client.match && !client.state?.vsBot
      ? `${SHARE_PAGE}?match=${client.match.toBase58()}${client.guestKey ? KEY_TAG + writeKey(client.guestKey) : ""}`
      : "",
    match: matchSnapshot(),
  });
}

async function follow() {
  await client.refresh();
  if (!client.state) return;

  await client.nudge();
  await client.findPayout();
  const step = await client.tendRematch();
  if (step === EXPIRE) return run("expire");
  // Nobody looks at a hidden page: it joins no match, and lets its place in the queue go stale.
  if (document.hidden) return;
  if (step === MEET) return run("meet");
  if ((await client.keepWaiting()) === DISPLACED) return run("giveup");
}

async function watch() {
  // Khi đang gửi lệnh thì chính lệnh đó đọc tài khoản.
  if (!busy && client.match) await follow().catch((failure) => console.warn(failure));
  setTimeout(watch, REFRESH_MS);
}

async function watchBalance() {
  await refreshBalance().catch(() => {});
  setTimeout(watchBalance, BALANCE_MS);
}

/** Reopens the remembered account without a popup, then its match. */
async function restore() {
  const saved = localStorage.getItem(storageKey("account"));
  const name = localStorage.getItem(storageKey("wallet"));
  if (saved === "wallet" && name && !fake && (await waitForWallet(name, WALLET_WAIT_MS))) {
    // Ví đã rút quyền thì coi như chưa đăng nhập.
    await signIn(name, { silent: true }).catch((failure) => console.warn(failure));
    if (mode) return;
  }
  await resume();
}

// The full link pasted over one without its key changes only the hash, which loads nothing.
window.addEventListener("hashchange", () => location.hash.startsWith(KEY_TAG) && location.reload());

/** The Android app calls this. A link that comes while a command runs waits for it. */
function visitLater(match, key) {
  if (busy) return setTimeout(visitLater, REFRESH_MS, match, key);
  run("visit", match, key);
}

window.duel = {
  snapshot,
  run,
  visit: visitLater,
  copy: (text) => navigator.clipboard?.writeText(text),
  open: (url) => window.open(url, "_blank"),
};

// Giữ khoá trong lúc khôi phục để không lệnh nào chạy bằng nhầm ví.
busy = "Loading";
restore()
  .then(checkInvite)
  .catch((failure) => (error = explain(failure)))
  .finally(() => (busy = ""));
watch();
watchBalance();
