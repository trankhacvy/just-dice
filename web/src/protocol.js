// The on-chain program as seen from a client: addresses, instructions, account layout.
import { PublicKey, SystemProgram, TransactionInstruction } from "@solana/web3.js";
import { Buffer } from "buffer";

export const PROGRAM = new PublicKey("FNKU8FfiP7JBt415kLbniAbHHVtQrE5pxsVBBJRFkd8X");
export const BASE_RPC = "https://rpc.magicblock.app/devnet";
export const ER_RPC = "https://devnet-as.magicblock.app";
export const DELEGATION = new PublicKey("DELeGGvXpWV2fqJUhqcF5ZSYMS4JTLjteaAMARRSaeSh");

const VALIDATOR = new PublicKey("MAS1Dt9qreoRMQ14YQuhg8UTZMMzDdKhmkZMECCzk57");
const ER_QUEUE = new PublicKey("5hBR571xnXppuCPveTrctfTU7tJLSN94nq7kv7FRK5Tc");
const VRF = new PublicKey("Vrf1RNUjXmQGjmQrQLvJHs9SNkvDJEsRVFPkfSQUwGz");
const MAGIC = new PublicKey("Magic11111111111111111111111111111111111111");
const MAGIC_CONTEXT = new PublicKey("MagicContext1111111111111111111111111111111");
const SLOT_HASHES = new PublicKey("SysvarS1otHashes111111111111111111111111111");

export const Ix = Object.freeze({
  CREATE: 0, JOIN: 1, CANCEL: 2, DELEGATE: 3, START: 4, PICK: 5, ROLL: 6,
  COMMIT: 7, RETRY: 8, CLAIM_TIMEOUT: 9, CLOSE: 10, SETTLE: 11, TICK: 13, FUND: 14, WITHDRAW: 15,
  REQUEST_RESCUE: 16, RESCUE: 17, CLOSE_MATCH: 18, ENQUEUE: 20,
});
export const Phase = Object.freeze({
  LOBBY: 0, DEALING: 1, DRAFT: 2, TURN_START: 3, ROLLING: 4, CHOOSING: 5, RESOLVING: 6, FINISHED: 7,
});
export const WAITING = [Phase.DEALING, Phase.ROLLING, Phase.RESOLVING];
export const KEEP = 255;
/** What each player also pays per match, in lamports. It covers the rollup session. */
export const MATCH_COST = 1_500_000;
/** The part of the pot a win pays to the treasury. */
export const FEE_SHARE = 0.05;
/** Seconds past the deadline before a match the oracle abandoned can be voided. */
export const STALL_SECONDS = 300;
/** Seconds past its end before a delegated match can be asked back from its validator. */
export const RESCUE_MARGIN_SECONDS = 30 * 60;
/** Seconds a creator has to start once the match is delegated. */
export const QUEUED_START_SECONDS = 60;
export const INVITED_START_SECONDS = 300;
/** Seconds an open match waits before anyone may cancel it. Its deadline is this long after it was made. */
export const LOBBY_SECONDS = 15 * 60;
/** Seconds an entry in a stake's queue counts as someone waiting. */
export const QUEUE_FRESH_SECONDS = 120;
/** The delegation program's record of such a request. */
export const REQUEST_LEN = 48;
/** Where that record holds the slot from which the match can be taken. */
const REQUEST_EXPIRY_AT = 40;
/** Where a pending commit's record holds the validator that made it. */
const COMMITTER_AT = 8;

const DICE = 3;
const SLOTS = 6;
const POOL = 6;
const PLAYER_AT = [58, 144];
const ENDS_AT = 230;
export const MATCH_LEN = 238;
const QUEUE_TIME_AT = 32;
export const QUEUE_LEN = 40;
/** A purse holds the session key, when it expires (unix seconds) and what it may still stake. */
const PURSE_EXPIRES_AT = 32;
const PURSE_BUDGET = 40;
export const PURSE_LEN = 48;

export const find = (seeds, owner = PROGRAM) => PublicKey.findProgramAddressSync(seeds, owner)[0];

export function u64(value) {
  const bytes = Buffer.alloc(8);
  bytes.writeBigUInt64LE(BigInt(value));
  return bytes;
}

export const matchAddress = (creator, matchId) =>
  find([Buffer.from("match"), creator.toBuffer(), u64(matchId)]);
export const vaultAddress = (match) => find([Buffer.from("vault"), match.toBuffer()]);
/** Where players of one stake find each other. It names the match that waits. */
export const queueAddress = (stake) => find([Buffer.from("queue"), u64(stake)]);
export const HOUSE = find([Buffer.from("house")]);
export const TREASURY = find([Buffer.from("treasury")]);
/** An account the delegation program keeps about a match. */
const delegationAddress = (seed, match) => find([Buffer.from(seed), match.toBuffer()], DELEGATION);
export const requestAddress = (match) => delegationAddress("undelegation-request", match);
export const commitRecordAddress = (match) => delegationAddress("commit-state-record", match);
export const expirySlot = (request) => Number(request.readBigUInt64LE(REQUEST_EXPIRY_AT));
export const committer = (record) =>
  new PublicKey(record.subarray(COMMITTER_AT, COMMITTER_AT + 32));
