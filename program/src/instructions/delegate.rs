//! Hands a match to the delegation program with the house as rent payer. What that
//! program returns at undelegation then goes to the house, and only the program can
//! ask it for the match back. The SDK builder signs for one PDA only.

use ephemeral_rollups_pinocchio::{
    consts::{BUFFER, DELEGATION_PROGRAM_ID},
    types::{DelegateAccountArgs, MAX_DELEGATE_ACCOUNT_ARGS_SIZE},
    utils::close_pda_acc,
};
use pinocchio::{
    cpi::{invoke_signed, Seed, Signer},
    instruction::{InstructionAccount, InstructionView},
    AccountView, Address, ProgramResult,
};
use pinocchio_system::instructions::Assign;

use super::money::{require_address, require_house};
use super::{create_owned, MatchSigner};
use crate::state::{Meta, HOUSE_SEED, MATCH_LEN, MATCH_SEED};

/// The delegation program's `Delegate`.
const DELEGATE: u64 = 0;
const TAG_LEN: usize = 8;

/// Accounts: house, match, this program, buffer, delegation record, delegation
/// metadata, system program.
pub(super) fn delegate_as_house(
    program_id: &Address,
    accounts: [&AccountView; 7],
    meta: &Meta,
    validator: &Address,
) -> ProgramResult {
    let [house, match_account, owner_program, buffer, record, metadata, system_program] = accounts;
    let house_bump = require_house(program_id, house)?;
    let (address, bump) =
        Address::find_program_address(&[BUFFER, match_account.address().as_ref()], program_id);
    require_address(buffer, &address)?;

    let buffer_bump = [bump];
    let buffer_seeds = [
        Seed::from(BUFFER),
        Seed::from(match_account.address().as_ref()),
        Seed::from(&buffer_bump),
    ];
    let house_seeds = [Seed::from(HOUSE_SEED), Seed::from(&house_bump)];
    let signer = MatchSigner::of(meta);
    let match_seeds = signer.seeds();

    // The delegation program takes the data back from a buffer of the owner
    // program, and the account itself has to arrive empty.
    create_owned(
        program_id,
        buffer,
        MATCH_LEN,
        &[Signer::from(&buffer_seeds)],
    )?;
    {
        let mut data = match_account.try_borrow_mut()?;
        buffer.try_borrow_mut()?.copy_from_slice(&data);
        data.fill(0);
    }
    // SAFETY: this program owns the account, its data is zeroed, and nothing
    // holds a reference to its owner.
    unsafe { match_account.assign(&pinocchio_system::ID) };
    Assign {
        account: match_account,
        owner: &DELEGATION_PROGRAM_ID,
    }
    .invoke_signed(&[Signer::from(&match_seeds)])?;

    let match_id = meta.match_id.to_le_bytes();
    let args = DelegateAccountArgs {
        commit_frequency_ms: 0,
        seeds: &[MATCH_SEED, meta.creator().as_ref(), &match_id],
        validator: Some(*validator),
    };
    let mut data = [0_u8; TAG_LEN + MAX_DELEGATE_ACCOUNT_ARGS_SIZE];
    data[..TAG_LEN].copy_from_slice(&DELEGATE.to_le_bytes());
    let len = TAG_LEN + args.try_to_slice(&mut data[TAG_LEN..])?.len();

    let instruction = InstructionView {
        program_id: &DELEGATION_PROGRAM_ID,
        accounts: &[
            InstructionAccount::writable_signer(house.address()),
            InstructionAccount::writable_signer(match_account.address()),
            InstructionAccount::readonly(owner_program.address()),
            InstructionAccount::writable(buffer.address()),
            InstructionAccount::writable(record.address()),
            InstructionAccount::writable(metadata.address()),
            InstructionAccount::readonly(system_program.address()),
        ],
        data: &data[..len],
    };
    invoke_signed(
        &instruction,
        &[
            house,
            match_account,
            owner_program,
            buffer,
            record,
            metadata,
            system_program,
        ],
        &[Signer::from(&house_seeds), Signer::from(&match_seeds)],
    )?;

    close_pda_acc(house, buffer)
}
