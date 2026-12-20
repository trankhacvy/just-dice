//! Moves. They run on the rollup, and randomness arrives by VRF callback.

use dice_duel_rules::{bot_pick, bot_reroll, Game, Outcome, Phase, Rng, Seat};
use ephemeral_rollups_pinocchio::vrf::{
    program_identity_pda, scoped_vrf_identity, RequestRandomness, RequestRandomnessCpi,
    IDENTITY_SEED,
};
use pinocchio::{
    cpi::{Seed, Signer},
    error::ProgramError,
    instruction::InstructionAccount,
    AccountView, Address, ProgramResult,
};

use super::{is_player, next_deadline, now, require_signer, rule, Error, STALL_SECONDS};
use crate::state::{load, store, Meta};
use crate::Ix;

const KEEP: u8 = u8::MAX;

/// Only the real oracle may be asked: another program could stay silent, and
/// another queue could be served by a key the player holds.
const VRF_PROGRAM: Address = Address::from_str_const("Vrf1RNUjXmQGjmQrQLvJHs9SNkvDJEsRVFPkfSQUwGz");
const ORACLE_QUEUES: [Address; 2] = [
    // Solana.
    Address::from_str_const("Cuj97ggrhhidhbu39TijNVqE74xvKJ69gDervRUXAxGh"),
    // Ephemeral Rollup.
    Address::from_str_const("5hBR571xnXppuCPveTrctfTU7tJLSN94nq7kv7FRK5Tc"),
];

fn is_bot_turn(game: &Game, meta: &Meta) -> bool {
    meta.vs_bot && game.turn == Seat::B
}

/// The turn player moves. On the bot's turn the human sends the transaction.
fn require_mover(signer: &AccountView, game: &Game, meta: &Meta) -> ProgramResult {
    require_signer(signer)?;

    let seat = if is_bot_turn(game, meta) {
        Seat::A
    } else {
        game.turn
    };
    if !meta.controls(seat, signer.address()) {
        return Err(Error::NotYourMove.into());
    }
    Ok(())
}

fn require_player(signer: &AccountView, meta: &Meta) -> ProgramResult {
    require_signer(signer)?;

    if !is_player(meta, signer.address()) {
        return Err(Error::NotYourMove.into());
    }
    Ok(())
}

/// Accounts of every instruction that asks the oracle for randomness.
struct Vrf<'a> {
    signer: &'a AccountView,
    match_account: &'a AccountView,
    oracle_queue: &'a AccountView,
    program_identity: &'a AccountView,
    vrf_program: &'a AccountView,
    slot_hashes: &'a AccountView,
    system_program: &'a AccountView,
}

impl<'a> Vrf<'a> {
    fn parse(accounts: &'a [AccountView]) -> Result<Self, ProgramError> {
        let [signer, match_account, oracle_queue, program_identity, vrf_program, slot_hashes, system_program] =
            accounts
        else {
            return Err(ProgramError::NotEnoughAccountKeys);
        };
        Ok(Self {
            signer,
            match_account,
            oracle_queue,
            program_identity,
            vrf_program,
            slot_hashes,
            system_program,
        })
    }

    /// Saves the match under a new nonce, then asks for randomness.
    fn request(&self, program_id: &Address, game: &Game, mut meta: Meta) -> ProgramResult {
        meta.nonce = meta.nonce.wrapping_add(1);
        meta.deadline = next_deadline()?;
        store(self.match_account, game, &meta)?;

        self.send(program_id, meta.nonce)
    }

    fn send(&self, program_id: &Address, nonce: u32) -> ProgramResult {
        if self.vrf_program.address() != &VRF_PROGRAM
            || !ORACLE_QUEUES.contains(self.oracle_queue.address())
        {
            return Err(Error::UnknownOracle.into());
        }

        let (identity, bump) = program_identity_pda(program_id);
        if self.program_identity.address() != &identity {
            return Err(ProgramError::InvalidSeeds);
        }

        let nonce = nonce.to_le_bytes();
        let mut caller_seed = [0; 32];
        caller_seed[..4].copy_from_slice(&nonce);

        let bump = [bump];
        let seeds = [Seed::from(IDENTITY_SEED), Seed::from(&bump)];
        let mut request = [0_u8; RequestRandomness::serialized_size_for(8, 1, 4)];

        RequestRandomnessCpi {
            payer: self.signer,
            oracle_queue: self.oracle_queue,
            program_identity: self.program_identity,
            vrf_program: self.vrf_program,
            slot_hashes: self.slot_hashes,
            system_program: self.system_program,
            request: RequestRandomness {
                high_priority: true,
                caller_seed,
                callback_discriminator: &(Ix::CallbackRandomness as u64).to_le_bytes(),
                callback_args: &nonce,
                callback_program_id: program_id,
                callback_accounts_metas: &[InstructionAccount {
                    address: self.match_account.address(),
                    is_signer: false,
                    is_writable: true,
                }],
            },
        }
        .invoke_signed(&mut request, &[Signer::from(&seeds)])
    }
}