/** The game wallet of an owner. Matches record it as the player. */
export const purseAddress = (owner) => find([Buffer.from("purse"), owner.toBuffer()]);

const meta = (pubkey, isWritable = false, isSigner = false) => ({ pubkey, isWritable, isSigner });

function build(ix, keys, ...data) {
  return new TransactionInstruction({
    programId: PROGRAM,
    keys,
    data: Buffer.concat([u64(ix), ...data.map((part) => Buffer.from(part))]),
  });
}

/**
 * Lets `session` stake from the owner's purse until `expiresAt`, up to `budget` lamports
 * in total. Creates the purse if needed, and replaces any earlier session.
 */
export const fund = (owner, session, expiresAt, budget) =>
  build(Ix.FUND, [
    meta(owner, true, true), meta(purseAddress(owner), true), meta(SystemProgram.programId),
  ], session.toBuffer(), u64(expiresAt), u64(budget));

/** What a purse's data says about its session. */
export const sessionOf = (data) => {
  const bytes = Buffer.from(data);
  return {
    key: new PublicKey(bytes.subarray(0, PURSE_EXPIRES_AT)),
    expiresAt: Number(bytes.readBigUInt64LE(PURSE_EXPIRES_AT)),
    budget: Number(bytes.readBigUInt64LE(PURSE_BUDGET)),
  };
};

export const withdraw = (owner, lamports) =>
  build(Ix.WITHDRAW, [meta(owner, true, true), meta(purseAddress(owner), true)], u64(lamports));

/** `guest` is who the second seat is kept for: a purse, or the key of an invite link. */
export const create = (session, purse, match, matchId, stake, guest = PublicKey.default) =>
  build(Ix.CREATE, [
    meta(session, true, true), meta(purse, true), meta(match, true),
    meta(vaultAddress(match), true), meta(HOUSE, true), meta(SystemProgram.programId),
  ], u64(matchId), u64(stake), guest.toBuffer());

/**
 * Puts a waiting match in the queue of its stake. `queuedMatch` is the match the queue
 * names now, or `match` itself when it names none.
 */
export const enqueue = (session, match, stake, queuedMatch) =>
  build(Ix.ENQUEUE, [
    meta(session, true, true), meta(match, true), meta(queueAddress(stake), true),
    meta(queuedMatch), meta(HOUSE, true), meta(SystemProgram.programId),
  ]);

/** `stake` is what the player agreed to. `guest` signs too when the seat is kept for a link's key. */
export const join = (session, purse, match, stake, guest) =>
  build(Ix.JOIN, [
    meta(session, true, true), meta(purse, true), meta(match, true),
    meta(vaultAddress(match), true), ...(guest ? [meta(guest, false, true)] : []),
  ], u64(stake));

export function delegate(wallet, match, validator = VALIDATOR) {
  const bytes = match.toBuffer();
  return build(Ix.DELEGATE, [
    meta(wallet, true, true), meta(match, true), meta(PROGRAM),
    meta(find([Buffer.from("buffer"), bytes]), true),
    meta(delegationAddress("delegation", match), true),
    meta(delegationAddress("delegation-metadata", match), true),
    meta(SystemProgram.programId), meta(DELEGATION), meta(validator), meta(HOUSE, true),
  ]);
}

/** A move without randomness, signed by the session key. */
export const move = (ix, session, match, data = []) =>
  build(ix, [meta(session, false, true), meta(match, true)], data);

/** A move that asks VRF. */
export const draw = (ix, session, match, data = []) =>
  build(ix, [
    meta(session, true, true), meta(match, true), meta(ER_QUEUE, true),
    meta(find([Buffer.from("identity")])), meta(VRF), meta(SLOT_HASHES),
    meta(SystemProgram.programId),
  ], data);

/** What `tick` needs, and so what `start` hands to the crank it schedules. */
const crankKeys = (match) => [
  meta(match, true), meta(ER_QUEUE, true), meta(find([Buffer.from("identity")])), meta(VRF),
  meta(SLOT_HASHES), meta(SystemProgram.programId), meta(MAGIC_CONTEXT, true), meta(MAGIC),
  meta(PROGRAM),
];

export const start = (session, match) =>
  build(Ix.START, [meta(session, true, true), ...crankKeys(match)]);

/** The crank's job, which anyone may do: it takes no signer. */
export const tick = (match) => build(Ix.TICK, crankKeys(match));

