//! The duel as a pure state machine. Randomness comes in as 32 bytes from VRF.
#![no_std]

mod bot;
mod dice;
mod effects;
mod game;

pub use bot::{bot_pick, bot_reroll, BotPick};
pub use dice::{Face, Rng, DICE, SLOTS};
pub use effects::{Fighter, MAX_HP, POISON_CAP, POISON_TURNS};
pub use game::{Game, Outcome, Phase, RuleError, Seat, Step, MAX_STEPS, MAX_TURNS, PICKS, POOL};