pub fn start(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let vrf = Vrf::parse(accounts)?;
    let (mut game, meta) = load(program_id, vrf.match_account)?;

    require_player(vrf.signer, &meta)?;
    if !meta.has_both_players() {
        return Err(Error::WrongPhase.into());
    }
    game.start().map_err(rule)?;

    vrf.request(program_id, &game, meta)
}

/// Data: pool index, die, slot. Ignored on the bot's turn.
pub fn pick(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [signer, match_account] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    let &[mut pool_index, mut die, mut slot] = data else {
        return Err(ProgramError::InvalidInstructionData);
    };
    let (mut game, mut meta) = load(program_id, match_account)?;
    require_mover(signer, &game, &meta)?;

    if game.phase == Phase::Draft && is_bot_turn(&game, &meta) {
        let choice = bot_pick(&game).ok_or(ProgramError::from(Error::BadChoice))?;
        (pool_index, die, slot) = (choice.pool_index, choice.die, choice.slot);
    }
    game.pick(pool_index, die, slot).map_err(rule)?;

    meta.deadline = next_deadline()?;
    store(match_account, &game, &meta)
}

pub fn roll(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let vrf = Vrf::parse(accounts)?;
    let (mut game, meta) = load(program_id, vrf.match_account)?;

    require_mover(vrf.signer, &game, &meta)?;
    game.request_roll().map_err(rule)?;

    vrf.request(program_id, &game, meta)
}

/// Data: die to reroll, or 255 to keep. Ignored on the bot's turn.
pub fn commit(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let vrf = Vrf::parse(accounts)?;
    let &[die] = data else {
        return Err(ProgramError::InvalidInstructionData);
    };
    let (mut game, meta) = load(program_id, vrf.match_account)?;
    require_mover(vrf.signer, &game, &meta)?;

    let mut reroll = Some(die).filter(|die| *die != KEEP);
    if game.phase == Phase::Choosing && is_bot_turn(&game, &meta) {
        reroll = bot_reroll(&game);
    }
    game.commit(reroll).map_err(rule)?;

    vrf.request(program_id, &game, meta)
}

/// Asks again if the oracle never answered. Same nonce and same deadline: a
/// retry can neither void a pending answer nor postpone the stall limit.
pub fn retry(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let vrf = Vrf::parse(accounts)?;
    let (game, meta) = load(program_id, vrf.match_account)?;

    require_player(vrf.signer, &meta)?;
    if !matches!(game.phase, Phase::Dealing | Phase::Rolling | Phase::Resolving) {
        return Err(Error::WrongPhase.into());
    }
    if now()? <= meta.deadline {
        return Err(Error::TooEarly.into());
    }

    vrf.send(program_id, meta.nonce)
}

/// Data: randomness, then the nonce of the request it answers.
pub fn callback_randomness(
    program_id: &Address,
    accounts: &[AccountView],
    data: &[u8],
) -> ProgramResult {
    let [vrf_identity, match_account] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };

    // The identity address is public: only its signature proves the VRF program called.
    if vrf_identity.address() != &scoped_vrf_identity(program_id).0 {
        return Err(ProgramError::InvalidSeeds);
    }
    require_signer(vrf_identity)?;

    let (randomness, nonce) = data
        .split_first_chunk::<32>()
        .ok_or(ProgramError::InvalidInstructionData)?;
    let (mut game, mut meta) = load(program_id, match_account)?;

    if nonce != meta.nonce.to_le_bytes() {
        return Err(Error::StaleRandomness.into());
    }

    let mut rng = Rng::new(*randomness);
    match game.phase {
        Phase::Dealing => game.deal(&mut rng),
        Phase::Rolling => game.land(&mut rng),
        Phase::Resolving => game.resolve(&mut rng),
        _ => return Err(Error::StaleRandomness.into()),
    }
    .map_err(rule)?;

    meta.deadline = next_deadline()?;
    store(match_account, &game, &meta)
}

/// Ends a match whose player went silent. Anyone may call it.
pub fn claim_timeout(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [match_account] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    let (mut game, meta) = load(program_id, match_account)?;

    if game.phase == Phase::Finished {
        return Err(Error::WrongPhase.into());
    }

    // While waiting on the oracle nobody is at fault, so the limit is longer.
    let waits_on_oracle = matches!(
        game.phase,
        Phase::Dealing | Phase::Rolling | Phase::Resolving
    );
    let grace = if waits_on_oracle { STALL_SECONDS } else { 0 };
    if now()? <= meta.deadline.saturating_add(grace) {
        return Err(Error::TooEarly.into());
    }

    // A match the oracle abandoned, or nobody started, is refunded.
    let outcome = if waits_on_oracle || game.phase == Phase::Lobby {
        Outcome::Draw
    } else {
        // The human sends the bot's moves, so silence against a bot is always theirs.
        let at_fault = if meta.vs_bot { Seat::A } else { game.turn };
        Outcome::win(at_fault.other())
    };
    game.finish(outcome);

    store(match_account, &game, &meta)
}
