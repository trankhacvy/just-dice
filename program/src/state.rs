//! Account layout and its mapping to the rules' `Game`.

use dice_duel_rules::{Face, Fighter, Game, Outcome, Phase, Seat, Step, DICE, MAX_STEPS, SLOTS};
use ephemeral_rollups_pinocchio::consts::DELEGATION_PROGRAM_ID;
use pinocchio::{error::ProgramError, AccountView, Address};
use wheels::{
    fixed_offset_layout,
    layout::{Decodable, Encodable},
};

pub const MATCH_SEED: &[u8] = b"match";
pub const VAULT_SEED: &[u8] = b"vault";
pub const HOUSE_SEED: &[u8] = b"house";
pub const QUEUE_SEED: &[u8] = b"queue";
const FACES: usize = 18;
const NO_REROLL: u8 = u8::MAX;
const _: () = assert!(FACES == DICE * SLOTS && MAX_STEPS == 5);

#[fixed_offset_layout(buffer_offset = any)]
pub struct Player {
    pub wallet: Address,
    pub session: Address,
    pub hp: u8,
    pub shield: u8,
    pub poison_damage: u8,
    pub poison_turns: u8,
    pub faces: [u8; 18],
}

#[fixed_offset_layout(buffer_offset = 0)]
pub struct Match {
    pub phase: u8,
    pub outcome: u8,
    pub turn: u8,
    pub turn_count: u8,
    pub first_picker: u8,
    pub picks_made: u8,
    pub pool: [u8; 6],
    pub rolled: [u8; 3],
    pub reroll: u8,
    /// (die, slot) pairs.
    pub steps: [u8; 10],
    pub step_count: u8,
    /// 1 when the match went through the queue. Was the reserved vs_bot, always 0 before.
    pub queued: u8,
    pub settled: u8,
    pub bump: u8,
    pub match_id: u64,
    pub stake: u64,
    pub deadline: u64,
    pub nonce: u32,
    pub a: Player,
    pub b: Player,
    /// When a delegated match is over, whatever its state. 0 before that. Last, so
    /// that the offsets clients read did not move.
    pub ends_at: u64,
}

/// Everything about a match that the rules do not care about.
pub struct Meta {
    pub queued: bool,
    pub settled: bool,
    pub bump: u8,
    pub match_id: u64,
    pub stake: u64,
    pub deadline: u64,
    pub ends_at: u64,
    pub nonce: u32,
    pub wallets: [Address; 2],
    pub sessions: [Address; 2],
}

impl Meta {
    pub fn creator(&self) -> &Address {
        &self.wallets[0]
    }

    pub fn has_both_players(&self) -> bool {
        self.wallets[1] != Address::default()
    }

    /// Who the empty second seat is kept for. It lives in the session of that seat, which
    /// has no other use until someone sits there.
    pub fn guest(&self) -> Option<&Address> {
        let guest = &self.sessions[1];
        (!self.has_both_players() && guest != &Address::default()).then_some(guest)
    }

    /// Whether `key` is this seat's wallet or session key.
    pub fn controls(&self, seat: Seat, key: &Address) -> bool {
        // A guest key only opens the seat. It plays nothing.
        if seat == Seat::B && !self.has_both_players() {
            return false;
        }
        let seat = seat as usize;
        &self.wallets[seat] == key || &self.sessions[seat] == key
    }
}

fn seat(value: u8) -> Seat {
    if value == 0 {
        Seat::A
    } else {
        Seat::B
    }
}

fn phase(value: u8) -> Phase {
    match value {
        0 => Phase::Lobby,
        1 => Phase::Dealing,
        2 => Phase::Draft,
        3 => Phase::TurnStart,
        4 => Phase::Rolling,
        5 => Phase::Choosing,
        6 => Phase::Resolving,
        _ => Phase::Finished,
    }
}

fn outcome(value: u8) -> Outcome {
    match value {
        1 => Outcome::WinA,
        2 => Outcome::WinB,
        3 => Outcome::Draw,
        _ => Outcome::Undecided,
    }
}

