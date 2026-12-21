// Cầu nối giữa Godot và chain. Godot đọc window.duel.snapshot() và gọi window.duel.run().
import { Keypair, LAMPORTS_PER_SOL, PublicKey } from "@solana/web3.js";
import { Client } from "./client.js";
import { FakeClient } from "./fake.js";
import { Phase, STALL_SECONDS, WAITING } from "./protocol.js";
import { connectWallet, listWallets, waitForWallet } from "./wallets.js";

const BALANCE_MS = 4000;
/** Offer to collect by hand once the crank is this late. */
const PAYOUT_LATE_MS = 8000;
/** What a demo player gets each time. */
const DEMO_LAMPORTS = 0.2 * LAMPORTS_PER_SOL;
/** A demo purse this full gets no more. */
const DEMO_ENOUGH = 0.4 * LAMPORTS_PER_SOL;
const FAUCET_URL = "https://faucet.solana.com";
/** How long a reload waits for the remembered extension to register. */
const WALLET_WAIT_MS = 1500;

// ?player=2 tách khoá, để thử hai người chơi trên cùng một trình duyệt.
const params = new URLSearchParams(location.search);
// Chain thật đẩy thay đổi qua WebSocket, đọc định kỳ chỉ để dự phòng.
// Chain giả cần gọi đều vì đối thủ giả đi lượt trong refresh().
const REFRESH_MS = params.has("fake") ? 350 : 3000;
const fake = params.has("fake");
const slot = (fake ? "fake-" : "") + (params.get("player") ?? "1");
const storageKey = (name) => `dice-duel-${name}-${slot}`;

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

// Ví tiền cho người chơi thử. Build nhúng khoá này; thiếu thì xin faucet devnet.
const bank =
  typeof DEMO_BANK_KEY !== "undefined" && DEMO_BANK_KEY
    ? Keypair.fromSecretKey(Uint8Array.from(DEMO_BANK_KEY))
    : null;

/** "" là chưa đăng nhập, "demo" hoặc "wallet". */
let mode = "";
let walletName = "";
let ready = false;
let balance = 0;
let pocket = 0;
let busy = "";
let error = "";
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

async function grant() {
  const full = balance >= DEMO_ENOUGH;
  if (full && ready) throw new Error("You have plenty for now");

  // Đủ xu mà hết phí mạng thì chỉ nạp phí.
  if (bank || fake) await chain.fund(full ? 0 : DEMO_LAMPORTS, bank ?? true);
  else {
    await chain.airdrop(DEMO_LAMPORTS * 2).catch(() => {
      throw new Error("The demo is out of coins. Try again later");
    });
    await chain.fund(DEMO_LAMPORTS);
  }
  await refreshBalance();
}

async function playDemo() {
  const owner = fake ? { publicKey: Keypair.generate().publicKey } : burner;
  await useAccount("demo", owner);
  if (!ready || balance === 0) await grant();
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

async function resume() {
  const saved = mode && !fake ? localStorage.getItem(matchKey()) : null;
  const address = invite || saved;
  if (!address) return;

  await chain.open(address);
  if (!chain.state) return chain.forget();

  // Trận đã trả thưởng, hoặc của người khác và hết chỗ, thì không mở lại.
  const full = !chain.state.players[1].wallet.equals(PublicKey.default);
  if (chain.state.settled || (chain.seat < 0 && full)) chain.forget();
}

function leave() {
  practice.forget();
  client = chain;
  localStorage.removeItem(matchKey());
  invite = "";
  chain.forget();
}

/** A free match against the bot. Nothing is staked and nothing leaves the browser. */
async function startPractice() {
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
  demo: { label: "Setting up", run: playDemo },
  more: { label: "Setting up", run: grant },
  signin: { label: "Check Phantom", run: (name) => signIn(name) },
  account: { label: "Switching account", run: (owner) => useAccount("wallet", owner) },
  logout: { label: "Logging out", run: logOut },
  add: { label: "Check Phantom", run: paying((sol) => chain.fund(lamports(sol))) },
  cashout: { label: "Check Phantom", run: paying(() => chain.cashOut()) },
  practice: { label: "Starting", run: startPractice },
  challenge: { label: "Staking", run: paying((sol) => client.create(lamports(sol), false).then(remember)) },
  join: { label: "Joining", run: paying(() => client.join().then(remember)) },
  cancel: { label: "Refunding", run: paying(() => client.cancel()) },
  start: { label: "Shuffling the draft", run: () => client.start() },
  pick: { label: "Drafting", run: (index, die, face) => client.pick(index, die, face) },
  roll: { label: "Rolling", run: () => client.roll() },
  commit: { label: "Resolving", run: (die) => client.commit(die) },
  retry: { label: "Asking the oracle again", run: () => client.retry() },
  claim: { label: "Claiming timeout", run: () => client.claim() },
  collect: { label: "Paying out", run: paying(() => client.collect()) },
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
    error = failure.message ?? String(failure);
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
  const now = Math.floor(Date.now() / 1000);
  const late = now - state.deadline;
  // Past the end of the whole match anyone may claim, and it is a draw.
  const overTime = state.endsAt > 0 && now > state.endsAt;
  const grace = WAITING.includes(state.phase) ? STALL_SECONDS : 0;
  const joined = state.vsBot || !state.players[1].wallet.equals(PublicKey.default);

  const id = client.match.toBase58();
  // Lượt của bot không bao giờ hết hạn: không có gì để đòi.
  const botTurn = state.vsBot && state.turn === 1 && !WAITING.includes(state.phase);

  return {
    ...state,
    id,
    seat,
    joined,
    delegated: client.delegated,
    stake: state.stake / LAMPORTS_PER_SOL,
    secondsLeft: Math.max(0, -late),
    canClaim: state.phase !== Phase.FINISHED && (overTime || (!botTurn && late > grace)),
    payoutLate: payoutLate(id, state),
    players: state.players.map((player) => ({ ...player, wallet: player.wallet.toBase58() })),
  };
}

function snapshot() {
  return JSON.stringify({
    wallet: {
      address: mode ? chain.owner.publicKey.toBase58() : "",
      sol: balance / LAMPORTS_PER_SOL,
    },
    account: { mode, ready, name: walletName, pocket: pocket / LAMPORTS_PER_SOL },
    wallets: fake ? ["Phantom"] : listWallets(),
    busy,
    error,
    vrfMs: client.vrfMs,
    payout: client.payout,
    invite: client.match && !client.state?.vsBot
      ? `${location.origin}${location.pathname}?match=${client.match.toBase58()}`
      : "",
    match: matchSnapshot(),
  });
}

async function follow() {
  await client.refresh();
  if (!client.state) return;

  await client.nudge();
  await client.findPayout();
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
  if (saved === "demo" && !fake) return useAccount("demo", burner);

  if (saved === "wallet" && name && !fake && (await waitForWallet(name, WALLET_WAIT_MS))) {
    // Ví đã rút quyền thì coi như chưa đăng nhập.
    await signIn(name, { silent: true }).catch((failure) => console.warn(failure));
    if (mode) return;
  }
  await resume();
}

window.duel = {
  snapshot,
  run,
  copy: (text) => navigator.clipboard?.writeText(text),
  open: (url) => window.open(url, "_blank"),
};

// Giữ khoá trong lúc khôi phục để không lệnh nào chạy bằng nhầm ví.
busy = "Loading";
restore()
  .catch((failure) => (error = failure.message))
  .finally(() => (busy = ""));
watch();
watchBalance();
