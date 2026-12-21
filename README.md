# Dice Duel

1v1 dice duel on Solana devnet: draft faces, stake SOL, winner takes the pot.
Moves run on a MagicBlock Ephemeral Rollup, dice come from MagicBlock VRF.

| Folder | What |
|---|---|
| `program/` | Pinocchio program and rules |
| `web/` | wallet and chain client, devnet test |
| `godot/` | the game (`scenes/duel.tscn`) |

```sh
cd web && npm i && npm run build          # needs Godot 4.8 and its web export templates
python3 -m http.server 8765 -d ../build/web
```

Open http://localhost:8765 and press PRACTICE to play the bot with no wallet, or log in with a Wallet Standard wallet on devnet to stake.

Coins sit in a per-player account of the program (the purse). The player approves once;
a key in the browser then stakes from it without prompts. Only the owner can cash out.

UI testing without the chain: add `?fake`, plus `&hp=20` (short match), `&invite` or `&broke`.
Two players on one machine: open the invite link with `&player=2`.

Serving to other devices needs HTTPS.
