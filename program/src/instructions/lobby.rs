use dice_duel_rules::{Game, Outcome, Phase, Seat};
use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    sysvars::{rent::Rent, Sysvar},
    AccountView, Address, ProgramResult,
};

use super::money::{
    find_vault, house_deposit, refund, require_address, second_wallet, MATCH_COST, MAX_STAKE,
    MIN_STAKE,
};
use super::purse::{require_session, stake as stake_from};
use super::{create_owned, handover_deadline, lobby_deadline, now, require_signer, Error};
use crate::state::{load, store, Meta, MATCH_LEN, MATCH_SEED};

/// Data: match_id u64, stake u64, guest address.
///
/// The guest is who the second seat is kept for: a purse, or a key whose holder signs
/// `join`, which is what an invite link carries. All zeros leaves the seat open.
/// The session signs and the stake comes out of its purse. The house pays the rent
/// of the match account, so a player pays exactly the stake.
pub fn create(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [session, purse, match_account, vault, house, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_session(program_id, purse, session)?;

    let (match_id, rest) = data
        .split_first_chunk::<8>()
        .ok_or(ProgramError::InvalidInstructionData)?;
    let (stake, rest) = rest
        .split_first_chunk::<8>()
        .ok_or(ProgramError::InvalidInstructionData)?;
    let guest: [u8; 32] = rest
        .try_into()
        .map_err(|_| ProgramError::InvalidInstructionData)?;

    let stake = u64::from_le_bytes(*stake);
    if !(MIN_STAKE..=MAX_STAKE).contains(&stake) {
        return Err(Error::BadStake.into());
    }

    let (address, bump) = Address::find_program_address(
        &[MATCH_SEED, purse.address().as_ref(), match_id],
        program_id,
    );
    require_address(match_account, &address)?;
    require_address(vault, &find_vault(&address, program_id).0)?;

    let rent = Rent::get()?.try_minimum_balance(MATCH_LEN)?;
    let missing = rent.saturating_sub(match_account.lamports());
    if missing > 0 {
        house_deposit(program_id, house, match_account, missing)?;
    }
    let bump_seed = [bump];
    let seeds = [
        Seed::from(MATCH_SEED),
        Seed::from(purse.address().as_ref()),
        Seed::from(match_id),
        Seed::from(&bump_seed),
    ];
    create_owned(
        program_id,
        match_account,
        MATCH_LEN,
        &[Signer::from(&seeds)],
    )?;

    let meta = Meta {
        queued: false,
        settled: false,
        bump,
        match_id: u64::from_le_bytes(*match_id),
        stake,
        deadline: lobby_deadline()?,
        ends_at: 0,
        nonce: 0,
        wallets: [*purse.address(), Address::default()],
        // Until someone sits there, the second session names the guest.
        sessions: [*session.address(), Address::new_from_array(guest)],
    };
    store(match_account, &Game::default(), &meta)?;

    stake_from(purse, vault, stake, MATCH_COST)
}

/// Data: the stake the player agreed to, u64. A creator could otherwise swap the match
/// for one at another stake just before.
///
/// Accounts: session, purse, match, vault, and the guest key as a signer when the seat is
/// kept for one.
pub fn join(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [session, purse, match_account, vault, guest @ ..] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    let agreed: [u8; 8] = data
        .try_into()
        .map_err(|_| ProgramError::InvalidInstructionData)?;
    require_session(program_id, purse, session)?;
    let (game, mut meta) = load(program_id, match_account)?;

    if game.phase != Phase::Lobby || meta.has_both_players() {
        return Err(Error::WrongPhase.into());
    }
    if u64::from_le_bytes(agreed) != meta.stake {
        return Err(Error::OtherStake.into());
    }
    if !may_sit(meta.guest(), purse, guest) {
        return Err(Error::SeatKept.into());
    }
    require_address(vault, &find_vault(match_account.address(), program_id).0)?;

    meta.wallets[Seat::B as usize] = *purse.address();
    meta.sessions[Seat::B as usize] = *session.address();
    meta.deadline = handover_deadline()?;
    store(match_account, &game, &meta)?;

    stake_from(purse, vault, meta.stake, MATCH_COST)
}

/// Whether the second seat is open, kept for this purse, or for a key that signed.
fn may_sit(kept_for: Option<&Address>, purse: &AccountView, signers: &[AccountView]) -> bool {
    let Some(guest) = kept_for else {
        return true;
    };
    purse.address() == guest
        || signers
            .iter()
            .any(|account| account.is_signer() && account.address() == guest)
}

/// Refunds a match still in the lobby on Solana. The creator may cancel, and anyone
/// may once the deadline passes, so idle matches cannot lock money. A joiner may not
/// before that: joining and cancelling at once would throw waiting players out for free.
pub fn cancel(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [signer, match_account, vault, wallet_a, wallet_b, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(signer)?;

    let (mut game, mut meta) = load(program_id, match_account)?;
    if game.phase != Phase::Lobby {
        return Err(Error::WrongPhase.into());
    }
    if !meta.controls(Seat::A, signer.address()) && now()? <= meta.deadline {
        return Err(Error::NotYourMove.into());
    }

    // With nobody to split with, the whole vault is the creator's own stake.
    let outcome = if meta.has_both_players() {
        Outcome::Draw
    } else {
        Outcome::WinA
    };
    require_address(wallet_a, meta.creator())?;
    require_address(wallet_b, &second_wallet(&meta))?;

    game.finish(outcome);
    meta.settled = true;
    store(match_account, &game, &meta)?;

    refund(
        program_id,
        match_account,
        vault,
        wallet_a,
        wallet_b,
        outcome,
    )
}
