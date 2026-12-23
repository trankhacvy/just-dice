// Asking a wallet app on the phone. The game goes to the background while the wallet shows.

/** All wallet apps share this name: Mobile Wallet Adapter does not say which one answered. */
export const WALLET_APP = "Mobile Wallet Adapter";
/** How long after the player is back an answer may still come. */
const ANSWER_MS = 4000;

let line = null;

/** Remembers the socket to the wallet app: the library gives no way to end a request it still waits on. */
export function watchWalletSocket() {
  const Plain = window.WebSocket;
  window.WebSocket = class extends Plain {
    constructor(url, protocols) {
      super(url, protocols);
      if (new URL(url).hostname === "localhost") line = this;
    }
  };
}

/** Android cuts the network of an app in the background, so go on only when the game shows again. */
function inView() {
  if (!document.hidden) return Promise.resolve();

  return new Promise((done) => document.addEventListener("visibilitychange", done, { once: true }));
}

/** Fails when the player comes back without an answer, so that the game does not wait forever. */
export async function askWalletApp(request) {
  let timer;
  let left = false;
  let giveUp;
  const silence = new Promise((_, reject) => (giveUp = reject));
  // An open request would keep the wallet busy, and the next one would fail.
  const hangUp = () => {
    line?.close();
    giveUp(new Error("The wallet did not answer. Try again"));
  };
  const watch = () => {
    clearTimeout(timer);
    if (document.hidden) left = true;
    else if (left) timer = setTimeout(hangUp, ANSWER_MS);
  };
  document.addEventListener("visibilitychange", watch);

  try {
    const answer = await Promise.race([request(), silence]);
    await inView();
    return answer;
  } finally {
    clearTimeout(timer);
    document.removeEventListener("visibilitychange", watch);
  }
}
