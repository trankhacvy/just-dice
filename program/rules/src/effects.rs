use crate::dice::{Face, DICE, SLOTS};

pub const MAX_HP: u8 = 60;
pub const MAX_SHIELD: u8 = 60;
pub const POISON_CAP: u8 = 12;
pub const POISON_TURNS: u8 = 4;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Fighter {
    pub hp: u8,
    pub shield: u8,
    pub poison_damage: u8,
    pub poison_turns: u8,
    pub faces: [[Face; SLOTS]; DICE],
}

impl Default for Fighter {
    fn default() -> Self {
        use Face::{Blank, Shield, Sword};

        Self {
            hp: MAX_HP,
            shield: 0,
            poison_damage: 0,
            poison_turns: 0,
            faces: [[Sword, Sword, Shield, Shield, Blank, Blank]; DICE],
        }
    }
}

/// How much one face does when it activates once.
pub(crate) fn power(face: Face) -> u8 {
    match face {
        Face::Sword => 6,
        Face::Magic => 4,
        Face::Shield => 5,
        Face::Heal => 8,
        Face::Poison => 3,
        Face::Bomb | Face::Blank => 0,
    }
}

pub(crate) fn apply(face: Face, amount: u8, actor: &mut Fighter, target: &mut Fighter) {
    match face {
        Face::Sword => {
            let blocked = amount.min(target.shield);
            target.shield -= blocked;
            target.hp = target.hp.saturating_sub(amount - blocked);
        }
        Face::Magic => target.hp = target.hp.saturating_sub(amount),
        Face::Shield => actor.shield = actor.shield.saturating_add(amount).min(MAX_SHIELD),
        Face::Heal => actor.hp = actor.hp.saturating_add(amount).min(MAX_HP),
        Face::Poison => {
            target.poison_damage = target.poison_damage.saturating_add(amount).min(POISON_CAP);
            target.poison_turns = POISON_TURNS;
        }
        Face::Bomb | Face::Blank => {}
    }
}

/// Poison bites at the start of its victim's turn and ignores shield.
pub(crate) fn tick_poison(fighter: &mut Fighter) {
    if fighter.poison_turns == 0 {
        return;
    }

    fighter.hp = fighter.hp.saturating_sub(fighter.poison_damage);
    fighter.poison_turns -= 1;

    if fighter.poison_turns == 0 {
        fighter.poison_damage = 0;
    }
}
