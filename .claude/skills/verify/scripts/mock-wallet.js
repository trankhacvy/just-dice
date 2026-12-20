// A Wallet Standard wallet for tests: it signs with real Ed25519 keys kept in localStorage.
// Load it with: agent-browser --init-script .claude/skills/verify/scripts/mock-wallet.js open <url>
// window.__mock counts popups and signatures, and drives account switching and revoking.
(() => {
  const NAME = "Mock Wallet";
  const SIGN = "solana:signTransaction";
  const B58 = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";
  const ALGORITHM = "Ed25519";
  const SIGNATURE = 64;
  const PUBKEY = 32;
  const HEADER = 3;

  const base58 = (bytes) => {
    let n = 0n;
    for (const byte of bytes) n = n * 256n + BigInt(byte);
    let text = "";
    while (n) {
      text = B58[Number(n % 58n)] + text;
      n /= 58n;
    }
    return text;
  };

  async function load(index) {
    const slot = "mock-key-" + index;
    let jwk = JSON.parse(localStorage.getItem(slot));
    if (!jwk) {
      const pair = await crypto.subtle.generateKey(ALGORITHM, true, ["sign", "verify"]);
      jwk = await crypto.subtle.exportKey("jwk", pair.privateKey);
      localStorage.setItem(slot, JSON.stringify(jwk));
    }
    const key = await crypto.subtle.importKey("jwk", jwk, ALGORITHM, false, ["sign"]);
    const publicKey = Uint8Array.from(atob(jwk.x.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
    return { key, publicKey, address: base58(publicKey), chains: ["solana:devnet"], features: [SIGN] };
  }

  const compact = (bytes, at) => {
    let value = 0;
    let shift = 0;
    let byte;
    do {
      byte = bytes[at++];
      value |= (byte & 127) << shift;
      shift += 7;
    } while (byte & 128);
    return [value, at];
  };

  async function sign(account, transaction) {
    const tx = new Uint8Array(transaction);
    const [count, start] = compact(tx, 0);
    const message = tx.slice(start + SIGNATURE * count);
    const [keys, at] = compact(message, HEADER);
    const slot = [...Array(keys).keys()].find((k) =>
      account.publicKey.every((b, i) => b === message[at + PUBKEY * k + i]));
    const signature = await crypto.subtle.sign(ALGORITHM, account.key, message);
    tx.set(new Uint8Array(signature), start + SIGNATURE * slot);
    return tx;
  }

  const listeners = [];
  const emit = (accounts) => listeners.forEach((listener) => listener({ accounts }));
  let current = Number(localStorage.getItem("mock-account") || 0);
  let account;

  window.__mock = {
    popups: 0,
    signed: 0,
    address: () => account?.address,
    async switch(index) {
      current = index;
      localStorage.setItem("mock-account", index);
      account = await load(index);
      emit([account]);
    },
    revoke() {
      localStorage.removeItem("mock-trusted");
      emit([]);
    },
  };

  const wallet = {
    version: "1.0.0",
    name: NAME,
    icon: "data:image/png;base64,",
    chains: ["solana:devnet"],
    accounts: [],
    features: {
      "standard:connect": {
        version: "1.0.0",
        connect: async ({ silent } = {}) => {
          if (silent && !localStorage.getItem("mock-trusted")) return { accounts: [] };
          if (!silent) window.__mock.popups++;
          localStorage.setItem("mock-trusted", "1");
          account = await load(current);
          return { accounts: [account] };
        },
      },
      "standard:disconnect": { version: "1.0.0", disconnect: async () => localStorage.removeItem("mock-trusted") },
      "standard:events": {
        version: "1.0.0",
        on: (_, listener) => {
          listeners.push(listener);
          return () => listeners.splice(listeners.indexOf(listener), 1);
        },
      },
      [SIGN]: {
        version: "1.0.0",
        supportedTransactionVersions: ["legacy"],
        signTransaction: async (input) => {
          window.__mock.signed++;
          return [{ signedTransaction: await sign(input.account, input.transaction) }];
        },
      },
    },
  };

  const register = (api) => api.register(wallet);
  window.dispatchEvent(new CustomEvent("wallet-standard:register-wallet", { detail: register }));
  window.addEventListener("wallet-standard:app-ready", (event) => register(event.detail));
})();
