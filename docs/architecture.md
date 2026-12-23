# Dice Duel v2: architecture

Status: **approved by the owner** on 2026-12-20. It builds on [product.md](product.md).

Sections marked **today** describe the code on this branch. Sections marked **v2** are the design.

## Components

```mermaid
flowchart TB
  subgraph Client
    G[Godot game on web] -- window.duel --> J[JS client]
    A[Godot game on Android] -- DiceChain plugin, hidden page --> J
  end
  J -- lobby, money --> S[(Solana: program)]
  J -- moves --> E[(Ephemeral Rollup: same program)]
  S -- delegate --> E
  E -- commit, Magic Action settle --> S
  E -- request --> V[VRF oracle]
  V -- callback --> E
  E -- crank: tick every second --> E
  S -. transactions .-> B[v2 backend: indexer, leaderboard, push]
  J -- read --> B
```

| Component | Job | Trusted with money |
| --- | --- | --- |
| Program (Pinocchio) | Rules, stakes, payouts | yes |
| Ephemeral Rollup | Runs a match, fast and without prompts | runs the result |
| VRF | Every dice roll | decides rolls |
| Crank | Ends idle matches, closes and pays | no, `tick` takes no signer |
| JS client | Wallet, session key, instructions | holds the session key |
| Godot game | Screens | no |
| Backend (new) | Reads chain history, serves leaderboard, invites, notifications | **no**, it holds no key that moves funds |

The player trusts the rollup validator to run the program honestly. The program only accepts validators on its own list. The local test validator, whose key is public, is on it only in builds with the `test-validator` feature.

## Accounts

| Account | Seeds | Today | v2 |
| --- | --- | --- | --- |
| Match | `match`, creator purse, match id | 238 bytes, `ends_at` last, delegated while playing. Byte 27 is `queued`: 1 when the match went through the queue. While the second seat is empty, its session names the guest the seat is kept for, or is zero | closed after payout |
| Vault | `vault`, match | both stakes, never delegated | stakes and both match costs |
| House | `house` | pays match rent and delegation, funds the bot | pays match rent and delegation, gets match costs |
| Purse | `purse`, owner | 32 bytes: session key | session key, expiry, stake cap |
| Treasury | `treasury` | | fees |
| Queue | `queue`, stake (u64 LE) | 40 bytes: the waiting match, then the unix time of its last `enqueue`. The house pays its rent once per tier, 0.05 and 0.1 SOL | same |
| Identity | `identity` | signs VRF requests | same |

## Instructions

| Instruction | Where | Who signs | Today | v2 |
| --- | --- | --- | --- | --- |
| `fund` | Solana | owner | sets session | adds expiry and cap |
| `withdraw` | Solana | owner | purse to owner | same |
| `create`, `join` | Solana | session, and the guest key on `join` when the seat is kept for one | stake from purse | plus match cost. `create` may keep the second seat for a guest. `join` names the stake the player agreed to |
| `enqueue` (20) | Solana | creator session | | puts the creator's waiting match in the queue of its stake, or refreshes its own entry. Moves no player money |
| `cancel` | Solana | creator, or anyone when late | refunds | same. The queue is not cleared: an entry whose match no longer waits counts as empty |
| `delegate` | Solana | player | house pays, through our own CPI, and sets `ends_at` | same, and sets the start deadline: 60 seconds for a queued match, 300 for an invited one |
| `start` | rollup | creator session | either player | only the creator, before the start deadline |
| `pick`, `roll`, `commit`, `retry` | rollup | session | play | same, no bot |
| `callback_randomness` | rollup | VRF identity | dice | same |
| `tick` | rollup | none | bot, timeouts, pay | timeouts, pay |
| `claim_timeout`, `close` | rollup or Solana | anyone, player | end, commit | same |
| `settle` | Solana | none | pays the vault | takes fee and match costs first |
| `close_match` | Solana | none | | returns match rent to the house |
| `request_rescue`, `rescue` | Solana | none, when very late | takes a match back from a dead validator | plus the match cost refund |
| `withdraw_fees` | Solana | treasury authority | | treasury out |

The treasury authority is a constant in the program. On mainnet it is a multisig.

## Money

### Today

Measured on devnet, from one match:

