mod crank;
mod fees;
mod delegate;
mod lobby;
mod money;
mod play;
mod purse;
mod queue;
mod rescue;
mod rollup;
mod tick;

pub use lobby::{cancel, create, join};
pub use fees::withdraw_fees;
pub use money::{close_match, settle};
pub use play::{callback_randomness, claim_timeout, commit, pick, retry, roll, start};
pub use purse::{fund, withdraw};
pub use queue::enqueue;
pub use rescue::{request_rescue, rescue};
pub use rollup::{callback_undelegate, close, delegate};
pub use tick::tick;

use dice_duel_rules::{Game, Outcome, Phase, RuleError, Seat};
use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    sysvars::{clock::Clock, Sysvar},
    AccountView, Address, ProgramResult,
};
use pinocchio_system::instructions::{Allocate, Assign};

use crate::state::{Meta, MATCH_SEED};

/// How long a player may sit on their move.
const TURN_SECONDS: u64 = 60;
/// How long an open match waits for an opponent and a start.
const LOBBY_SECONDS: u64 = 15 * 60;
/// How long a joined match may wait to be delegated. `join` and `delegate` come in one
/// transaction, so only someone holding the match back needs longer.
const HANDOVER_SECONDS: u64 = 60;
/// How long a delegated match waits for its creator to start it. A stranger from the queue
/// has no reason to wait long.
const QUEUED_START_SECONDS: u64 = 60;
/// An invited friend may need to open the game first.
const INVITED_START_SECONDS: u64 = 5 * 60;
/// How long past the deadline an unanswered oracle request voids the match.
const STALL_SECONDS: u64 = 5 * 60;
/// How long a match may run after delegation. No honest one comes close.
const MATCH_SECONDS: u64 = 90 * 60;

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
    TooLate = 9,
    // 10 was BotStake.
    SessionExpired = 11,
    OverBudget = 12,
    QueueTaken = 13,
    SeatKept = 14,
    OtherStake = 15,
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

/// What the seeds of a match point into.
struct MatchSigner {
    creator: Address,
    id: [u8; 8],
    bump: [u8; 1],
}

impl MatchSigner {
    fn of(meta: &Meta) -> Self {
        Self {
            creator: *meta.creator(),
            id: meta.match_id.to_le_bytes(),
            bump: [meta.bump],
        }
    }

    fn seeds(&self) -> [Seed<'_>; 4] {
        [
            Seed::from(MATCH_SEED),
            Seed::from(self.creator.as_ref()),
            Seed::from(&self.id),
            Seed::from(&self.bump),
        ]
    }
}

/// Whether the match waits for the oracle and not for a player.
fn waits_on_oracle(game: &Game) -> bool {
    matches!(
        game.phase,
        Phase::Dealing | Phase::Rolling | Phase::Resolving
    )
}

/// Whether a match ran past its end. Only a delegated one has an end.
fn is_over_time(meta: &Meta, now: u64) -> bool {
    meta.ends_at != 0 && now > meta.ends_at
}

/// Past its end a match can only be drawn, so nothing else may change it.
fn require_in_time(meta: &Meta) -> Result<(), ProgramError> {
    if is_over_time(meta, now()?) {
        return Err(Error::TooLate.into());
    }
    Ok(())
}

/// How a match ends without its players, once it is late enough to end it.
fn expiry(game: &Game, meta: &Meta, now: u64) -> Option<Outcome> {
    if game.phase == Phase::Finished {
        return None;
    }
    // Nobody is at fault for a match that runs too long.
    if is_over_time(meta, now) {
        return Some(Outcome::Draw);
    }

    // While waiting on the oracle nobody is at fault, so the limit is longer.
    let grace = if waits_on_oracle(game) {
        STALL_SECONDS
    } else {
        0
    };
    if now <= meta.deadline.saturating_add(grace) {
        return None;
    }

    // Nobody is at fault for a silent oracle or an unstarted match.
    if waits_on_oracle(game) || game.phase == Phase::Lobby {
        return Some(Outcome::Draw);
    }
    Some(Outcome::win(game.turn.other()))
}

/// A seated human, by wallet or session key.
fn is_player(meta: &Meta, key: &Address) -> bool {
    meta.controls(Seat::A, key) || meta.controls(Seat::B, key)
}

/// Turns a funded PDA into an account of this program, even if someone sent it
/// lamports first. Fails on an account that already exists, so it cannot be reset.
fn create_owned(
    program_id: &Address,
    account: &AccountView,
    space: usize,
    signers: &[Signer],
) -> ProgramResult {
    // `Allocate` refuses an account that holds data or has another owner.
    Allocate {
        account,
        space: space as u64,
    }
    .invoke_signed(signers)?;
    Assign {
        account,
        owner: program_id,
    }
    .invoke_signed(signers)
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

fn handover_deadline() -> Result<u64, ProgramError> {
    Ok(now()?.saturating_add(HANDOVER_SECONDS))
}

/// The deadline of a delegated match that has not started yet.
fn start_deadline(meta: &Meta) -> Result<u64, ProgramError> {
    let seconds = if meta.queued {
        QUEUED_START_SECONDS
    } else {
        INVITED_START_SECONDS
    };
    Ok(now()?.saturating_add(seconds))
}

fn match_end() -> Result<u64, ProgramError> {
    Ok(now()?.saturating_add(MATCH_SECONDS))
}