export const claimTimeout = (match) => build(Ix.CLAIM_TIMEOUT, [meta(match, true)]);

export const close = (session, match) =>
  build(Ix.CLOSE, [
    meta(session, true, true), meta(match, true), meta(MAGIC_CONTEXT, true), meta(MAGIC),
  ]);

const payees = (state) => {
  const a = state.players[0].wallet;
  const b = state.players[1].wallet;
  return [a, b.equals(PublicKey.default) ? a : b];
};

export const settle = (match, state) => {
  const [a, b] = payees(state);
  return build(Ix.SETTLE, [
    meta(match, true), meta(vaultAddress(match), true), meta(a, true), meta(b, true),
    meta(SystemProgram.programId), meta(HOUSE, true), meta(TREASURY, true),
  ]);
};

/** Closes a paid match and gives its rent back to the house. Nobody has to sign. */
export const closeMatch = (match) =>
  build(Ix.CLOSE_MATCH, [meta(match, true), meta(HOUSE, true)]);

export const cancel = (wallet, match, state) => {
  const [a, b] = payees(state);
  return build(Ix.CANCEL, [
    meta(wallet, false, true), meta(match, true), meta(vaultAddress(match), true),
    meta(a, true), meta(b, true), meta(SystemProgram.programId),
  ]);
};

const rescueKeys = (match) => [
  meta(match, true), meta(PROGRAM), meta(HOUSE, true), meta(requestAddress(match), true),
  meta(delegationAddress("delegation", match), true),
  meta(delegationAddress("delegation-metadata", match), true),
  meta(SystemProgram.programId), meta(DELEGATION),
];

/** Asks a silent validator for the match. Takes no signer, and the house pays the rent. */
export const requestRescue = (match) => build(Ix.REQUEST_RESCUE, rescueKeys(match));

/**
 * Takes the match back once the request has timed out, and pays it. `reimbursement`
 * is the committer of a pending commit, or any writable account if there is none.
 */
export const rescue = (match, state, reimbursement) => {
  const [a, b] = payees(state);
  return build(Ix.RESCUE, [
    ...rescueKeys(match),
    meta(delegationAddress("state-diff", match), true), meta(commitRecordAddress(match), true),
    meta(reimbursement, true), meta(vaultAddress(match), true), meta(a, true), meta(b, true),
    meta(TREASURY, true),
  ]);
};

/** What a queue says: the match that waits, and when it last asked to (unix seconds). */
export function decodeQueue(data) {
  if (data.length !== QUEUE_LEN) throw new Error("not a queue account");
  const bytes = Buffer.from(data);
  return {
    match: new PublicKey(bytes.subarray(0, QUEUE_TIME_AT)),
    at: Number(bytes.readBigUInt64LE(QUEUE_TIME_AT)),
  };
}

function decodePlayer(data, at) {
  const faces = [];
  for (let die = 0; die < DICE; die++) {
    const start = at + 68 + die * SLOTS;
    faces.push([...data.subarray(start, start + SLOTS)]);
  }
  return {
    wallet: new PublicKey(data.subarray(at, at + 32)),
    hp: data[at + 64],
    shield: data[at + 65],
    poison: data[at + 66],
    poisonTurns: data[at + 67],
    faces,
  };
}

/** Who the empty second seat is kept for, or null. It is in the session of that seat until someone sits. */
function guestOf(data) {
  const seat = PLAYER_AT[1];
  const [wallet, guest] = [0, 32].map((at) => new PublicKey(data.subarray(seat + at, seat + at + 32)));
  return wallet.equals(PublicKey.default) && !guest.equals(PublicKey.default) ? guest : null;
}

export function decode(data) {
  if (data.length !== MATCH_LEN) throw new Error("not a match account");
  const steps = [];
  for (let i = 0; i < data[26]; i++) steps.push([data[16 + i * 2], data[17 + i * 2]]);
  return {
    phase: data[0],
    outcome: data[1],
    turn: data[2],
    turnCount: data[3],
    firstPicker: data[4],
    picksMade: data[5],
    pool: [...data.subarray(6, 6 + POOL)],
    rolled: [...data.subarray(12, 12 + DICE)],
    steps,
    // Practice is the only bot match, and it never reaches a chain.
    vsBot: false,
    queued: data[27] !== 0,
    settled: data[28] !== 0,
    // The client sets the id to the time it created the match, in milliseconds.
    matchId: Number(data.readBigUInt64LE(30)),
    stake: Number(data.readBigUInt64LE(38)),
    deadline: Number(data.readBigUInt64LE(46)),
    endsAt: Number(data.readBigUInt64LE(ENDS_AT)),
    guest: guestOf(data),
    players: PLAYER_AT.map((at) => decodePlayer(data, at)),
  };
}
