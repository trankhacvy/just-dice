use crate::dice::{Face, Rng, DICE, SLOTS};
use crate::effects::{apply, power, tick_poison, Fighter};

pub const POOL: usize = 6;
pub const PICKS: u8 = 6;
pub const MAX_TURNS: u8 = 30;
/// Three dice, plus at most two left neighbours that a bomb fires again.
pub const MAX_STEPS: usize = 5;

/// Draft order, relative to whoever picks first: A B B A A B.
const SNAKE: [u8; PICKS as usize] = [0, 1, 1, 0, 0, 1];

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Seat {
    #[default]
    A = 0,
    B = 1,
}

impl Seat {
    pub fn other(self) -> Seat {
        match self {
            Seat::A => Seat::B,
            Seat::B => Seat::A,
        }
    }
}

/// `Dealing`, `Rolling` and `Resolving` wait for randomness.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum Phase {
    #[default]
    Lobby = 0,
    Dealing = 1,
    Draft = 2,
    TurnStart = 3,
    Rolling = 4,
    Choosing = 5,
    Resolving = 6,
    Finished = 7,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Outcome {
    #[default]
    Undecided = 0,
    WinA = 1,
    WinB = 2,
    Draw = 3,
}

impl Outcome {
    pub fn win(seat: Seat) -> Outcome {
        match seat {
            Seat::A => Outcome::WinA,
            Seat::B => Outcome::WinB,
        }
    }
}

