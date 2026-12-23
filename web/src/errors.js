/** What went wrong, for the player. Libraries report a declined or lost wallet only by their text. */
const PLAIN = [
  [/found no installed wallet/i, "No wallet app found. Install one and try again"],
  [/reject|declin|denied|not signed|authorization .*failed/i, "You declined in the wallet"],
  [/wallet (websocket|session)/i, "The wallet did not answer. Try again"],
  [/failed to fetch|networkerror|load failed/i, "No connection. Check your internet and try again"],
];

export function explain(failure) {
  const text = failure?.message ?? String(failure);
  return PLAIN.find(([pattern]) => pattern.test(text))?.[1] ?? text;
}
