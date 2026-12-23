// A player goes to a wallet app and back. No phone needed.
import assert from "node:assert/strict";

const page = new EventTarget();
page.hidden = false;
globalThis.document = page;

const { askWalletApp } = await import("../src/wallet-app.js");
const { explain } = await import("../src/errors.js");

const pause = (ms) => new Promise((done) => setTimeout(done, ms));
const show = (hidden) => {
  page.hidden = hidden;
  page.dispatchEvent(new Event("visibilitychange"));
};
const never = () => new Promise(() => {});

// An answer that comes while the wallet still covers the game waits for the game.
{
  let answer;
  show(true);
  askWalletApp(async () => "signed").then((got) => (answer = got));
  await pause(20);
  assert.equal(answer, undefined);
  show(false);
  await pause(20);
  assert.equal(answer, "signed");
}

// Back with no answer: the game stops waiting.
{
  const asked = askWalletApp(never);
  show(true);
  show(false);
  await assert.rejects(asked, /did not answer/);
}

// The wallet's own failure passes through, and reads as plain words.
await assert.rejects(askWalletApp(async () => { throw new Error("no"); }), /^Error: no$/);

const cases = {
  "User rejected the request.": "You declined in the wallet",
  "Failed to connect to the wallet websocket at ws://localhost:62539/solana-wallet.": "The wallet did not answer. Try again",
  "failed to get balance of account 81nM: TypeError: Failed to fetch": "No connection. Check your internet and try again",
  "Found no installed wallet that supports the mobile wallet protocol.": "No wallet app found. Install one and try again",
  "The stake changed. Look again": "The stake changed. Look again",
};
for (const [raw, plain] of Object.entries(cases)) assert.equal(explain(new Error(raw)), plain);

console.log("wallet app: all cases pass");
