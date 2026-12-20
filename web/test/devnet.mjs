// A full staked match against the bot on devnet, through the same client the web build uses.
// Usage: node test/devnet.mjs [stake in SOL]
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { Keypair, LAMPORTS_PER_SOL, SystemProgram } from "@solana/web3.js";
import { Client } from "../src/client.js";
import { HOUSE, KEEP, Phase, vaultAddress } from "../src/protocol.js";

/** The house keeps at least this much so it can match the next stake. */
const HOUSE_FLOOR = 0.2 * LAMPORTS_PER_SOL;

const secret = JSON.parse(readFileSync(`${homedir()}/.config/solana/id.json`));
const keypair = Keypair.fromSecretKey(Uint8Array.from(secret));
const wallet = {
  publicKey: keypair.publicKey,
  sign: async (transaction) => {
    transaction.sign(keypair);
    return transaction;
  },
};
const client = new Client({ wallet, session: Keypair.generate() });
const stake = Math.round(Number(process.argv[2] ?? 0.05) * LAMPORTS_PER_SOL);
const sol = (lamports) => (lamports / LAMPORTS_PER_SOL).toFixed(4);
const hp = (state) => `you ${state.players[0].hp} hp, bot ${state.players[1].hp} hp`;

if ((await client.base.getBalance(HOUSE)) < HOUSE_FLOOR) {
  const top = SystemProgram.transfer({
    fromPubkey: wallet.publicKey, toPubkey: HOUSE, lamports: HOUSE_FLOOR,
  });
  await client.onBase(top);
  console.log("funded the house");
}

const startBalance = await client.base.getBalance(wallet.publicKey);
await client.create(stake, true);
console.log("match", client.match.toBase58(), "pot", sol(await client.base.getBalance(vaultAddress(client.match))), "SOL");

// A second client only listens: how late does the other player see a move?
const rival = new Client({ wallet, session: Keypair.generate() });
await rival.open(client.match.toBase58());
const delays = [];
const seen = async () => {
  const start = performance.now();
  while (!rival.raw?.equals(client.raw)) {
    if (!(await rival.nextUpdate(3000))) throw new Error("no push from the rollup");
  }
  delays.push(Math.round(performance.now() - start));
};

let state = await client.start();
while (state.phase === Phase.DRAFT) {
  // Slots 4 and 5 are blank on a new die; on the bot's turn the program chooses.
  state = await client.pick(state.pool.findIndex((face) => face !== 0), state.picksMade % 3, 4);
}
console.log("draft done");

const latencies = [];
while (state.phase === Phase.TURN_START) {
  const who = state.turn === 0 ? "you" : "bot";
  await client.roll();
  latencies.push(client.vrfMs);
  state = await client.commit(KEEP);
  await seen();
  latencies.push(client.vrfMs);
  console.log(`turn ${latencies.length / 2} (${who}): ${hp(state)}`);
}

state = await client.collect();
const result = [null, "you win", "bot wins", "draw"][state.outcome];
latencies.sort((a, b) => a - b);
console.log(`${result}. wallet change ${sol((await client.base.getBalance(wallet.publicKey)) - startBalance)} SOL (fees and match rent included)`);
console.log(`payout https://explorer.solana.com/tx/${client.payout}?cluster=devnet`);
delays.sort((a, b) => a - b);
console.log(`rival sees a turn after the mover: median ${delays[delays.length >> 1]} ms, max ${delays.at(-1)} ms`);
// Open sockets would keep Node running.
rival.forget();
client.forget();
console.log(`VRF moves: median ${latencies[latencies.length >> 1]} ms, max ${latencies.at(-1)} ms`);
