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

/// Covers the rollup session, which the house fronts. Each player pays it with the stake.
pub const MATCH_COST: u64 = 1_500_000;
/// The share of a pot that a win pays to the treasury, in basis points.
pub const FEE_BPS: u64 = 500;
const BPS: u64 = 10_000;
/// The lowest stake, so that the match cost stays a small part of it.
pub const MIN_STAKE: u64 = 50_000_000;
pub const MAX_STAKE: u64 = 100_000_000;

pub fn find_vault(match_account: &Address, program_id: &Address) -> (Address, u8) {
    Address::find_program_address(&[VAULT_SEED, match_account.as_ref()], program_id)
}

pub const TREASURY_SEED: &[u8] = b"treasury";
/// Who may take fees out. A multisig on mainnet.
#[cfg(not(feature = "test-validator"))]
pub const TREASURY_AUTHORITY: Address =
    Address::from_str_const("6BuF3uoKaEyfpZhMqGkCET2JtnaPYf7PWmR47RkqNNA7");
/// A test build has a key the tests hold, like the local test validator.
#[cfg(feature = "test-validator")]
pub const TREASURY_AUTHORITY: Address = Address::from_str_const("GmaDrppBC7P5ARKV8g3djiwP89vz1jLK23V2GBjuAEGB");

pub fn find_treasury(program_id: &Address) -> (Address, u8) {
    Address::find_program_address(&[TREASURY_SEED], program_id)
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

/// Gives the vault back as it was put in: a refund, with no fee. The whole vault is
/// split by the outcome, so a lone creator gets all of it.
pub fn refund(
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

/// Pays a match that was played. A win pays the pot minus the fee to the winner and the
/// fee to the treasury, a draw gives the stakes back, and whatever else the vault holds
/// (both match costs, or a stray transfer) goes to the house.
#[allow(clippy::too_many_arguments)]
pub fn pay_played(
    program_id: &Address,
    match_account: &AccountView,
    vault: &AccountView,
    wallets: [&AccountView; 2],
    house: &AccountView,
    treasury: &AccountView,
    outcome: Outcome,
    stake: u64,
) -> ProgramResult {
    let (address, bump) = find_vault(match_account.address(), program_id);
    require_address(vault, &address)?;
    require_house(program_id, house)?;
    require_address(treasury, &find_treasury(program_id).0)?;

    let pot = stake * 2;
    let rest = vault
        .lamports()
        .checked_sub(pot)
        .ok_or(ProgramError::InsufficientFunds)?;
    let fee = pot * FEE_BPS / BPS;
    let shares = match outcome {
        Outcome::WinA => [pot - fee, 0],
        Outcome::WinB => [0, pot - fee],
        Outcome::Draw => [stake, stake],
        Outcome::Undecided => return Err(Error::WrongPhase.into()),
    };
    let fee = if outcome == Outcome::Draw { 0 } else { fee };

    let bump = [bump];
    let seeds = [
        Seed::from(VAULT_SEED),
        Seed::from(match_account.address().as_ref()),
        Seed::from(&bump),
    ];
    let payments = [
        (wallets[0], shares[0]),
        (wallets[1], shares[1]),
        (treasury, fee),
        (house, rest),
    ];
    for (to, lamports) in payments {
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

/// Anyone may call: the money only goes to the recorded players, the treasury and the house.
pub fn settle(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    // As a Magic Action, the delegation program appends accounts of its own.
    let [match_account, vault, wallet_a, wallet_b, _system_program, house, treasury, ..] = accounts else {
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
