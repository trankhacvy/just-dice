import { Keypair, PublicKey } from "@solana/web3.js";
import assert from "node:assert";
const { Client, MEET, EXPIRE } = await import("../src/client.js");
const p = await import("../src/protocol.js");
// Rematches and invites between two real clients, on a chain made of one Map. No network.
// A tiny chain: address -> match state, shared by both clients
const world = new Map();
let clock = 1000;
const refuse = (code) => Object.assign(new Error("refused " + code), { refused: true, code });
const none = PublicKey.default;
let stakes = new Map();
/** The bytes of a match, as far as the client reads them here. */
const encode = (s) => {
  const data = Buffer.alloc(p.MATCH_LEN);
  data[0] = s.phase;
  data[28] = s.settled ? 1 : 0;
  data.writeBigUInt64LE(BigInt(s.matchId ?? 0), 30);
  data.writeBigUInt64LE(BigInt(s.stake ?? 0), 38);
  data.writeBigUInt64LE(BigInt(s.deadline ?? 0), 46);
  s.players[0].wallet.toBuffer().copy(data, 58);
  s.players[1].wallet.toBuffer().copy(data, 144);
  s.guest?.toBuffer().copy(data, 176);
  return data;
};
/** Who a `create` keeps the second seat for. */
const guestIn = (data) => {
  const guest = new PublicKey(data.subarray(24, 56));
  return guest.equals(none) ? null : guest;
};
/** A second tab: the same purse and result, another page. */
const tabOf = (c) => {
  const tab = Object.assign(mk(), {
    purse: c.purse,
    owner: c.owner,
    match: c.match,
    state: { ...c.state },
    cleared: 0,
  });
  tab.onPlaced = (match) => {
    if (!match) tab.cleared++;
  };
  return tab;
};
const staked = (...cs) => cs.reduce((sum, c) => sum + (stakes.get(c) ?? 0), 0);
const mk = () => {
  const k = Keypair.generate();
  const c = new Client({ owner: { publicKey: k.publicKey }, session: Keypair.generate() });
  c.skew = 0;
  c.now = () => clock;
  c.unsubscribe = () => {};
  c.follow = function (m) {
    this.match = m;
  };
  c.refresh = async function () {
    const s = this.match && world.get(this.match.toBase58());
    if (s) {
      this.state = { ...s, players: s.players.map((x) => ({ ...x })) };
      this.delegated = s.joined;
    } else this.closed();
    return this.state;
  };
  c.waiting = async (a) => {
    const s = world.get(a.toBase58());
    return s && s.phase === 0 && !s.settled && !s.joined ? s : null;
  };
  c.base = {
    getAccountInfo: async (a) =>
      world.has(a.toBase58())
        ? {
            owner: world.get(a.toBase58()).joined ? p.DELEGATION : p.PROGRAM,
            data: encode(world.get(a.toBase58())),
          }
        : null,
  };
  c.lose = false;
  const spend = (n) => stakes.set(c, (stakes.get(c) ?? 0) + n);
  c.send = (_, ix) => c.onBase(...ix);
  c.onBase = async (...ix) => {
    for (const i of ix) {
      const op = Number(i.data.readBigUInt64LE(0));
      const at = (n) => i.keys[n].pubkey;
      if (op === 18) {
        const s = world.get(at(0).toBase58());
        if (!s?.settled) throw refuse(0);
        world.delete(at(0).toBase58());
      }
      if (op === 0) {
        const a = at(2).toBase58();
        if (world.has(a)) throw Object.assign(new Error("exists"), { refused: true });
        if (c.landLate) {
          c.landLate();
          throw new Error("did not confirm");
        }
        const id = Number(i.data.readBigUInt64LE(8));
        world.set(a, {
          phase: 0,
          settled: false,
          joined: false,
          deadline: clock + 900,
          stake: Number(i.data.readBigUInt64LE(16)),
          matchId: id,
          turnCount: 0,
          picksMade: 0,
          endsAt: 0,
          guest: guestIn(i.data),
          players: [{ wallet: c.purse }, { wallet: none }],
        });
        spend(1);
      }
      if (op === 1) {
        const s = world.get(at(2).toBase58());
        if (!s || s.joined || s.settled) throw refuse(0);
        if (Number(i.data.readBigUInt64LE(8)) !== s.stake) throw refuse(15);
        const signed = i.keys.slice(4).some((key) => key.isSigner && key.pubkey.equals(s.guest ?? none));
        if (s.guest && !s.guest.equals(c.purse) && !signed) throw refuse(14);
        s.guest = null;
        s.joined = true;
        s.players[1] = { wallet: c.purse };
        spend(1);
      }
      if (op === 2) {
        const s = world.get(at(1).toBase58());
        if (s.joined || s.settled) throw refuse(0);
        s.phase = 7;
        s.settled = true;
        s.outcome = 1;
        spend(-1);
      }
    }
  };
  return c;
};
const game = (stakeA = 5e7) => {
  world.clear();
  stakes = new Map();
  const a = mk(),
    b = mk();
  const m = p.matchAddress(a.purse, 777);
  const s = {
    phase: 7,
    settled: true,
    joined: true,
    outcome: 1,
    stake: stakeA,
    matchId: 777,
    turnCount: 5,
    picksMade: 6,
    endsAt: 1,
    players: [{ wallet: a.purse }, { wallet: b.purse }],
  };
  world.set(m.toBase58(), s);
  for (const c of [a, b]) {
    c.match = m;
    c.state = { ...s };
  }
  return [a, b];
};
const same = (a, b) => a.match.equals(b.match);
// one offers, the other sees it and accepts: one match, one stake each
let [a, b] = game();
await b.rematch();
assert.equal(a.offered, false);
await a.tendRematch();
assert.equal(a.offered, true);
await a.rematch();
assert.ok(same(a, b));
assert.deepEqual([stakes.get(a), stakes.get(b)], [1, 1]);
assert.equal(a.seat, 1);
await b.refresh();
assert.equal(b.seat, 0);
// both offer at once: the one who sat second moves over
[a, b] = game();
await Promise.all([a.rematch(), b.rematch()]);
assert.ok(!same(a, b));
assert.equal(await a.tendRematch(), "");
assert.equal(await b.tendRematch(), MEET);
await b.meetRival();
assert.ok(same(a, b));
assert.deepEqual([stakes.get(a), stakes.get(b)], [1, 1]);
// both offered, but the second one was joined by someone else first: it stays
[a, b] = game();
await Promise.all([a.rematch(), b.rematch()]);
world.get(b.match.toBase58()).joined = true;
world.get(b.match.toBase58()).players[1] = { wallet: Keypair.generate().publicKey };
const kept = b.match;
await b.meetRival();
assert.ok(b.match.equals(kept));
assert.equal(stakes.get(b), 1);
// nobody answers: refund, closed, and offering again works
[a, b] = game();
await a.rematch();
assert.equal(await a.tendRematch(), "");
clock += 61;
assert.equal(await a.tendRematch(), EXPIRE);
await a.expireRematch();
assert.equal(stakes.get(a), 0);
assert.equal(a.unanswered, true);
assert.equal(a.canRematch, false);
await b.rematch();
assert.equal(stakes.get(b), 1);
// an offer taken back but never closed does not block a new one
[a, b] = game();
const mine = p.matchAddress(a.purse, 778).toBase58();
world.set(mine, { phase: 7, settled: true, players: [{ wallet: a.purse }, { wallet: none }] });
await a.rematch();
assert.equal(world.get(mine).settled, false);
// the rival raises the stake: not joined
[a, b] = game();
world.set(p.matchAddress(b.purse, 778).toBase58(), {
  phase: 0,
  settled: false,
  joined: false,
  deadline: clock + 900,
  guest: a.purse,
  stake: 1e8,
  matchId: 778,
  turnCount: 0,
  picksMade: 0,
  players: [{ wallet: b.purse }, { wallet: none }],
});
await a.tendRematch();
assert.equal(a.offered, false);
await a.rematch();
assert.equal(a.state.stake, 5e7);
assert.equal(a.seat, 0);
// the rival leaves between the look and the tap
[a, b] = game();
await b.rematch();
const j = a.onBase;
a.onBase = async (...i) => {
  if (Number(i[0].data.readBigUInt64LE(0)) === 1) await b.cancel();
  return j(...i);
};
await assert.rejects(a.rematch(), /Your rival left/);
assert.equal(stakes.get(a) ?? 0, 0);
assert.equal(a.match, null);
// a lost stake: followed as an offer, and no second stake
[a, b] = game();
a.landLate = () => {};
await assert.rejects(a.rematch(), /did not confirm/);
assert.ok(a.match && a.rematching);
a.landLate = null;
await assert.rejects(a.create(5e7), /Still checking/);
// an offer from a page that closed is not shown and not joined
[a, b] = game();
await b.rematch();
clock += 61;
await a.tendRematch();
assert.equal(a.offered, false);
await a.rematch();
assert.equal(a.seat, 0);
// a second tab of the same player follows the offer of the first and stakes nothing
[a, b] = game();
{
  const tab = mk();
  tab.purse = a.purse;
  tab.owner = a.owner;
  tab.match = a.match;
  tab.state = { ...a.state };
  let cleared = 0;
  tab.onPlaced = (x) => {
    if (!x) cleared++;
  };
  await a.rematch();
  await tab.rematch();
  assert.ok(same(a, tab));
  assert.ok(tab.rematching);
  assert.equal(stakes.get(tab) ?? 0, 0);
  assert.equal(cleared, 0);
}
// two tabs at the same moment: the refused one keeps the saved address
[a, b] = game();
{
  const tab = mk();
  tab.purse = a.purse;
  tab.owner = a.owner;
  tab.match = a.match;
  tab.state = { ...a.state };
  let cleared = 0;
  tab.onPlaced = (x) => {
    if (!x) cleared++;
  };
  await Promise.allSettled([a.rematch(), tab.rematch()]);
  assert.equal((stakes.get(a) ?? 0) + (stakes.get(tab) ?? 0), 1);
  assert.equal(cleared, 0);
}
// both tabs accept at once: one stake, both follow the match, the saved address stays
[a, b] = game();
await b.rematch();
{
  const tab = tabOf(a);
  await Promise.all([a.rematch(), tab.rematch()]);
  assert.equal(staked(a, tab), 1);
  assert.ok(same(a, b) && same(tab, b));
  assert.equal(tab.cleared, 0);
}
// the second tab taps after the first one joined: no second stake
[a, b] = game();
await b.rematch();
{
  const tab = tabOf(a);
  await a.rematch();
  await tab.rematch();
  assert.equal(staked(a, tab), 1);
  assert.ok(same(tab, b));
}
// an offer adopted by a second tab keeps its own minute
[a, b] = game();
{
  const tab = tabOf(a);
  await a.rematch();
  clock += 40;
  await tab.rematch();
  clock += 21;
  assert.equal(await tab.tendRematch(), EXPIRE);
}
// lamports sent ahead to the next address are not an offer
[a, b] = game();
{
  const plain = a.base.getAccountInfo;
  let ahead = true;
  a.base.getAccountInfo = async (x) =>
    ahead ? { owner: PublicKey.default, data: Buffer.alloc(0) } : plain(x);
  await a.rematch();
  ahead = false;
  assert.equal(staked(a), 1);
}
// the offer is known before the stake leaves
[a, b] = game();
{
  let seen = null;
  a.onPlaced = () => {
    seen = a.rematching;
  };
  await a.rematch();
  assert.equal(seen?.id, 778);
}
// the stake changes between the look and the join
[a, b] = game();
await b.rematch();
{
  const o = a.open.bind(a);
  a.open = async (x) => {
    world.get(x.toBase58()).stake = 1e8;
    return o(x);
  };
  await assert.rejects(a.rematch(), /Your rival left/);
  assert.equal(stakes.get(a) ?? 0, 0);
}
// a stranger cannot take the seat of a rematch, and an offer kept for someone else is not ours
[a, b] = game();
await b.rematch();
{
  const stranger = mk();
  await stranger.open(b.match);
  assert.equal(stranger.kept, true);
  await assert.rejects(stranger.join(5e7), /kept for someone else/);
  world.get(b.match.toBase58()).guest = stranger.purse;
  await a.tendRematch();
  assert.equal(a.offered, false);
}
// an invite: the link's key opens the seat, and nothing else does
[a, b] = game();
{
  a.forget();
  await a.create(5e7);
  assert.ok(a.guestKey && !a.kept);
  await b.open(a.match);
  await assert.rejects(b.join(5e7), /kept for someone else/);
  b.guestKey = Keypair.generate();
  await assert.rejects(b.join(5e7), /kept for someone else/);
  b.guestKey = a.guestKey;
  await b.join(5e7);
  assert.ok(world.get(a.match.toBase58()).joined);
}
// the match is swapped for one at a higher stake after the player saw it
[a, b] = game();
{
  a.forget();
  await a.create(5e7);
  await b.open(a.match, a.guestKey);
  world.get(a.match.toBase58()).stake = 1e8;
  await b.refresh();
  await assert.rejects(b.join(5e7), /The stake changed/);
  assert.equal(staked(b), 0);
}
// a swapped entry in the queue is dead: neither joined nor in the way
[a, b] = game();
for (const swap of [{ stake: 1e8 }, { guest: Keypair.generate().publicKey }, { queued: false }]) {
  const entry = Keypair.generate().publicKey;
  const plain = {
    phase: 0,
    settled: false,
    joined: false,
    queued: true,
    stake: 5e7,
    matchId: 1,
    deadline: clock + 900,
  };
  const seats = [{ wallet: b.purse }, { wallet: none }];
  world.set(entry.toBase58(), { ...plain, guest: null, players: seats });
  a.readQueue = async () => ({ match: entry, at: clock });
  assert.ok((await a.queueEntry(5e7)).state);
  world.set(entry.toBase58(), { ...plain, guest: null, players: seats, ...swap });
  assert.equal((await a.queueEntry(5e7)).state, null);
}
// the match in the queue is gone by the time we open it: look again, and wait ourselves
[a, b] = game();
{
  a.forget();
  const gone = Keypair.generate().publicKey;
  const seats = [{ wallet: b.purse }, { wallet: none }];
  let looks = 0;
  a.queueEntry = async () =>
    looks++ ? null : { match: gone, at: clock, age: 1, state: { players: seats, stake: 5e7 } };
  await a.find(5e7);
  assert.equal(a.seat, 0);
  assert.equal(staked(a), 1);
}
// the first read fails, and the link's key is still known afterwards
[a, b] = game();
{
  a.forget();
  await a.create(5e7);
  const read = b.refresh;
  b.refresh = async () => {
    throw new Error("offline");
  };
  await assert.rejects(b.open(a.match, a.guestKey), /offline/);
  b.refresh = read;
  await b.refresh();
  assert.equal(b.kept, false);
}
// not after a match that never started
[a, b] = game();
a.state.turnCount = 0;
a.state.picksMade = 0;
await assert.rejects(a.rematch(), /no rematch/);
console.log("matches: all cases pass");
process.exit(0);
