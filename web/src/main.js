// Cầu nối giữa Godot và chain. Godot đọc window.duel.snapshot() và gọi window.duel.run().
import { Keypair, LAMPORTS_PER_SOL, PublicKey } from "@solana/web3.js";
import { Client } from "./client.js";
import { FakeClient } from "./fake.js";
import { Phase, STALL_SECONDS, WAITING } from "./protocol.js";

const BALANCE_MS = 4000;
/** Offer to collect by hand once the crank is this late. */
const PAYOUT_LATE_MS = 8000;
const AIRDROP_LAMPORTS = 0.5 * LAMPORTS_PER_SOL;
const FAUCET_URL = "https://faucet.solana.com";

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
  kind: "browser",
  publicKey: burnerKey.publicKey,
  sign: async (transaction) => {
    transaction.sign(burnerKey);
    return transaction;
  },
};
const client = fake
  ? new FakeClient(params)
  : new Client({ wallet: burner, session: savedKeypair("session") });

let balance = 0;
let busy = "";
let error = "";
let invite = params.get("match") ?? (params.has("invite") ? "fake" : "");
// Trận đang chờ crank trả thưởng và thời điểm bắt đầu chờ.
let unpaid = { id: "", since: 0 };

async function refreshBalance() {
  balance = await client.balance();
}

async function usePhantom() {
  const phantom = window.phantom?.solana;
  if (!phantom) throw new Error("Phantom is not installed");

  const { publicKey } = await phantom.connect();
  client.wallet = {
    kind: "phantom",
    publicKey: new PublicKey(publicKey.toBytes()),
    sign: (transaction) => phantom.signTransaction(transaction),
  };
  await refreshBalance();
}

async function airdrop() {
  try {
    await client.airdrop(AIRDROP_LAMPORTS);
  } catch {
    await navigator.clipboard?.writeText(client.wallet.publicKey.toBase58()).catch(() => {});
    window.open(FAUCET_URL, "_blank");
    throw new Error("Faucet is busy. Address copied, use faucet.solana.com");
  }
  await refreshBalance();
}

function remember() {
  if (client.match) localStorage.setItem(storageKey("match"), client.match.toBase58());
}

async function resume() {
  const address = fake ? invite : invite || localStorage.getItem(storageKey("match"));
  if (!address) return;

  await client.open(address);
  if (!client.state) return client.forget();

  // Trận đã trả thưởng, hoặc của người khác và hết chỗ, thì không mở lại.
  const full = !client.state.vsBot && !client.state.players[1].wallet.equals(PublicKey.default);
  if (client.state.settled || (client.seat < 0 && full)) client.forget();
}

function leave() {
  localStorage.removeItem(storageKey("match"));
  invite = "";
  client.forget();
}

const actions = {
  airdrop: { label: "Getting test SOL", run: airdrop },
  phantom: { label: "Connecting Phantom", run: usePhantom },
  bot: { label: "Staking", run: (sol) => client.create(Math.round(sol * LAMPORTS_PER_SOL), true).then(remember) },
  challenge: { label: "Staking", run: (sol) => client.create(Math.round(sol * LAMPORTS_PER_SOL), false).then(remember) },
  join: { label: "Joining", run: () => client.join().then(remember) },
  cancel: { label: "Refunding", run: () => client.cancel() },
  start: { label: "Shuffling the draft", run: () => client.start() },
  pick: { label: "Drafting", run: (index, die, face) => client.pick(index, die, face) },
  roll: { label: "Rolling", run: () => client.roll() },
  commit: { label: "Resolving", run: (die) => client.commit(die) },
  retry: { label: "Asking the oracle again", run: () => client.retry() },
  claim: { label: "Claiming timeout", run: () => client.claim() },
  collect: { label: "Paying out", run: () => client.collect().then(refreshBalance) },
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
  const late = Math.floor(Date.now() / 1000) - state.deadline;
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
    canClaim: state.phase !== Phase.FINISHED && !botTurn && late > grace,
    payoutLate: payoutLate(id, state),
    players: state.players.map((player) => ({ ...player, wallet: player.wallet.toBase58() })),
  };
}

function snapshot() {
  return JSON.stringify({
    wallet: {
      kind: client.wallet.kind,
      address: client.wallet.publicKey.toBase58(),
      sol: balance / LAMPORTS_PER_SOL,
    },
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

window.duel = {
  snapshot,
  run,
  copy: (text) => navigator.clipboard?.writeText(text),
  open: (url) => window.open(url, "_blank"),
};

resume().catch((failure) => (error = failure.message));
watch();
watchBalance();
