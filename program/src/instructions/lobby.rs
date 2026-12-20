use dice_duel_rules::{Game, Outcome, Phase, Seat};
use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    sysvars::{rent::Rent, Sysvar},
    AccountView, Address, ProgramResult,
};
use pinocchio_system::instructions::{Allocate, Assign};

use super::money::{
    deposit, find_vault, house_deposit, pay_out, require_address, second_wallet, MAX_STAKE,
    MIN_STAKE,
};
use super::{is_player, lobby_deadline, now, require_signer, Error};
use crate::state::{load, store, Meta, MATCH_LEN, MATCH_SEED};

/// Creates the match account even if someone sent it lamports first. Fails on an
/// account that already exists, so a match cannot be reset.
fn create_owned(
    program_id: &Address,
    payer: &AccountView,
    account: &AccountView,
    signers: &[Signer],
) -> ProgramResult {
    let rent = Rent::get()?.try_minimum_balance(MATCH_LEN)?;
    let missing = rent.saturating_sub(account.lamports());

    if missing > 0 {
        deposit(payer, account, missing)?;
    }
    // `Allocate` refuses an account that holds data or has another owner.
    Allocate {
        account,
        space: MATCH_LEN as u64,
    }
    .invoke_signed(signers)?;
    Assign {
        account,
        owner: program_id,
    }
    .invoke_signed(signers)
}

/// Data: match_id u64, stake u64, session key, vs_bot u8.
pub fn create(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [creator, match_account, vault, house, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(creator)?;

    let (match_id, rest) = data
        .split_first_chunk::<8>()
        .ok_or(ProgramError::InvalidInstructionData)?;
    let (stake, rest) = rest
        .split_first_chunk::<8>()
        .ok_or(ProgramError::InvalidInstructionData)?;
    let (session, rest) = rest
        .split_first_chunk::<32>()
        .ok_or(ProgramError::InvalidInstructionData)?;
    let &[vs_bot] = rest else {
        return Err(ProgramError::InvalidInstructionData);
    };

    let stake = u64::from_le_bytes(*stake);
    if !(MIN_STAKE..=MAX_STAKE).contains(&stake) {
        return Err(Error::BadStake.into());
    }

    let (address, bump) = Address::find_program_address(
        &[MATCH_SEED, creator.address().as_ref(), match_id],
        program_id,
    );
    require_address(match_account, &address)?;
    require_address(vault, &find_vault(&address, program_id).0)?;

    let bump_seed = [bump];
    let seeds = [
        Seed::from(MATCH_SEED),
        Seed::from(creator.address().as_ref()),
        Seed::from(match_id),
        Seed::from(&bump_seed),
    ];
    create_owned(program_id, creator, match_account, &[Signer::from(&seeds)])?;

    deposit(creator, vault, stake)?;
    if vs_bot != 0 {
        house_deposit(program_id, house, vault, stake)?;
    }

    let meta = Meta {
        vs_bot: vs_bot != 0,
        settled: false,
        bump,
        match_id: u64::from_le_bytes(*match_id),
        stake,
        deadline: lobby_deadline()?,
        nonce: 0,
        wallets: [*creator.address(), Address::default()],
        sessions: [Address::new_from_array(*session), Address::default()],
    };
    store(match_account, &Game::default(), &meta)
}

/// Data: session key.
pub fn join(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [joiner, match_account, vault, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(joiner)?;

    let session: [u8; 32] = data
        .try_into()
        .map_err(|_| ProgramError::InvalidInstructionData)?;
    let (game, mut meta) = load(program_id, match_account)?;

    if game.phase != Phase::Lobby || meta.has_both_players() {
        return Err(Error::WrongPhase.into());
    }
    require_address(vault, &find_vault(match_account.address(), program_id).0)?;

    meta.wallets[Seat::B as usize] = *joiner.address();
    meta.sessions[Seat::B as usize] = Address::new_from_array(session);
    meta.deadline = lobby_deadline()?;
    store(match_account, &game, &meta)?;

    deposit(joiner, vault, meta.stake)
}

/// Refunds a match still in the lobby on Solana. Either player may cancel, and
/// anyone may once the deadline passes, so idle matches cannot lock money.
pub fn cancel(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [signer, match_account, vault, wallet_a, wallet_b, _system_program] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    require_signer(signer)?;

    let (mut game, mut meta) = load(program_id, match_account)?;
    if game.phase != Phase::Lobby {
        return Err(Error::WrongPhase.into());
    }
    if !is_player(&meta, signer.address()) && now()? <= meta.deadline {
        return Err(Error::NotYourMove.into());
    }

    // With nobody to split with, the whole vault is the creator's own stake.
    let outcome = if meta.has_both_players() {
        Outcome::Draw
    } else {
        Outcome::WinA
    };
    require_address(wallet_a, meta.creator())?;
    require_address(wallet_b, &second_wallet(program_id, &meta))?;

    game.finish(outcome);
    meta.settled = true;
    store(match_account, &game, &meta)?;

    pay_out(
        program_id,
        match_account,
        vault,
        wallet_a,
        wallet_b,
        outcome,
    )
}
