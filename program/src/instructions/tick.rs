//! The crank's instruction. It takes no signer: everything it does is decided by
//! the match and the clock, so it does not matter who calls it. Each call does at
//! most one thing, and returns `Ok` when there is nothing to do, because the
//! rollup drops a crank that keeps failing.

use dice_duel_rules::{bot_pick, bot_reroll, Phase};
use ephemeral_rollups_pinocchio::intent_bundle::{
    ActionArgs, CallHandler, MagicIntentBundleBuilder, ShortAccountMeta,
};
use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    AccountView, Address, ProgramResult,
};

use super::money::{find_vault, second_wallet};
use super::play::Vrf;
use super::{
    crank, expiry, is_bot_turn, next_deadline, now, rule, waits_on_oracle, Error, TURN_SECONDS,
};
use crate::state::{load, store, Meta, MATCH_SEED};
use crate::Ix;

/// Pauses before the bot moves, so that a person can follow what happened. The
/// roll waits longest: the previous turn is still being shown.
const BOT_PICK_SECONDS: u64 = 2;
const BOT_ROLL_SECONDS: u64 = 4;
const BOT_COMMIT_SECONDS: u64 = 2;
/// How often an unanswered oracle request is sent again.
const RETRY_SECONDS: u64 = 15;
const SETTLE_COMPUTE_UNITS: u32 = 60_000;
const INTENT_BUNDLE_SIZE: usize = 1024;

pub fn tick(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [match_account, oracle_queue, program_identity, vrf_program, slot_hashes, system_program, magic_context, magic_program, program] =
        accounts
    else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    const _: () = assert!(crank::ACCOUNTS == 9);
    crank::require_magic(program_id, magic_context, magic_program, program)?;

    let (mut game, mut meta) = load(program_id, match_account)?;
    if game.phase == Phase::Finished {
        return close_and_pay(
            program_id,
            match_account,
            &meta,
            magic_context,
            magic_program,
        );
    }

    let vrf = Vrf {
        signer: match_account,
        match_account,
        oracle_queue,
        program_identity,
        vrf_program,
        slot_hashes,
        system_program,
    };
    let now = now()?;

    // A tick moves the bot however late it is: only `claim_timeout` gives up on it.
    let bot_can_move = is_bot_turn(&game, &meta) && !waits_on_oracle(&game);
    if let Some(outcome) = expiry(&game, &meta, now).filter(|_| !bot_can_move) {
        game.finish(outcome);
        return store(match_account, &game, &meta);
    }

    if waits_on_oracle(&game) {
        let late = now.saturating_sub(meta.deadline);
        if late == 0 || late % RETRY_SECONDS != 0 {
            return Ok(());
        }
        return vrf.send(program_id, &meta);
    }

    if !is_bot_turn(&game, &meta) {
        return Ok(());
    }

    // Every change of the match moves the deadline, so this is the time since one.
    let idle = now.saturating_sub(meta.deadline.saturating_sub(TURN_SECONDS));
    match game.phase {
        Phase::Draft if idle >= BOT_PICK_SECONDS => {
            let choice = bot_pick(&game).ok_or(ProgramError::from(Error::BadChoice))?;
            game.pick(choice.pool_index, choice.die, choice.slot)
                .map_err(rule)?;
            meta.deadline = next_deadline()?;
            store(match_account, &game, &meta)
        }
        Phase::TurnStart if idle >= BOT_ROLL_SECONDS => {
            game.request_roll().map_err(rule)?;
            vrf.request(program_id, &game, meta)
        }
        Phase::Choosing if idle >= BOT_COMMIT_SECONDS => {
            game.commit(bot_reroll(&game)).map_err(rule)?;
            vrf.request(program_id, &game, meta)
        }
        _ => Ok(()),
    }
}

/// Sends the finished match back to Solana with a Magic Action that pays it out
/// there. `settle` stays open to anyone in case the action does not run.
fn close_and_pay(
    program_id: &Address,
    match_account: &AccountView,
    meta: &Meta,
    magic_context: &AccountView,
    magic_program: &AccountView,
) -> ProgramResult {
    let writable = |pubkey: Address| ShortAccountMeta {
        pubkey,
        is_writable: true,
    };
    // The order of `settle`.
    let accounts = [
        writable(*match_account.address()),
        writable(find_vault(match_account.address(), program_id).0),
        writable(*meta.creator()),
        writable(second_wallet(program_id, meta)),
        ShortAccountMeta {
            pubkey: pinocchio_system::ID,
            is_writable: false,
        },
    ];
    let tag = (Ix::Settle as u64).to_le_bytes();
    let actions = [CallHandler {
        destination_program: *program_id,
        escrow_authority: *match_account,
        args: ActionArgs::new(&tag),
        compute_units: SETTLE_COMPUTE_UNITS,
        accounts: &accounts,
        callback: None,
    }];

    let match_id = meta.match_id.to_le_bytes();
    let bump = [meta.bump];
    let seeds = [
        Seed::from(MATCH_SEED),
        Seed::from(meta.creator().as_ref()),
        Seed::from(&match_id),
        Seed::from(&bump),
    ];
    let mut data = [0_u8; INTENT_BUNDLE_SIZE];
    MagicIntentBundleBuilder::new(*match_account, *magic_context, *magic_program)
        .commit_and_undelegate(core::slice::from_ref(match_account))
        .add_post_undelegate_actions(&actions)
        .fold()
        .build_and_invoke_signed(&mut data, &[Signer::from(&seeds)])
}
