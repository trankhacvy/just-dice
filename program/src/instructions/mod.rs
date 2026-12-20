mod lobby;
mod money;
mod play;
mod rollup;

pub use lobby::{cancel, create, join};
pub use money::settle;
pub use play::{callback_randomness, claim_timeout, commit, pick, retry, roll, start};
pub use rollup::{callback_undelegate, close, delegate};

use dice_duel_rules::{RuleError, Seat};
use pinocchio::{
    error::ProgramError,
    sysvars::{clock::Clock, Sysvar},
    AccountView, Address,
};

use crate::state::Meta;

/// How long a player may sit on their move.
const TURN_SECONDS: u64 = 60;
/// How long an open match waits for an opponent and a start.
const LOBBY_SECONDS: u64 = 15 * 60;
/// How long past the deadline an unanswered oracle request voids the match.
const STALL_SECONDS: u64 = 5 * 60;

pub enum Error {
    WrongPhase = 0,
    BadChoice = 1,
    NotYourMove = 2,
    BadStake = 3,
    TooEarly = 4,
    AlreadySettled = 5,
    StaleRandomness = 6,
    UnknownValidator = 7,
    UnknownOracle = 8,
}

impl From<Error> for ProgramError {
    fn from(error: Error) -> Self {
        ProgramError::Custom(error as u32)
    }
}

fn rule(error: RuleError) -> ProgramError {
    match error {
        RuleError::WrongPhase => Error::WrongPhase.into(),
        RuleError::BadChoice => Error::BadChoice.into(),
    }
}

/// A seated human, by wallet or session key.
fn is_player(meta: &Meta, key: &Address) -> bool {
    meta.controls(Seat::A, key) || (!meta.vs_bot && meta.controls(Seat::B, key))
}

fn require_signer(account: &AccountView) -> Result<(), ProgramError> {
    if !account.is_signer() {
        return Err(ProgramError::MissingRequiredSignature);
    }
    Ok(())
}

fn now() -> Result<u64, ProgramError> {
    Ok(Clock::get()?.unix_timestamp as u64)
}

fn next_deadline() -> Result<u64, ProgramError> {
    Ok(now()?.saturating_add(TURN_SECONDS))
}

fn lobby_deadline() -> Result<u64, ProgramError> {
    Ok(now()?.saturating_add(LOBBY_SECONDS))
}
