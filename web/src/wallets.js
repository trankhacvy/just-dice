// Ví extension theo Wallet Standard: Phantom, Solflare, Backpack đều tự đăng ký, không cần code riêng.
import { getWallets } from "@wallet-standard/app";
import { PublicKey, Transaction } from "@solana/web3.js";
import { WALLET_APP, askWalletApp } from "./wallet-app.js";

const CHAIN = "solana:devnet";
const CONNECT = "standard:connect";
const DISCONNECT = "standard:disconnect";
const EVENTS = "standard:events";
const SIGN = "solana:signTransaction";

const registry = getWallets();

const usable = (wallet) =>
  CONNECT in wallet.features &&
  SIGN in wallet.features &&
  wallet.chains.some((chain) => chain.startsWith("solana:"));

const find = (name) => registry.get().find((wallet) => wallet.name === name && usable(wallet));

export const listWallets = () => [...new Set(registry.get().filter(usable).map((wallet) => wallet.name))];

const ask = (wallet, request) => (wallet.name === WALLET_APP ? askWalletApp(request) : request());

/** An extension may register after the page script runs. */
export function waitForWallet(name, ms) {
  if (find(name)) return Promise.resolve(true);

  return new Promise((done) => {
    const finish = (found) => {
      off();
      clearTimeout(timer);
      done(found);
    };
    const off = registry.on("register", () => find(name) && finish(true));
    const timer = setTimeout(() => finish(false), ms);
  });
}

function signer(wallet, account) {
  return {
    kind: "extension",
    name: wallet.name,
    publicKey: new PublicKey(account.address),
    sign: async (transaction) => {
      const unsigned = transaction.serialize({ requireAllSignatures: false, verifySignatures: false });
      const [{ signedTransaction }] = await ask(wallet, () => wallet.features[SIGN].signTransaction({
        account,
        chain: CHAIN,
        transaction: new Uint8Array(unsigned),
      }));
      return Transaction.from(signedTransaction);
    },
  };
}

/**
 * Silent only reconnects a wallet that already trusts this site.
 * onChange gets the new signer when the account changes, or null when access is gone.
 */
export async function connectWallet(name, { silent = false, onChange }) {
  const wallet = find(name);
  if (!wallet) throw new Error(`${name} is not installed`);

  const { accounts } = await ask(wallet, () => wallet.features[CONNECT].connect({ silent })).catch(async (failure) => {
    // Drops a request the player walked away from, or the next one would wait for it.
    await wallet.features[DISCONNECT]?.disconnect();
    throw failure;
  });
  const account = accounts[0];
  if (!account) throw new Error(`${name} did not share an account`);

  let address = account.address;
  const off = wallet.features[EVENTS]?.on("change", ({ accounts: next }) => {
    if (!next || next[0]?.address === address) return;
    address = next[0]?.address;
    onChange(next[0] ? signer(wallet, next[0]) : null);
  });

  return {
    signer: signer(wallet, account),
    close: async () => {
      off?.();
      await wallet.features[DISCONNECT]?.disconnect();
    },
  };
}
