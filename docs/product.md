# Dice Duel v2: product

Status: **draft, waiting for the owner**. Lines marked (proposed) are not agreed yet.

## What it is

A 1v1 dice duel for stakes on Solana. Both players draft faces onto their dice, then roll until one falls. The winner takes the pot. Matches run on a MagicBlock Ephemeral Rollup and dice come from MagicBlock VRF.

v2 turns the hackathon demo into a product that strangers can play with real money.

## Players

Crypto users who play to earn tokens. They care about the money, a fair roll, and a fast match. They do not care about skins.

## Platforms

| Platform | Notes |
| --- | --- |
| Web, desktop and phone | Any Wallet Standard wallet |
| Solana Seeker | Android app, published only in the Solana dApp Store. No Google Play, no Apple App Store |

## Money

| Item | Rule |
| --- | --- |
| Stake | SOL. SKR later (proposed) |
| Pot | Both stakes. The winner takes it, minus the fee |
| Fee | 5% of the pot, only when someone wins (proposed) |
| Match cost | Each player puts in 0.0015 SOL with the stake. It covers the rollup session, so nobody can drain the house with empty matches (proposed) |
| Draw, cancel, refund | Stake back, no fee. The match cost comes back only if the match never moved to the rollup, or had to be rescued |
| Practice | Free, offline against the bot. No wallet, no SOL (proposed) |
| Token | No project token. Season points only |

Stakes are 0.05 or 0.1 SOL at launch (proposed). At 0.01 SOL the match cost would be 15% of the stake.

## Features

| Feature | v2 | Issue |
| --- | --- | --- |
| Draft and turn duel | exists | |
| Game wallet: one approval, no popups per move, cash out | exists | |
| Challenge a friend by link | exists | |
| Match a stranger at the same stake | in | #10 |
| Rematch | in | #11 |
| Free practice without a wallet | in | #7, #8 |
| First-match tutorial | in | #18 |
| A real choice in each turn | in | #19 |
| Recover a stake if the rollup stops | in | #5 |
| Fee to a treasury | in | #9 |
| Roll proof for every match | in | #23 |
| Season points and leaderboard | in | #20 |
| Invite rewards from fees | in | #21 |
| Paid-entry tournaments | in | #22 |
| Turn and challenge notifications | in | #15 |
| SKR stakes and Genesis Token perks | in | #24 |
| Staked matches against the bot | **removed** (proposed) | #7 |
| Embedded demo money | **removed** | #8 |
| Skins, cosmetics, project token, chat, teams | **out** | |
| Google Play, Apple App Store | **out** | |

## Player flows

### First open

```mermaid
flowchart LR
  A[Open] --> B{Choose}
  B -- Practice --> C[Tutorial match, offline]
  B -- Play for SOL --> D[Connect wallet]
  D --> E[Add coins: one approval]
  E --> F[Home]
  C --> F
```

### Play for a stake

```mermaid
flowchart LR
  H[Home] --> S[Pick a stake]
  S --> Q[Find an opponent]
  Q -- cancel --> H
  Q -- found --> M[Draft, then turns]
  M --> R[Result and payout]
  R -- Rematch --> M
  R --> H
```

A friend challenge replaces "Find an opponent" with a link.

### Cash out

Home, then your coins, then Cash out. One approval. The money goes to the player's own wallet and nowhere else.

## When things go wrong

| Case | What the player gets |
| --- | --- |
| Opponent never comes | Stake back |
| Player stops moving for 60 seconds | That player loses |
| Dice never arrive | Match voided, stakes back |
| Rollup validator stops | Stakes back after about three hours |
| 30 turns pass | Higher HP wins. Equal HP is a draw |

## Success

v2 is worth continuing when strangers come back on a second day and play staked matches. Measure: players per day, share who return, matches per player, fees collected.

## Owner decisions

| # | Question | Proposal |
| --- | --- | --- |
| 1 | Stake token | SOL first, SKR later |
| 2 | Fee | 5% of the pot |
| 3 | Bot | Free offline practice only |
| 4 | Match cost | Each player pays 0.0015 SOL |
| 5 | Stakes | 0.05 and 0.1 SOL |