/// One activation, so a client can replay the turn.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Step {
    pub die: u8,
    pub slot: u8,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RuleError {
    WrongPhase,
    BadChoice,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Game {
    pub phase: Phase,
    pub outcome: Outcome,
    /// Who acts now.
    pub turn: Seat,
    pub turn_count: u8,
    pub first_picker: Seat,
    pub picks_made: u8,
    /// Draft faces. A taken one is `Blank`.
    pub pool: [Face; POOL],
    /// Slot showing on each die.
    pub rolled: [u8; DICE],
    pub reroll: Option<u8>,
    pub steps: [Step; MAX_STEPS],
    pub step_count: u8,
    pub fighters: [Fighter; 2],
}

impl Game {
    pub fn face(&self, seat: Seat, die: usize) -> Face {
        self.fighters[seat as usize].faces[die][self.rolled[die] as usize]
    }

    /// Both players are in: ask for the draft randomness.
    pub fn start(&mut self) -> Result<(), RuleError> {
        self.expect(Phase::Lobby)?;
        self.phase = Phase::Dealing;
        Ok(())
    }

    pub fn deal(&mut self, rng: &mut Rng) -> Result<(), RuleError> {
        self.expect(Phase::Dealing)?;

        self.first_picker = if rng.below(2) == 0 { Seat::A } else { Seat::B };
        for face in &mut self.pool {
            *face = Face::DRAFTABLE[rng.below(Face::DRAFTABLE.len() as u8) as usize];
        }
        self.turn = self.first_picker;
        self.phase = Phase::Draft;
        Ok(())
    }

    /// The drafter writes a pool face over one side of one of their dice.
    pub fn pick(&mut self, pool_index: u8, die: u8, slot: u8) -> Result<(), RuleError> {
        self.expect(Phase::Draft)?;

        let face = *self
            .pool
            .get(pool_index as usize)
            .ok_or(RuleError::BadChoice)?;
        if face == Face::Blank || die as usize >= DICE || slot as usize >= SLOTS {
            return Err(RuleError::BadChoice);
        }

        self.fighters[self.turn as usize].faces[die as usize][slot as usize] = face;
        self.pool[pool_index as usize] = Face::Blank;
        self.picks_made += 1;

        if self.picks_made < PICKS {
            self.turn = match SNAKE[self.picks_made as usize] {
                0 => self.first_picker,
                _ => self.first_picker.other(),
            };
            return Ok(());
        }

        // The second picker attacks first.
        self.turn = self.first_picker.other();
        self.turn_count = 1;
        self.phase = Phase::TurnStart;
        Ok(())
    }

    pub fn request_roll(&mut self) -> Result<(), RuleError> {
        self.expect(Phase::TurnStart)?;
        self.phase = Phase::Rolling;
        Ok(())
    }

    pub fn land(&mut self, rng: &mut Rng) -> Result<(), RuleError> {
        self.expect(Phase::Rolling)?;

        for slot in &mut self.rolled {
            *slot = rng.below(SLOTS as u8);
        }
        self.step_count = 0;
        self.phase = Phase::Choosing;
        Ok(())
    }

    /// Keep the roll (`None`) or reroll one die. Either way the turn then resolves.
    pub fn commit(&mut self, reroll: Option<u8>) -> Result<(), RuleError> {
        self.expect(Phase::Choosing)?;

        if reroll.is_some_and(|die| die as usize >= DICE) {
            return Err(RuleError::BadChoice);
        }

        self.reroll = reroll;
        self.phase = Phase::Resolving;
        Ok(())
    }

    pub fn resolve(&mut self, rng: &mut Rng) -> Result<(), RuleError> {
        self.expect(Phase::Resolving)?;

        if let Some(die) = self.reroll.take() {
            self.rolled[die as usize] = rng.below(SLOTS as u8);
        }

        self.activate_all(rng);
        self.end_turn();
        Ok(())
    }

    fn activate_all(&mut self, rng: &mut Rng) {
        let seat = self.turn;
        let first = self.face(seat, 0);
        let is_triple = power(first) > 0 && (1..DICE).all(|die| self.face(seat, die) == first);

        // A triple holds no bomb, so nothing can change under it: apply it once.
        if is_triple {
            for die in 0..DICE {
                self.record(die);
            }
            let amount = (power(first) as u16 * DICE as u16 * 5 / 2) as u8;
            self.apply_to_turn(first, amount);
            return;
        }

        // Dice a bomb has flipped: a bomb showing there is spent.
        let mut flipped = [false; DICE];

        for die in 0..DICE {
            if self.is_over() {
                return;
            }

            let face = self.face(seat, die);
            self.record(die);

            if face != Face::Bomb {
                self.apply_to_turn(face, power(face));
                continue;
            }

            if flipped[die] {
                continue;
            }

            let neighbours = [
                die.checked_sub(1),
                Some(die + 1).filter(|next| *next < DICE),
            ];
            for other in neighbours.into_iter().flatten() {
                self.rolled[other] = rng.below(SLOTS as u8);
                flipped[other] = true;

                // A die on the left already had its go, so it fires again now.
                if other < die {
                    let again = self.face(seat, other);
                    self.record(other);
                    self.apply_to_turn(again, power(again));
                }
            }
        }
    }

    fn record(&mut self, die: usize) {
        let Some(step) = self.steps.get_mut(self.step_count as usize) else {
            return;
        };
        *step = Step {
            die: die as u8,
            slot: self.rolled[die],
        };
        self.step_count += 1;
    }

    fn apply_to_turn(&mut self, face: Face, amount: u8) {
        if self.is_over() {
            return;
        }

        let [a, b] = &mut self.fighters;
        match self.turn {
            Seat::A => apply(face, amount, a, b),
            Seat::B => apply(face, amount, b, a),
        }
    }

    fn is_over(&self) -> bool {
        self.fighters.iter().any(|fighter| fighter.hp == 0)
    }

    fn end_turn(&mut self) {
        if self.fighters[self.turn.other() as usize].hp == 0 {
            return self.finish(Outcome::win(self.turn));
        }

        if self.turn_count >= MAX_TURNS {
            let [a, b] = [self.fighters[0].hp, self.fighters[1].hp];
            return self.finish(match a.cmp(&b) {
                core::cmp::Ordering::Greater => Outcome::WinA,
                core::cmp::Ordering::Less => Outcome::WinB,
                core::cmp::Ordering::Equal => Outcome::Draw,
            });
        }

        self.turn = self.turn.other();
        self.turn_count += 1;
        tick_poison(&mut self.fighters[self.turn as usize]);

        if self.fighters[self.turn as usize].hp == 0 {
            return self.finish(Outcome::win(self.turn.other()));
        }

        self.phase = Phase::TurnStart;
    }

    pub fn finish(&mut self, outcome: Outcome) {
        self.outcome = outcome;
        self.phase = Phase::Finished;
    }

    fn expect(&self, phase: Phase) -> Result<(), RuleError> {
        if self.phase != phase {
            return Err(RuleError::WrongPhase);
        }
        Ok(())
    }
}
