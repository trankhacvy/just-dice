# dice-duel program

Staked 1v1 dice duel (player or on-chain bot). Pinocchio, `wheels` layouts, MagicBlock Ephemeral Rollup and VRF.

Devnet: `FNKU8FfiP7JBt415kLbniAbHHVtQrE5pxsVBBJRFkd8X`

```sh
(cd .. && make test)                # rule tests, both builds, full matches in-process
                                    # the first run dumps the delegation program from devnet
cargo build-sbf --tools-version v1.54 --arch v3
solana program deploy target/deploy/dice_duel.so --program-id keys/program-v2.json \
  --url https://rpc.magicblock.app/devnet --use-rpc   # needs Solana CLI 4.x
(cd ../web && npm i && npm run devnet)   # a bot match on devnet; also: friend, abandon
```

The test validator's key is public, so only a build with the `test-validator` feature takes it. `make test` puts that build in `target/test-deploy`, never in `target/deploy`.

The rollup caches the program: wait about a minute after a deploy.
`keys/program-v2.json` is not in git, so back it up.

## Flow

```
Solana:  create -> join -> delegate
Rollup:  start -> pick x6 -> (roll -> commit) repeat
Solana:  settle, run by a Magic Action
```

Stakes (0.01 to 0.1 SOL) sit in a vault at `["vault", match]`. The bot's stake comes from `["house"]`.

## Instructions

Data starts with a u64 LE tag. Account order is in `src/instructions`.

| Tag | Name | Data |
|---|---|---|
| 0 | create | match_id u64, stake u64, session key, vs_bot u8 |
| 1 | join | session key |
| 2 | cancel | |
| 3 | delegate | |
| 4 | start | |
| 5 | pick | pool index, die, slot |
| 6 | roll | |
| 7 | commit | die to reroll, 255 keeps |
| 8 | retry | |
| 9 | claim_timeout | |
| 10 | close | |
| 11 | settle | |
| 13 | tick | |
| 14 | fund | session key |
| 15 | withdraw | lamports u64 |
| 16 | request_rescue | |
| 17 | rescue | |

12 is the VRF callback.

## Crank

`start` schedules a rollup crank that calls `tick` once a second. There is no server.
Each call does at most one thing, and returns `Ok` when there is nothing to do,
since the rollup drops a crank that keeps failing:

- moves the bot
- ends a match whose player went silent
- asks VRF again if the oracle did not answer
- on a finished match, commits and undelegates it with a Magic Action that runs `settle`

The match PDA owns the crank, so no player can cancel it. `tick` takes no signer,
so anyone can do its job if the crank stops. `close`, `settle` and `claim_timeout`
still work by hand. A bot turn nobody moves for 5 minutes past its limit counts
against the human.

## Match account offsets

phase 0, outcome 1, turn 2, turn_count 3, pool 6 (6), rolled 12 (3), steps 16 (5 x die, slot), step_count 26, player A 58, player B 144, ends_at 230 (238 bytes).
Player: wallet 0, session 32, hp 64, shield 65, poison damage 66, poison turns 67, faces 68 (3 x 6).

## Known limits

- No way to withdraw from the house or reclaim match rent.
- The crank does not reach a lobby: an unstarted match is cancelled by hand.
- Crank task ids are shared by everyone on the rollup, so someone could take a match's id first. The stakes still come out: `tick` and `claim_timeout` work by hand.
- Magic Action fees on mainnet are unverified.
- The bot's rules are public, so a good player may drain the house.
