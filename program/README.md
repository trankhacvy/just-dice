# dice-duel program

Staked 1v1 dice duel (player or on-chain bot). Pinocchio, `wheels` layouts, MagicBlock Ephemeral Rollup and VRF.

Devnet: `Eb3MpnD9YHYXzSLJi3rSkqBzCidV6M6DvZUGc4ZZiTFY`

```sh
cargo build-sbf --tools-version v1.54 --arch v3
cargo test -p dice-duel-rules       # game rules
(cd tests-svm && cargo test)        # full matches in-process
solana program deploy target/deploy/dice_duel.so --program-id keys/program.json \
  --url https://rpc.magicblock.app/devnet --use-rpc   # needs Solana CLI 4.x
(cd ../web && npm i && npm run devnet)   # a full match on devnet
```

The rollup caches the program: wait about a minute after a deploy.
`keys/program.json` is not in git, so back it up.

## Flow

```
Solana:  create -> join -> delegate
Rollup:  start -> pick x6 -> (roll -> commit) repeat -> close
Solana:  settle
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

## Match account offsets

phase 0, outcome 1, turn 2, turn_count 3, pool 6 (6), rolled 12 (3), steps 16 (5 x die, slot), step_count 26, player A 58, player B 144.
Player: wallet 0, session 32, hp 64, shield 65, poison damage 66, poison turns 67, faces 68 (3 x 6).

## Known limits

- No way to withdraw from the house or reclaim match rent.
- The bot's rules are public, so a good player may drain the house.
