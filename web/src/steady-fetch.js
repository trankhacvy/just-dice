// Import this before web3.js, which keeps the fetch it finds when it loads.
// Node reuses sockets the RPC has already closed, and Android cuts the network of an app in the
// background. A signed transaction may be sent twice, so any request may.
const RETRIES = 4;
const RETRY_MS = 500;
const plainFetch = globalThis.fetch;

globalThis.fetch = async (...args) => {
  for (let left = RETRIES; ; left--) {
    try {
      return await plainFetch(...args);
    } catch (failure) {
      if (left === 0) throw failure;
      await new Promise((done) => setTimeout(done, RETRY_MS));
    }
  }
};
