//! Moving the match to the rollup and back.

use dice_duel_rules::Phase;
use ephemeral_rollups_pinocchio::{
    instruction::undelegate, intent_bundle::MagicIntentBundleBuilder,
};
use pinocchio::{error::ProgramError, AccountView, Address, ProgramResult};

use super::delegate::delegate_as_house;
use super::money::require_address;
use super::{is_player, match_end, now, require_signer, start_deadline, Error};
use crate::state::{load, store};

const INTENT_BUNDLE_SIZE: usize = 512;

/// The rollup executes the match, so a player must not be able to choose who runs it.
const VALIDATORS: &[Address] = &[
    // Devnet, Asia.
    Address::from_str_const("MAS1Dt9qreoRMQ14YQuhg8UTZMMzDdKhmkZMECCzk57"),
    // Local test validator. Its secret key is public, so only test builds take it.
    #[cfg(feature = "test-validator")]
    Address::from_str_const("mAGicPQYBMvcYveUZA5F5UNNwyHvfYh5xkLS2Fr1mev"),
];

pub fn delegate(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [payer, match_account, owner_program, buffer, record, metadata, system_program, _delegation_program, validator, house] =
        accounts
    else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(payer)?;
    require_address(owner_program, program_id)?;

    let (game, mut meta) = load(program_id, match_account)?;
    if !is_player(&meta, payer.address()) {
        return Err(Error::NotYourMove.into());
    }
    // A match that has an end was delegated once already.
    if game.phase != Phase::Lobby || !meta.has_both_players() || meta.ends_at != 0 {
        return Err(Error::WrongPhase.into());
    }
    // Else a joiner could hold the match until its creator has left, and win on the timer.
    if now()? > meta.deadline {
        return Err(Error::TooLate.into());
    }
    if !VALIDATORS.contains(validator.address()) {
        return Err(Error::UnknownValidator.into());
    }

    meta.deadline = start_deadline(&meta)?;
    meta.ends_at = match_end()?;
    store(match_account, &game, &meta)?;

    delegate_as_house(
        program_id,
        [
            house,
            match_account,
            owner_program,
            buffer,
            record,
            metadata,
            system_program,
        ],
        &meta,
        validator.address(),
    )
}

/// Commits a finished match to Solana, where it can be settled.
pub fn close(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [signer, match_account, magic_context, magic_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(signer)?;

    let (game, _meta) = load(program_id, match_account)?;
    if game.phase != Phase::Finished {
        return Err(Error::WrongPhase.into());
    }

    let mut data = [0_u8; INTENT_BUNDLE_SIZE];
    MagicIntentBundleBuilder::new(*signer, *magic_context, *magic_program)
        .commit_and_undelegate(&[*match_account])
        .build_and_invoke(&mut data)
}

pub fn callback_undelegate(
    program_id: &Address,
    accounts: &[AccountView],
    data: &[u8],
) -> ProgramResult {
    let [delegated, buffer, payer, _system_program, ..] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };

    undelegate(delegated, program_id, buffer, payer, data)
}
