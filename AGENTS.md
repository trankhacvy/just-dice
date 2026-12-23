# Dice Duel

A 1v1 dice duel for stakes on Solana devnet. The store build targets the Solana Seeker dApp Store. Read [README.md](README.md) for how it runs.

| Folder | What |
| --- | --- |
| `program/` | Pinocchio program (not Anchor), rules in `program/rules/`, magicsvm tests in `program/tests-svm/` |
| `web/` | Wallet and chain client. Godot calls it through `window.duel` |
| `godot/` | The game (`scenes/duel.tscn`), exported to web and Android |
| `android/` | Godot plugin `DiceChain`: runs `web/src` in a hidden page and opens wallet apps. `android/build.sh` builds the APK |

## Commands

| Command | Does |
| --- | --- |
| `make build` | Exports the game and bundles `duel.js` into `build/web` |
| `make run` | Serves `build/web` at http://localhost:8765 |
| `make test` | Runs the rule tests and the program tests |
| `make check` | The gate: tests, then a web build with no script or bundle errors |
| `make devnet` | Plays real matches on devnet. Spends devnet SOL from `~/.config/solana/id.json` |

## Gate

`make check` must pass before every commit you hand over.

## Testing

Test in the browser, never only with unit tests, whenever a change touches what the user sees or does. Use the project `verify` skill in `.claude/skills/verify/`. A change to money or to the program also runs `make devnet`.

## Money and keys

- Program id on `v2` and its branches: `FNKU8FfiP7JBt415kLbniAbHHVtQrE5pxsVBBJRFkd8X` (`keys/program-v2.json`). Devnet only.
- `main` is the hackathon build on `Eb3MpnD9YHYXzSLJi3rSkqBzCidV6M6DvZUGc4ZZiTFY` (`keys/program.json`). Never deploy `v2` code to it.
- Never commit `program/keys/`.
- A change that moves lamports gets a test for the wrong signer and the wrong account, and an independent review.
- Deploying the program needs the owner's go, and Agave CLI 4.x (`solana --version`).

```sh
cd program && cargo build-sbf --tools-version v1.54 --arch v3
solana program deploy target/deploy/dice_duel.so --program-id keys/program-v2.json -u https://rpc.magicblock.app/devnet --use-rpc
```

## Issue tracker

Work is tracked in GitHub Issues at `trankhacvy/just-dice`. Never use Linear in this repo, and ignore pstack's Linear issue playbook and `pstack:new-issue` skill here.

- To do an issue (`#12`, an issue link, or "pick up an issue"), follow [.agents/playbooks/github-issue.md](.agents/playbooks/github-issue.md).
- To create an issue, use the project `new-issue` skill in `.claude/skills/new-issue/`.
- Template, labels, statuses, follow-ups, and how to attach screenshots: [.agents/github-issues.md](.agents/github-issues.md).
- Labels are created by `scripts/setup-labels.sh`.

## Branches and pull requests

- Commit or push only when the owner asks.
- `main` is frozen for the hackathon. Issue work branches off `v2` and its PR targets `v2`, as `<issue number>-<short-slug>`, for example `7-fix-wallet-sheet`.
- One issue per PR. The body follows `.github/pull_request_template.md` and starts its `## Why` with `Fixes #N`.
- Never merge. The owner merges.
- Commit messages are short and plain. No co-author lines and no session links.

## Code rules

- No magic numbers or strings. Name them in a constant or a small enum.
- Early returns over nested `if`. Function names under 30 characters. Enums, not booleans, as parameters.
- Blank lines between logical blocks.
- The rules live in `program/rules/`. `web/src/fake.js` copies them: change both.
- The account layout lives in `program/src/state.rs` and `web/src/protocol.js`: change both.

## UI

- Write for players, not developers. Plain words, no chain terms, no explaining sentences. The only chain label is `DEVNET`.
- Style reference: `godot/scripts/duel_ui.gd` (`DuelUi`) and `godot/scripts/duel_account.gd`.
- Build from `DuelUi` helpers and the art in `godot/assets/ui/`. Never ship a raw default control.
- The canvas is 720 x 1280, portrait. Taller phones show more above and below it: cover them with `DuelUi.veil`.
- A screen shows every state: loading, empty, error, long text, many items.
- Preview states without the chain with `?fake`. A new screen or flow is mocked there first.

## Writing

- Docs, issues, PRs, and comments: simple English, short sentences.
- Text in the game: English.
- Talk to the owner in Vietnamese.
- Never use the em dash. Use "-".

## Decision trail

Every `/poteto-mode` run keeps a `show-me-your-work` trail at `~/.claude/traces/<YYYY-MM-DD>-<task-slug>.tsv`.
