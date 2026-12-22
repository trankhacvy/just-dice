//! The game wallet: one account per owner, holding the SOL they play with. The
//! owner fills and empties it. A session key may only move it into match vaults,
//! so a player approves once and then plays without prompts. The owner also signs
//! when the session expires and how much it may stake in total, so a stolen key
//! is worth only that budget, for that long.
//!
//! A match records the purse as the player, so every payout and refund returns here.

use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    sysvars::{rent::Rent, Sysvar},
    AccountView, Address, ProgramResult,
};

use super::money::require_address;
use super::{create_owned, now, require_signer, Error};

pub const PURSE_SEED: &[u8] = b"purse";
const KEY_LEN: usize = 32;
/// The session key, when it expires (unix seconds) and what it may still stake.
const EXPIRES_AT: usize = KEY_LEN;
const BUDGET: usize = EXPIRES_AT + 8;
const PURSE_LEN: usize = BUDGET + 8;

/// Creates the purse if needed and sets which key may stake from it. Money is
/// added with an ordinary transfer. Data: session key, expires_at u64, budget u64.
/// Every call replaces all three, so the owner renews a session by funding again.
pub fn fund(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [owner, purse, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(owner)?;
    if data.len() != PURSE_LEN {
        return Err(ProgramError::InvalidInstructionData);
    }
    let (address, bump) = find_purse(owner.address(), program_id);
    require_address(purse, &address)?;

    if !purse.owned_by(program_id) {
        let rent = Rent::get()?.try_minimum_balance(PURSE_LEN)?;
        let missing = rent.saturating_sub(purse.lamports());
        if missing > 0 {
            super::money::deposit(owner, purse, missing)?;
        }
        let bump = [bump];
        let seeds = [
            Seed::from(PURSE_SEED),
            Seed::from(owner.address().as_ref()),
            Seed::from(&bump),
        ];
        create_owned(program_id, purse, PURSE_LEN, &[Signer::from(&seeds)])?;
    }

    // A purse made before sessions had limits holds only the key.
    if purse.data_len() != PURSE_LEN {
        let rent = Rent::get()?.try_minimum_balance(PURSE_LEN)?;
        let missing = rent.saturating_sub(purse.lamports());
        if missing > 0 {
            super::money::deposit(owner, purse, missing)?;
        }
        purse.resize(PURSE_LEN)?;
    }

    purse.try_borrow_mut()?.copy_from_slice(data);
    Ok(())
}

/// Only the owner can take money out. Data: lamports u64.
pub fn withdraw(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [owner, purse] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(owner)?;
    let lamports: [u8; 8] = data
        .try_into()
        .map_err(|_| ProgramError::InvalidInstructionData)?;
    require_address(purse, &find_purse(owner.address(), program_id).0)?;

    debit(purse, owner, u64::from_le_bytes(lamports))
}

fn find_purse(owner: &Address, program_id: &Address) -> (Address, u8) {
    Address::find_program_address(&[PURSE_SEED, owner.as_ref()], program_id)
}

/// Checks that `session` may stake from this purse.
pub fn require_session(
    program_id: &Address,
    purse: &AccountView,
    session: &AccountView,
) -> ProgramResult {
    require_signer(session)?;
    // Purses are the only accounts of this size that the program owns.
    if !purse.owned_by(program_id) || purse.data_len() != PURSE_LEN {
        return Err(ProgramError::InvalidAccountOwner);
    }
    let held = purse.try_borrow()?;
    if held[..KEY_LEN] != *session.address().as_ref() {
        return Err(Error::NotYourMove.into());
    }
    if now()? > read_u64(&held, EXPIRES_AT) {
        return Err(Error::SessionExpired.into());
    }
    Ok(())
}

fn read_u64(data: &[u8], at: usize) -> u64 {
    u64::from_le_bytes(data[at..at + 8].try_into().unwrap())
}

/// Moves a stake out of the purse and lowers what the session may still stake.
/// Only a session key stakes, so only this path spends the budget.
pub fn stake(
    purse: &AccountView,
    vault: &AccountView,
    lamports: u64,
    match_cost: u64,
) -> ProgramResult {
    let left = read_u64(&purse.try_borrow()?, BUDGET);
    let Some(left) = left.checked_sub(lamports) else {
        return Err(Error::OverBudget.into());
    };
    purse.try_borrow_mut()?[BUDGET..BUDGET + 8].copy_from_slice(&left.to_le_bytes());

    debit(purse, vault, lamports + match_cost)
}

/// Moves lamports out of a purse, never below its rent. Call it after every CPI:
/// the runtime rejects a CPI between the two halves of a direct transfer.
pub fn debit(purse: &AccountView, to: &AccountView, lamports: u64) -> ProgramResult {
    let rent = Rent::get()?.try_minimum_balance(PURSE_LEN)?;
    if lamports > purse.lamports().saturating_sub(rent) {
        return Err(ProgramError::InsufficientFunds);
    }

    purse.set_lamports(purse.lamports() - lamports);
    to.set_lamports(to.lamports() + lamports);
    Ok(())
}
