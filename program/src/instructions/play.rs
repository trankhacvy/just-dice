//! Moves. They run on the rollup, and randomness arrives by VRF callback.

use dice_duel_rules::{Game, Phase, Rng, Seat};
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

use super::{
    crank, expiry, is_player, next_deadline, now, require_in_time, require_signer, rule,
    waits_on_oracle, Error, MatchSigner,
};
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

/// The turn player moves. The bot's moves only come from `tick`.
fn require_mover(signer: &AccountView, game: &Game, meta: &Meta) -> ProgramResult {
    require_signer(signer)?;

    if !meta.controls(game.turn, signer.address()) {
        return Err(Error::NotYourMove.into());
    }
    require_in_time(meta)
}

/// Only the creator starts, so a stranger cannot take over a match its creator left.
fn require_creator(signer: &AccountView, meta: &Meta) -> ProgramResult {
    require_signer(signer)?;

    if !meta.controls(Seat::A, signer.address()) {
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
pub(super) struct Vrf<'a> {
    pub(super) signer: &'a AccountView,
    pub(super) match_account: &'a AccountView,
    pub(super) oracle_queue: &'a AccountView,
    pub(super) program_identity: &'a AccountView,
    pub(super) vrf_program: &'a AccountView,
    pub(super) slot_hashes: &'a AccountView,
    pub(super) system_program: &'a AccountView,
}

impl<'a> Vrf<'a> {
    pub(super) fn parse(accounts: &'a [AccountView]) -> Result<Self, ProgramError> {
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
    pub(super) fn request(
        &self,
        program_id: &Address,
        game: &Game,
        mut meta: Meta,
    ) -> ProgramResult {
        meta.nonce = meta.nonce.wrapping_add(1);
        meta.deadline = next_deadline()?;
        store(self.match_account, game, &meta)?;

        self.send(program_id, &meta)
    }

    pub(super) fn send(&self, program_id: &Address, meta: &Meta) -> ProgramResult {
        if self.vrf_program.address() != &VRF_PROGRAM
            || !ORACLE_QUEUES.contains(self.oracle_queue.address())
        {
            return Err(Error::UnknownOracle.into());
        }

        let (identity, bump) = program_identity_pda(program_id);
        if self.program_identity.address() != &identity {
            return Err(ProgramError::InvalidSeeds);
        }

        let nonce = meta.nonce.to_le_bytes();
        let mut caller_seed = [0; 32];
        caller_seed[..4].copy_from_slice(&nonce);

        let bump = [bump];
        let seeds = [Seed::from(IDENTITY_SEED), Seed::from(&bump)];
        let mut request = [0_u8; RequestRandomness::serialized_size_for(8, 1, 4)];

        // The match pays when nobody signs, so it has to sign for itself.
        let signer = MatchSigner::of(meta);
        let match_seeds = signer.seeds();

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
        .invoke_signed(
            &mut request,
            &[Signer::from(&seeds), Signer::from(&match_seeds)],
        )
    }
}

/// Starts the draft and the crank that runs `tick` from then on.
pub fn start(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let [_signer, match_account, oracle_queue, program_identity, vrf_program, slot_hashes, system_program, magic_context, magic_program, program] =
        accounts
    else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    let vrf = Vrf::parse(&accounts[..7])?;
    let (mut game, meta) = load(program_id, vrf.match_account)?;

    require_creator(vrf.signer, &meta)?;
    if !meta.has_both_players() {
        return Err(Error::WrongPhase.into());
    }
    if now()? > meta.deadline {
        return Err(Error::TooLate.into());
    }
    game.start().map_err(rule)?;

    crank::schedule(
        program_id,
        &meta,
        &[
            match_account,
            oracle_queue,
            program_identity,
            vrf_program,
            slot_hashes,
            system_program,
            magic_context,
            magic_program,
            program,
        ],
    )?;
    vrf.request(program_id, &game, meta)
}

/// Data: pool index, die, slot.
pub fn pick(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let [signer, match_account] = accounts else {
        return Err(ProgramError::NotEnoughAccountKeys);
    };
    let &[pool_index, die, slot] = data else {
        return Err(ProgramError::InvalidInstructionData);
    };
    let (mut game, mut meta) = load(program_id, match_account)?;
    require_mover(signer, &game, &meta)?;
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

/// Data: die to reroll, or 255 to keep.
pub fn commit(program_id: &Address, accounts: &[AccountView], data: &[u8]) -> ProgramResult {
    let vrf = Vrf::parse(accounts)?;
    let &[die] = data else {
        return Err(ProgramError::InvalidInstructionData);
    };
    let (mut game, meta) = load(program_id, vrf.match_account)?;
    require_mover(vrf.signer, &game, &meta)?;

    let reroll = Some(die).filter(|die| *die != KEEP);
    game.commit(reroll).map_err(rule)?;

    vrf.request(program_id, &game, meta)
}

/// Asks again if the oracle never answered. Same nonce and same deadline: a
/// retry can neither void a pending answer nor postpone the stall limit.
pub fn retry(program_id: &Address, accounts: &[AccountView]) -> ProgramResult {
    let vrf = Vrf::parse(accounts)?;
    let (game, meta) = load(program_id, vrf.match_account)?;

    require_player(vrf.signer, &meta)?;
    if !waits_on_oracle(&game) {
        return Err(Error::WrongPhase.into());
    }
    if now()? <= meta.deadline {
        return Err(Error::TooEarly.into());
    }

    vrf.send(program_id, &meta)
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
    require_in_time(&meta)?;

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

    let outcome = expiry(&game, &meta, now()?).ok_or(ProgramError::from(Error::TooEarly))?;
    game.finish(outcome);

    store(match_account, &game, &meta)
}