| Item | Lamports | Who ends up paying |
| --- | --- | --- |
| Delegation record and metadata deposit | 3,215,520 | house |
| of it, session fee kept at undelegation | 3,000,000 | gone |
| of it, returned to the delegation rent payer | 215,520 | the house gets it back |
| Match account rent | 921,850 | house, never recovered |

The house is the delegation rent payer, so a player gains nothing from a match they play against themselves. The program before this paid the 215,520 to the session key, and the deployed one still does until the next deploy. Devnet rent is lower than the usual mainnet rate, so compute rent from the sysvar and never from a constant.

### v2

```mermaid
flowchart LR
  PA[Purse A] -- stake + cost --> VA[Vault]
  PB[Purse B] -- stake + cost --> VA
  H[House] -- delegation deposit, match rent --> D[Delegation and match]
  D -- unused deposit, match rent --> H
  VA -- both costs --> H
  VA -- 5% of pot --> T[Treasury]
  VA -- rest of pot --> W[Winner purse]
```

- The house is the delegation rent payer. The unused deposit then returns to the house, not to a player.
- The SDK builder cannot sign with a second PDA, so the program writes the delegate CPI itself, signed with the house and match seeds (`instructions/delegate.rs`).
- Match cost is 1,500,000 lamports per player, half the session fee. The house breaks even on every match the rollup runs.
- `cancel` and `rescue` refund stake and match cost. `settle` keeps the match cost.
- Fee applies to a win only: `pot * 500 / 10000`, where pot is both stakes. A draw pays no fee.
- Commit fees start at the second commit. A match commits once.

The fees come from the delegation program source: session 3,000,000, commit 1,000,000. The MagicBlock docs page shows ten times less. The measured session fee matches the source.

## One match

```mermaid
sequenceDiagram
  participant A as Player A
  participant B as Player B
  participant S as Solana
  participant R as Rollup
  participant V as VRF
  A->>S: create, enqueue
  B->>S: join + delegate
  A->>R: start (schedules the crank)
  R->>V: request
  V->>R: callback: pool and first picker
  loop six picks, snake order
    A->>R: pick
  end
  loop turns, at most 30
    A->>R: roll
    V->>R: callback: dice
    A->>R: commit (keep or reroll one)
    V->>R: callback: resolve
  end
  R->>S: crank: commit, undelegate, settle
  S->>A: winner is paid
  S->>S: close_match
```

### Failure paths

| Failure | Detected by | Ends as |
| --- | --- | --- |
| No opponent | lobby deadline, 15 minutes | `cancel`, full refund |
| Joined, not delegated | 60 seconds after the join | the creator's client delegates it, or `cancel`, full refund |
| Delegated, never started | start deadline, 60 seconds for a queued match, 300 for an invited one | `claim_timeout`, `close`, `settle`: draw, both stakes back, no fee. No crank runs yet, so the client or backend must call it |
| Match runs too long | `ends_at`, 90 minutes after delegation | draw. No move or oracle answer is accepted after it |
| Player idle on their move | 60 second turn deadline | that player loses |
| Oracle silent | crank retries, then 5 minutes past the deadline | draw |
| Magic Action does not run | `settled` still false | anyone calls `settle` |
| Validator stops | match still delegated long after its deadline | rescue, below |

### Rescue

The delegation program has an exit for a silent validator: `RequestUndelegation`, then `UndelegateWithRollbackAfterTimeout` 9000 slots later, about one hour. Both take no signer on our side, so anyone can call them.

1. `request_rescue`, from 30 minutes after `ends_at`. The house pays the rent of the request and gets it back.
2. `rescue`, once the 9000 slots passed. It reads the match, rolls it back, resizes it, restores it and pays, all in one instruction. The rollback returns the account **empty**, so anything less would leave the stakes in the vault for good.

- Only the owner program may ask, and both delegation program instructions need the match to sign. The time limit cannot be skipped.
- The request must be signed by the delegation rent payer. That is why the house must pay.
- A match that Solana already holds as finished pays that result. Any other is a draw.
- A commit the validator proposed and never finalized is thrown away. Its rent goes to that validator, so `rescue` takes its address when a commit record exists.
- A healthy validator may answer the request by committing a match in the middle of play. Past `ends_at` every match is a draw, so a losing player gains nothing by asking. `claim_timeout` and `settle` then finish it on Solana.
- Progress made only on the rollup is lost. Both players get refunds.
- The web client does this for the match it remembers.

