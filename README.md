# Dice Duel

1v1 dice duel on Solana devnet. Two players put in the same stake, draft faces onto their
dice, then roll until one falls. The winner takes the pot, minus a 5% fee.

Program on devnet: [`FNKU8FfiP7JBt415kLbniAbHHVtQrE5pxsVBBJRFkd8X`](https://explorer.solana.com/address/FNKU8FfiP7JBt415kLbniAbHHVtQrE5pxsVBBJRFkd8X?cluster=devnet)

## How it uses MagicBlock

| Part | What it does here | Code |
|---|---|---|
| Ephemeral Rollup | The match is delegated to it, so a move takes about 0.2 seconds and needs no wallet popup. The stakes never leave Solana. | `program/src/instructions/delegate.rs`, `rollup.rs` |
| VRF | Deals the draft and rolls every die. | `play.rs` |
| Crank | Ends the match when a player stops moving, and closes it when it is over. | `crank.rs`, `tick.rs` |
| Magic Actions | Sends the result back to Solana and pays the winner. Nobody claims anything. | `tick.rs` |
| Undelegation request | If the rollup stops answering, anyone can get both stakes back to the players. | `rescue.rs` |

The design is in [docs/architecture.md](docs/architecture.md). `make check` runs the tests, and
`make devnet` plays and checks real matches on devnet.

## Run it

| Folder | What |
|---|---|
| `program/` | Pinocchio program and rules |
| `web/` | wallet and chain client, devnet test |
| `godot/` | the game (`scenes/duel.tscn`) |
| `android/` | Godot plugin that runs the chain client and wallet apps |

```sh
cd web && npm i && npm run build          # needs Godot 4.8 and its web export templates
python3 -m http.server 8765 -d ../build/web
```

Open http://localhost:8765 and press PRACTICE to play the bot with no wallet, or log in with a Wallet Standard wallet on devnet to stake.

Coins sit in a per-player account of the program (the purse). The player approves once;
a key in the browser then stakes from it without prompts. Only the owner can cash out.

The Android app needs the Android SDK, a JDK and the Godot Android templates:

```sh
ANDROID_HOME=~/Library/Android/sdk android/build.sh
adb install -r build/android/dice-duel.apk
```

It signs with any wallet app that has Mobile Wallet Adapter.

Invite links open in the app. Android allows this only when the site lists the key that signed the
APK, in `web/public/.well-known/assetlinks.json`. It holds the debug key now: add the release key
before a release.

UI testing without the chain: add `?fake`, plus `&hp=20` (short match), `&invite` or `&broke`.
Two players on one machine: open the invite link with `&player=2`.

Serving to other devices needs HTTPS.
