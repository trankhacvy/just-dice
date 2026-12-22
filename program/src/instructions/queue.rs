//! The queue: one account per stake that names the match waiting for a stranger.
//! Nobody's money moves here, so a stale or wrong entry can only cost a client a retry.

use dice_duel_rules::{Game, Phase, Seat};
use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    sysvars::{rent::Rent, Sysvar},
    AccountView, Address, ProgramResult,
};

use super::money::{house_deposit, require_address};
use super::{create_owned, lobby_deadline, now, require_signer, Error};
use crate::state::{load, store, Meta, QUEUE_SEED};

/// The stakes that get a queue. The house pays the rent of each one, so the list is closed.
const STAKE_TIERS: [u64; 2] = [50_000_000, 100_000_000];
/// An entry this old names a player who is probably gone.
const STALE_SECONDS: u64 = 120;
const ADDRESS_LEN: usize = 32;
/// The waiting match, then when it was last queued (unix seconds, u64).
const QUEUE_LEN: usize = ADDRESS_LEN + 8;

/// Whether a match still waits for an opponent, and for anyone: a kept seat is no use in
/// the queue.
fn is_waiting(game: &Game, meta: &Meta) -> bool {
    game.phase == Phase::Lobby
        && !meta.has_both_players()
        && meta.guest().is_none()
        && !meta.settled
}

/// A match the queue names may be closed, joined, cancelled or delegated by now. Its
/// creator may also have made another one at the same address, at another stake.
fn waits_at(program_id: &Address, account: &AccountView, stake: u64) -> bool {
    match load(program_id, account) {
        Ok((game, meta)) => meta.queued && meta.stake == stake && is_waiting(&game, &meta),
        Err(_) => false,
    }
}

/// Accounts: session, match, queue, queued match, house, system program.
///
/// The creator's session puts its match in the queue of its stake, or refreshes
/// its own entry. The queued match is the one the entry names now, or this match
/// when the queue is empty. Another entry is replaced only when it is stale or its
/// match no longer waits.
pub fn enqueue(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [session, match_account, queue, queued, house, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(session)?;

    let (game, mut meta) = load(program_id, match_account)?;
    if session.address() != &meta.sessions[Seat::A as usize] {
        return Err(Error::NotYourMove.into());
    }
    if !is_waiting(&game, &meta) {
        return Err(Error::WrongPhase.into());
    }
    let now = now()?;
    if now > meta.deadline {
        return Err(Error::TooLate.into());
    }
    if !STAKE_TIERS.contains(&meta.stake) {
        return Err(Error::BadStake.into());
    }

    let stake = meta.stake.to_le_bytes();
    let (address, bump) = Address::find_program_address(&[QUEUE_SEED, &stake], program_id);
    require_address(queue, &address)?;
    if !queue.owned_by(program_id) {
        open_queue(program_id, house, queue, &stake, bump)?;
    }

    let (head, at) = read_entry(queue)?;
    let this = *match_account.address();
    let head = if head == Address::default() {
        this
    } else {
        head
    };
    require_address(queued, &head)?;

    let stale = now > at.saturating_add(STALE_SECONDS);
    if head != this && !stale && waits_at(program_id, queued, meta.stake) {
        return Err(Error::QueueTaken.into());
    }
    write_entry(queue, &this, now)?;

    // A player who keeps refreshing keeps waiting, and an abandoned match expires.
    meta.queued = true;
    meta.deadline = lobby_deadline()?;
    store(match_account, &game, &meta)
}

/// The house pays the rent, even when someone sent lamports ahead.
fn open_queue(
    program_id: &Address,
    house: &AccountView,
    queue: &AccountView,
    stake: &[u8; 8],
    bump: u8,
) -> ProgramResult {
    let rent = Rent::get()?.try_minimum_balance(QUEUE_LEN)?;
    let missing = rent.saturating_sub(queue.lamports());
    if missing > 0 {
        house_deposit(program_id, house, queue, missing)?;
    }

    let bump = [bump];
    let seeds = [Seed::from(QUEUE_SEED), Seed::from(stake), Seed::from(&bump)];
    create_owned(program_id, queue, QUEUE_LEN, &[Signer::from(&seeds)])
}

/// The match address, which is all zeros while the queue is empty, and its time.
fn read_entry(queue: &AccountView) -> Result<(Address, u64), ProgramError> {
    let data = queue.try_borrow()?;
    let (head, at) = data
        .split_first_chunk::<ADDRESS_LEN>()
        .ok_or(ProgramError::InvalidAccountData)?;
    let at: [u8; 8] = at
        .try_into()
        .map_err(|_| ProgramError::InvalidAccountData)?;

    Ok((Address::new_from_array(*head), u64::from_le_bytes(at)))
}

fn write_entry(queue: &AccountView, game: &Address, now: u64) -> ProgramResult {
    let mut data = queue.try_borrow_mut()?;
    let (head, at) = data
        .split_first_chunk_mut::<ADDRESS_LEN>()
        .ok_or(ProgramError::InvalidAccountData)?;
    head.copy_from_slice(game.as_ref());
    at.copy_from_slice(&now.to_le_bytes());
    Ok(())
}
