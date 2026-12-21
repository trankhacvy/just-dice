//! The treasury: where the fee of each win collects. A system account owned by a PDA
//! of this program, so it needs no state. Only the treasury authority takes money out.

use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    sysvars::{rent::Rent, Sysvar},
    AccountView, Address, ProgramResult,
};
use pinocchio_system::instructions::Transfer;

use super::money::{find_treasury, require_address, TREASURY_AUTHORITY, TREASURY_SEED};
use super::{require_signer, Error};

/// Pays fees out, never below what keeps the treasury alive. Data: lamports u64.
pub fn withdraw_fees(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [authority, treasury, destination, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(authority)?;
    if authority.address() != &TREASURY_AUTHORITY {
        return Err(Error::NotYourMove.into());
    }
    let (address, bump) = find_treasury(program_id);
    require_address(treasury, &address)?;

    let lamports = u64::from_le_bytes(
        data.try_into()
            .map_err(|_| ProgramError::InvalidInstructionData)?,
    );
    let keep = Rent::get()?.try_minimum_balance(0)?;
    if lamports > treasury.lamports().saturating_sub(keep) {
        return Err(ProgramError::InsufficientFunds);
    }

    let bump = [bump];
    let seeds = [Seed::from(TREASURY_SEED), Seed::from(&bump)];
    Transfer {
        from: treasury,
        to: destination,
        lamports,
    }
    .invoke_signed(&[Signer::from(&seeds)])
}
