//! Takes a match back from a rollup validator that stopped answering. What
//! happened only on the rollup is lost, so the match is a draw unless Solana
//! already holds a result. Neither instruction takes a signer: the match and the
//! clock decide everything, and the money only goes to the recorded players.

use dice_duel_rules::{Outcome, Phase};
use ephemeral_rollups_pinocchio::consts::DELEGATION_PROGRAM_ID;
use pinocchio::{
    cpi::{invoke_signed, Seed, Signer},
    error::ProgramError,
    instruction::{InstructionAccount, InstructionView},
    AccountView, Address, ProgramResult,
};

use super::money::{pay_played, refund, require_address, require_house, second_wallet};
use super::{now, Error, MatchSigner};
use crate::state::{load_delegated, store, HOUSE_SEED, MATCH_LEN};

/// How long after its end a match waits for its validator before a rescue.
const RESCUE_MARGIN_SECONDS: u64 = 30 * 60;

/// The delegation program's `RequestUndelegation`.
const REQUEST_UNDELEGATION: u64 = 26;
/// The delegation program's `UndelegateWithRollbackAfterTimeout`.
const ROLLBACK_AFTER_TIMEOUT: u64 = 27;

/// Asks the validator to return the match. If it does not within the delegation
/// program's timeout, `rescue` takes it. The house pays the rent of the request
/// and gets it back.
///
/// Accounts: match, this program, house, undelegation request, delegation record,
/// delegation metadata, system program, delegation program.
pub fn request_rescue(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [match_account, this_program, house, request, record, metadata, system_program, _delegation_program] =
        accounts
    else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_address(this_program, program_id)?;
    let house_bump = require_house(program_id, house)?;

    let (_game, meta) = load_delegated(match_account)?;
    if meta.ends_at == 0 {
        return Err(Error::WrongPhase.into());
    }
    if now()? <= meta.ends_at.saturating_add(RESCUE_MARGIN_SECONDS) {
        return Err(Error::TooEarly.into());
    }

    let house_seeds = [Seed::from(HOUSE_SEED), Seed::from(&house_bump)];
    let signer = MatchSigner::of(&meta);
    let match_seeds = signer.seeds();
    let instruction = InstructionView {
        program_id: &DELEGATION_PROGRAM_ID,
        accounts: &[
            InstructionAccount::writable_signer(house.address()),
            InstructionAccount::readonly_signer(match_account.address()),
            InstructionAccount::readonly(this_program.address()),
            InstructionAccount::writable(request.address()),
            InstructionAccount::readonly(record.address()),
            InstructionAccount::writable(metadata.address()),
            InstructionAccount::readonly(system_program.address()),
        ],
        data: &REQUEST_UNDELEGATION.to_le_bytes(),
    };

    invoke_signed(
        &instruction,
        &[
            house,
            match_account,
            this_program,
            request,
            record,
            metadata,
            system_program,
        ],
        &[Signer::from(&house_seeds), Signer::from(&match_seeds)],
    )
}

/// Rolls the match back to what Solana holds and pays it out. The rollback empties
/// the account, so the data is read before it and written after it, all here.
///
/// Accounts: those of `request_rescue`, then commit state, commit record, commit
/// reimbursement, vault, wallet a, wallet b, treasury. The reimbursement is the identity in
/// the commit record if there is one, and any writable account if not.
pub fn rescue(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [match_account, this_program, house, request, record, metadata, _system_program, _delegation_program, commit_state, commit_record, reimbursement, vault, wallet_a, wallet_b, treasury] =
        accounts
    else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_address(this_program, program_id)?;
    require_house(program_id, house)?;

    let (mut game, mut meta) = load_delegated(match_account)?;
    require_address(wallet_a, meta.creator())?;
    require_address(wallet_b, &second_wallet(&meta))?;

    let signer = MatchSigner::of(&meta);
    let match_seeds = signer.seeds();
    let instruction = InstructionView {
        program_id: &DELEGATION_PROGRAM_ID,
        accounts: &[
            InstructionAccount::writable_signer(match_account.address()),
            InstructionAccount::readonly(this_program.address()),
            InstructionAccount::writable(request.address()),
            InstructionAccount::writable(record.address()),
            InstructionAccount::writable(metadata.address()),
            InstructionAccount::writable(house.address()),
            InstructionAccount::writable(commit_state.address()),
            InstructionAccount::writable(commit_record.address()),
            InstructionAccount::writable(reimbursement.address()),
        ],
        data: &ROLLBACK_AFTER_TIMEOUT.to_le_bytes(),
    };
    invoke_signed(
        &instruction,
        &[
            match_account,
            this_program,
            request,
            record,
            metadata,
            house,
            commit_state,
            commit_record,
            reimbursement,
        ],
        &[Signer::from(&match_seeds)],
    )?;

    // A match the validator had already finished was played, so it pays as played. Any
    // other is voided and refunded, match costs included.
    let played = game.phase == Phase::Finished;
    if !played {
        game.finish(Outcome::Draw);
    }
    meta.settled = true;
    match_account.resize(MATCH_LEN)?;
    store(match_account, &game, &meta)?;

    if !played {
        return refund(program_id, match_account, vault, wallet_a, wallet_b, game.outcome);
    }
    pay_played(
        program_id,
        match_account,
        vault,
        [wallet_a, wallet_b],
        house,
        treasury,
        game.outcome,
        meta.stake,
    )
}