**Proven in tests only.** The svm tests run it against the delegation program dumped from devnet. They have not run on devnet: neither the rescue, nor how a live validator answers a request. This is the `legacy` path of the delegation program. The newer path there takes the session fee at delegation and has no rollback that we found. MagicBlock can upgrade the program. The tests pin the dump by its hash.

## Matchmaking

No server. One queue account per stake tier (0.05 and 0.1 SOL). The queue only names a match. `create`, `join` and `cancel` move the money.

1. The client reads the queue.
2. It names a match that still waits and is younger than 2 minutes: the client `join`s it and `delegate`s.
3. Otherwise: the client `create`s a match and `enqueue`s it.
4. `enqueue` takes the entry only if the queue is empty, or names this match, or the entry is older than 2 minutes, or its match no longer waits. A match waits while it is open, alone and unsettled. A closed, delegated, joined or cancelled one does not. Else the error is `QueueTaken` (13).
5. The client passes the match the entry names as the queued match. If the entry changed meanwhile, the call fails with `InvalidSeeds`, and the client reads again. The same holds when two players race.
6. A waiting client calls `enqueue` again every minute. Each call moves the entry time and the match deadline by 15 minutes, so an abandoned match expires.
7. A joined match must be delegated within 60 seconds. `join` and `delegate` come in one transaction, so only someone holding the match back needs longer. The creator's client then delegates it, and after 60 seconds anyone can `cancel` it. Without this limit a joiner could wait until the creator left, and win on the timer.
8. Only the creator starts the match. The client does it at once, or asks for a tap when the creator waited more than a minute, since they may have looked away. If nobody starts, it ends as a draw after 60 seconds, and both players lose the match cost, not the stake.
9. A hidden page does not refresh its entry, because it cannot start a match.

Only a creator's own session may enqueue, and only a stake in the tier list gets a queue, so nobody can make the house pay rent for endless queues. A tier queue is one write lock. It is far above what we expect. #25 measures it.

## Kept seats

`create` takes a guest address, and only that guest can `join`.

- **Rematch:** the guest is the rival's purse.
- **Invite link:** the guest is a key made for that link. The link carries its secret after the `#`, which browsers do not send to servers, and the joiner's client signs `join` with it. Whoever has the link can take the seat, once.
- **Matchmaking:** no guest, so anyone can join. `enqueue` refuses a match with a kept seat.

The guest key opens the seat and nothing else. `join` also carries the stake the player saw, and fails if the match has another one.

## Session key

The session stakes without prompts, so a stolen one can lose a purse: a thief plays the victim against the thief's own wallet and lets the victim time out. v2 limits this with an expiry and a total stake budget that the owner signs in `fund`. Every stake lowers the budget. A cap per match would not help, because a thief can repeat matches. Web keeps the key in `localStorage`, so the game page must run no third-party script. Android keeps it in the system keystore.

## Backend

A Cloudflare Worker with D1. It reads program transactions and serves:

- leaderboard and season points, computed from fees paid
- match history with each VRF transaction
- invite records for reward display. The on-chain program pays the reward
- push notifications
- a sweeper that calls permissionless instructions on stuck matches, and alerts

If it is down, matches and payouts still work.

## Environments

| | Program id | Cluster | Branch |
| --- | --- | --- | --- |
| Hackathon | `Eb3MpnD9YHYXzSLJi3rSkqBzCidV6M6DvZUGc4ZZiTFY` | devnet | `main`, frozen |
| v2 | set in #3 | devnet | `v2` |
| Release | new at launch | mainnet | `v2` |

Validator and VRF queue addresses differ per cluster. They move from code constants to a build feature.

## Decisions

| Question | Choice | Why |
| --- | --- | --- |
| Rollup or VRF only | rollup | VRF on Solana costs about 0.0005 SOL a roll and takes a second or two. A match has about 40 |
| Matchmaking server | none | a queue account is enough |
| Backend | yes, read only | leaderboard and push need one |
| UI | keep Godot | it works and exports to web and Android |
| Android | native Godot export, JS client in a hidden page | the game draws without a browser, and both builds share one client and one queue |
| Bot on chain | remove | staked bots can be farmed, free ones drain the house |

## Open

- Does MagicBlock confirm the mainnet fees and validator addresses?
- Which delegation path does mainnet run? If it takes the fee at delegation, a rescue cannot refund the match cost from the house without a loss, and the rescue may not exist.
- Legal and store review of wagering is left to the owner.
