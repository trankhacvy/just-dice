//! Stakes sit in a per-match vault that is never delegated.

use dice_duel_rules::{Outcome, Phase};
use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    AccountView, Address, ProgramResult,
};
use ephemeral_rollups_pinocchio::utils::close_pda_acc;
use pinocchio_system::instructions::Transfer;

use super::Error;
use crate::state::{load, store, Meta, HOUSE_SEED, VAULT_SEED};

pub const MIN_STAKE: u64 = 10_000_000;
pub const MAX_STAKE: u64 = 100_000_000;

pub fn find_vault(match_account: &Address, program_id: &Address) -> (Address, u8) {
    Address::find_program_address(&[VAULT_SEED, match_account.as_ref()], program_id)
}

pub fn find_house(program_id: &Address) -> (Address, u8) {
    Address::find_program_address(&[HOUSE_SEED], program_id)
}

pub fn require_address(account: &AccountView, expected: &Address) -> ProgramResult {
    if account.address() != expected {
        return Err(ProgramError::InvalidSeeds);
    }
    Ok(())
}

/// Checks the house account and returns the bump it signs with.
pub fn require_house(program_id: &Address, house: &AccountView) -> Result<[u8; 1], ProgramError> {
    let (address, bump) = find_house(program_id);
    require_address(house, &address)?;
    Ok([bump])
}

pub fn deposit(from: &AccountView, to: &AccountView, lamports: u64) -> ProgramResult {
    Transfer { from, to, lamports }.invoke()
}

pub fn house_deposit(
    program_id: &Address,
    house: &AccountView,
    vault: &AccountView,
    lamports: u64,
) -> ProgramResult {
    let bump = require_house(program_id, house)?;
    let seeds = [Seed::from(HOUSE_SEED), Seed::from(&bump)];
    Transfer {
        from: house,
        to: vault,
        lamports,
    }
    .invoke_signed(&[Signer::from(&seeds)])
}

/// Who receives seat B's share: the creator while nobody has joined.
pub fn second_wallet(meta: &Meta) -> Address {
    if meta.has_both_players() {
        meta.wallets[1]
    } else {
        *meta.creator()
    }
}

/// Pays both sides of the vault out according to the outcome.
pub fn pay_out(
    program_id: &Address,
    match_account: &AccountView,
    vault: &AccountView,
    a: &AccountView,
    b: &AccountView,
    outcome: Outcome,
) -> ProgramResult {
    let (address, bump) = find_vault(match_account.address(), program_id);
    require_address(vault, &address)?;

    let total = vault.lamports();
    let shares = match outcome {
        Outcome::WinA => [total, 0],
        Outcome::WinB => [0, total],
        Outcome::Draw => [total - total / 2, total / 2],
        Outcome::Undecided => return Err(Error::WrongPhase.into()),
    };

    let bump = [bump];
    let seeds = [
        Seed::from(VAULT_SEED),
        Seed::from(match_account.address().as_ref()),
        Seed::from(&bump),
    ];
    for (to, lamports) in [a, b].into_iter().zip(shares) {
        if lamports == 0 {
            continue;
        }
        Transfer {
            from: vault,
            to,
            lamports,
        }
        .invoke_signed(&[Signer::from(&seeds)])?;
    }

    Ok(())
}

/// Anyone may call: the money only goes to the recorded players.
/// Closes a settled match and returns its rent to the house, which paid it. Nobody
/// signs: the money can only go to the house, and only once the match is paid.
pub fn close_match(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [match_account, house] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_house(program_id, house)?;

    // A match still delegated is owned by the delegation program, so it fails here.
    let (_, meta) = load(program_id, match_account)?;
    if !meta.settled {
        return Err(Error::WrongPhase.into());
    }

    close_pda_acc(house, match_account)
}

pub fn settle(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    // As a Magic Action, the delegation program appends accounts of its own.
    let [match_account, vault, wallet_a, wallet_b, _system_program, ..] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };

    // Fails while delegated: the delegation program owns the account then.
    let (game, mut meta) = load(program_id, match_account)?;

    if game.phase != Phase::Finished {
        return Err(Error::WrongPhase.into());
    }
    if meta.settled {
        return Err(Error::AlreadySettled.into());
    }

    require_address(wallet_a, meta.creator())?;
    require_address(wallet_b, &second_wallet(&meta))?;

    meta.settled = true;
    store(match_account, &game, &meta)?;

    pay_out(
        program_id,
        match_account,
        vault,
        wallet_a,
        wallet_b,
        game.outcome,
    )
}
