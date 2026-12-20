---
name: verify
description: "Drive the Dice Duel web game in a browser like a player: build, serve, tap the canvas, read the game state, and capture screenshots as evidence. Use to prove any UI, wallet, or chain change in this repo, to run Done when checks for an issue, or when a test alone cannot show the user path."
---

# Verify Dice Duel in the browser

The game is a Godot canvas with a JavaScript client beside it. You see it in screenshots and read it through `window.duel`. Use the `agent-browser` CLI. All commands run from the repo root.

## Launch

```sh
make build                    # after every code change
make run &                    # http://localhost:8765
mkdir -p .audit/verify
agent-browser open "http://localhost:8765/?fake" && agent-browser set viewport 360 640
```

Wait about 10 seconds for Godot to load. A plain reload can serve the old build, so close the browser and open again after a build.

| Address | Gives |
| --- | --- |
| `?fake` | Chain, oracle, rival, and wallet are all faked. No SOL moves |
| `&hp=20` | A short match |
| `&invite` | The screen of someone who was challenged |
| `&broke` | Money never arrives |
| no `?fake` | Real devnet |
| `&player=2` | A second set of keys in the same browser |

## Read and drive

```sh
agent-browser eval "window.duel.snapshot()"          # account, balance, busy, error, match
agent-browser eval "window.duel.run('demo'); 1"      # one action, see actions in web/src/main.js
agent-browser screenshot .audit/verify/home.png
agent-browser errors
```

The canvas is 720 x 1280, so at a 360 x 640 viewport a screen point is half its Godot position. Tap with `agent-browser mouse move X Y && agent-browser mouse down && agent-browser mouse up`.

Ready for the next action means `busy` is empty. A match is over when `match.phase` is 7, and paid when `match.settled` is true.

## Feature recipes

| Feature | Path | Proof |
| --- | --- | --- |
| Demo account | `demo`, then `bot` with 0.05 | Balance drops by the stake |
| Real wallet | `signin` 'Mock Wallet', `add` 0.5, `bot`, `cashout` | `__mock.signed` goes up once for add and once for cash out, never for a match |
| Draft and turns | `pick` index die slot, `roll`, `commit` 255 | `match.phase` and hp change |
| Sound | Cannot be heard. Meter the Web Audio output | A level above 0 after a tap |

## Mock wallet

```sh
agent-browser close --all
agent-browser --init-script .claude/skills/verify/scripts/mock-wallet.js open "http://localhost:8765/?player=w"
agent-browser eval "JSON.stringify(window.__mock)"
```

On devnet the mock account needs SOL first: `solana transfer <__mock.address()> 0.6 -u https://rpc.magicblock.app/devnet --allow-unfunded-recipient`.

## Evidence

Keep screenshots in `.audit/verify/` (git-ignored). Drive the user path: tap what a player taps, and use `window.duel.run` only to reach a state. To put a screenshot on an issue or PR, run `scripts/publish-evidence.sh <number> <files>` from this skill.

A real Phantom wallet and a real phone cannot be driven from here. Say so in the report.

## Cleanup

```sh
agent-browser close --all
kill %1
```

The owner's own browser tabs keep playing sound after the server stops.