fn fighter(view: &<Player as Decodable>::View<'_>) -> Fighter {
    let faces = view.faces();

    Fighter {
        hp: view.hp(),
        shield: view.shield(),
        poison_damage: view.poison_damage(),
        poison_turns: view.poison_turns(),
        faces: core::array::from_fn(|die| {
            core::array::from_fn(|slot| Face::from_u8(faces[die * SLOTS + slot]))
        }),
    }
}

fn player(fighter: &Fighter, wallet: &Address, session: &Address) -> Player {
    Player {
        wallet: *wallet,
        session: *session,
        hp: fighter.hp,
        shield: fighter.shield,
        poison_damage: fighter.poison_damage,
        poison_turns: fighter.poison_turns,
        faces: core::array::from_fn(|i| fighter.faces[i / SLOTS][i % SLOTS] as u8),
    }
}

pub const MATCH_LEN: usize = Match::DATA_LEN;

/// Reads a match owned by this program.
pub fn load(program_id: &Address, account: &AccountView) -> Result<(Game, Meta), ProgramError> {
    if !account.owned_by(program_id) {
        return Err(ProgramError::InvalidAccountOwner);
    }
    decode(account)
}

/// Reads a match the delegation program holds, as Solana last saw it. Any program
/// can delegate look-alike data, so the caller must also have the account sign
/// with the match seeds, which only this program's own match can.
pub fn load_delegated(account: &AccountView) -> Result<(Game, Meta), ProgramError> {
    if !account.owned_by(&DELEGATION_PROGRAM_ID) {
        return Err(ProgramError::InvalidAccountOwner);
    }
    decode(account)
}

fn decode(account: &AccountView) -> Result<(Game, Meta), ProgramError> {
    if account.data_len() != MATCH_LEN {
        return Err(ProgramError::InvalidAccountOwner);
    }

    let bytes = account.try_borrow()?;
    let view = Match::decode(&bytes)?;
    let (a, b) = (view.a(), view.b());

    let mut steps = [Step::default(); MAX_STEPS];
    let pairs = view.steps();
    for (index, step) in steps.iter_mut().enumerate() {
        *step = Step {
            die: pairs[index * 2],
            slot: pairs[index * 2 + 1],
        };
    }

    let game = Game {
        phase: phase(view.phase()),
        outcome: outcome(view.outcome()),
        turn: seat(view.turn()),
        turn_count: view.turn_count(),
        first_picker: seat(view.first_picker()),
        picks_made: view.picks_made(),
        pool: view.pool().map(Face::from_u8),
        rolled: view.rolled(),
        reroll: Some(view.reroll()).filter(|die| *die != NO_REROLL),
        steps,
        step_count: view.step_count(),
        fighters: [fighter(&a), fighter(&b)],
    };

    let meta = Meta {
        queued: view.queued() != 0,
        settled: view.settled() != 0,
        bump: view.bump(),
        match_id: view.match_id(),
        stake: view.stake(),
        deadline: view.deadline(),
        ends_at: view.ends_at(),
        nonce: view.nonce(),
        wallets: [*a.wallet(), *b.wallet()],
        sessions: [*a.session(), *b.session()],
    };

    Ok((game, meta))
}

pub fn store(account: &AccountView, game: &Game, meta: &Meta) -> Result<(), ProgramError> {
    let record = Match {
        phase: game.phase as u8,
        outcome: game.outcome as u8,
        turn: game.turn as u8,
        turn_count: game.turn_count,
        first_picker: game.first_picker as u8,
        picks_made: game.picks_made,
        pool: game.pool.map(|face| face as u8),
        rolled: game.rolled,
        reroll: game.reroll.unwrap_or(NO_REROLL),
        steps: core::array::from_fn(|i| {
            let step = game.steps[i / 2];
            if i % 2 == 0 {
                step.die
            } else {
                step.slot
            }
        }),
        step_count: game.step_count,
        queued: meta.queued as u8,
        settled: meta.settled as u8,
        bump: meta.bump,
        match_id: meta.match_id,
        stake: meta.stake,
        deadline: meta.deadline,
        nonce: meta.nonce,
        a: player(&game.fighters[0], &meta.wallets[0], &meta.sessions[0]),
        b: player(&game.fighters[1], &meta.wallets[1], &meta.sessions[1]),
        ends_at: meta.ends_at,
    };

    let mut bytes = account.try_borrow_mut()?;
    record.encode_to(&mut bytes)?;
    Ok(())
}
