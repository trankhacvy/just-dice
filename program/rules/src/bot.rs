//! The bot's choices are fixed rules, so whoever sends its transaction cannot steer it.

use crate::dice::{Face, DICE};
use crate::game::{Game, POOL};

/// Most wanted first.
const WANTED: [Face; 6] = [
    Face::Sword,
    Face::Magic,
    Face::Poison,
    Face::Heal,
    Face::Shield,
    Face::Bomb,
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BotPick {
    pub pool_index: u8,
    pub die: u8,
    pub slot: u8,
}

/// The best face left, written over a blank, one die after another.
pub fn bot_pick(game: &Game) -> Option<BotPick> {
    let pool_index = WANTED
        .iter()
        .find_map(|face| (0..POOL).find(|index| game.pool[*index] == *face))?;

    let fighter = &game.fighters[game.turn as usize];
    let start = game.picks_made as usize % DICE;
    let (die, slot) = (0..DICE)
        .map(|offset| (start + offset) % DICE)
        .find_map(|die| {
            let slot = fighter.faces[die]
                .iter()
                .position(|face| *face == Face::Blank)?;
            Some((die, slot))
        })?;

    Some(BotPick {
        pool_index: pool_index as u8,
        die: die as u8,
        slot: slot as u8,
    })
}

/// Chase a triple from a pair, else reroll a blank, else keep.
pub fn bot_reroll(game: &Game) -> Option<u8> {
    let faces: [Face; DICE] = core::array::from_fn(|die| game.face(game.turn, die));

    for odd in 0..DICE {
        let left = faces[(odd + 1) % DICE];
        let right = faces[(odd + 2) % DICE];
        let is_pair = left == right && !matches!(left, Face::Blank | Face::Bomb);

        if is_pair && faces[odd] != left {
            return Some(odd as u8);
        }
    }

    faces
        .iter()
        .position(|face| *face == Face::Blank)
        .map(|die| die as u8)
}
