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

Open http://localhost:8765. "Get test SOL" funds the browser wallet.

UI testing without the chain: add `?fake`, plus `&hp=20` (short match), `&invite` or `&broke`.
Two players on one machine: open the invite link with `&player=2`.

Serving to other devices needs HTTPS.
