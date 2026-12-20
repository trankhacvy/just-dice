use dice_duel_rules::*;

/// VRF bytes that make `Rng::below` return these numbers in order.
fn rng(values: &[u8]) -> Rng {
    let mut bytes = [0; 32];
    bytes[..values.len()].copy_from_slice(values);
    Rng::new(bytes)
}

/// A game where A is about to resolve, showing these faces.
fn resolving(faces: [Face; 3]) -> Game {
    let mut game = Game {
        phase: Phase::Resolving,
        turn_count: 1,
        ..Game::default()
    };
    for (die, face) in faces.into_iter().enumerate() {
        game.fighters[0].faces[die][0] = face;
    }
    game
}

#[test]
fn single_swords_hit_through_what_shield_is_left() {
    let mut game = resolving([Face::Sword, Face::Sword, Face::Blank]);
    game.fighters[1].shield = 5;

    game.resolve(&mut rng(&[])).unwrap();

    assert_eq!(game.fighters[1].shield, 0);
    assert_eq!(game.fighters[1].hp, 53);
}

#[test]
fn three_of_a_kind_hits_two_and_a_half_times() {
    let mut game = resolving([Face::Sword; 3]);

    game.resolve(&mut rng(&[])).unwrap();

    assert_eq!(game.fighters[1].hp, MAX_HP - 45);
}

#[test]
fn magic_ignores_shield() {
    let mut game = resolving([Face::Magic, Face::Blank, Face::Blank]);
    game.fighters[1].shield = 20;

    game.resolve(&mut rng(&[])).unwrap();

    assert_eq!((game.fighters[1].hp, game.fighters[1].shield), (56, 20));
}

#[test]
fn poison_bites_at_the_start_of_each_victim_turn_for_four_turns() {
    let mut game = resolving([Face::Poison, Face::Blank, Face::Blank]);

    game.resolve(&mut rng(&[])).unwrap();

    assert_eq!(game.fighters[1].hp, MAX_HP - 3);
    assert_eq!(game.fighters[1].poison_turns, POISON_TURNS - 1);
}

#[test]
fn a_bomb_fires_the_left_die_again_and_flips_the_right_one() {
    let mut game = resolving([Face::Sword, Face::Bomb, Face::Blank]);
    // Slot 1 of every starting die is a sword.
    game.resolve(&mut rng(&[1, 1])).unwrap();

    let dice: Vec<u8> = game.steps[..game.step_count as usize]
        .iter()
        .map(|step| step.die)
        .collect();
    assert_eq!(dice, [0, 1, 0, 2]);
    assert_eq!(game.fighters[1].hp, MAX_HP - 18);
}

#[test]
fn a_bomb_made_by_a_bomb_does_nothing() {
    let mut game = resolving([Face::Bomb, Face::Blank, Face::Blank]);
    game.fighters[0].faces[1][2] = Face::Bomb;

    game.resolve(&mut rng(&[2, 1])).unwrap();

    assert_eq!(game.step_count, 3);
}

#[test]
fn a_reroll_replaces_only_the_chosen_die() {
    let mut game = resolving([Face::Sword, Face::Sword, Face::Blank]);
    game.phase = Phase::Choosing;

    game.commit(Some(2)).unwrap();
    game.resolve(&mut rng(&[1])).unwrap();

    assert_eq!(
        game.fighters[1].hp,
        MAX_HP - 45,
        "the new sword completes a triple"
    );
}

#[test]
fn killing_the_opponent_wins() {
    let mut game = resolving([Face::Sword; 3]);
    game.fighters[1].hp = 10;

    game.resolve(&mut rng(&[])).unwrap();

    assert_eq!((game.phase, game.outcome), (Phase::Finished, Outcome::WinA));
}

#[test]
fn the_turn_limit_goes_to_whoever_has_more_health() {
    let mut game = resolving([Face::Blank; 3]);
    game.turn_count = MAX_TURNS;
    game.fighters[0].hp = 10;

    game.resolve(&mut rng(&[])).unwrap();

    assert_eq!(game.outcome, Outcome::WinB);
}

#[test]
fn nothing_can_be_asked_twice() {
    let mut game = Game {
        phase: Phase::TurnStart,
        ..Game::default()
    };

    game.request_roll().unwrap();

    assert_eq!(game.request_roll(), Err(RuleError::WrongPhase));
}

#[test]
fn a_taken_pool_face_cannot_be_picked_again() {
    let mut game = Game::default();
    game.start().unwrap();
    game.deal(&mut rng(&[0, 0, 1, 2, 3, 4, 5])).unwrap();

    game.pick(0, 0, 4).unwrap();

    assert_eq!(game.pick(0, 0, 5), Err(RuleError::BadChoice));
}

/// Plays bot against bot: every game must end, and neither seat should dominate.
#[test]
fn bot_games_always_finish() {
    let mut seed = 0x9E37_79B9_7F4A_7C15_u64;
    let mut random = move || {
        let mut bytes = [0; 32];
        for byte in &mut bytes {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            *byte = seed as u8;
        }
        Rng::new(bytes)
    };

    let (mut wins_a, mut wins_b, mut draws, mut turns) = (0, 0, 0, 0u32);
    for _ in 0..5_000 {
        let mut game = Game::default();
        game.start().unwrap();
        game.deal(&mut random()).unwrap();
        while game.phase == Phase::Draft {
            let pick = bot_pick(&game).unwrap();
            game.pick(pick.pool_index, pick.die, pick.slot).unwrap();
        }
        while game.phase == Phase::TurnStart {
            game.request_roll().unwrap();
            game.land(&mut random()).unwrap();
            game.commit(bot_reroll(&game)).unwrap();
            game.resolve(&mut random()).unwrap();
        }
        match game.outcome {
            Outcome::WinA => wins_a += 1,
            Outcome::WinB => wins_b += 1,
            Outcome::Draw => draws += 1,
            Outcome::Undecided => panic!("unfinished: {game:?}"),
        }
        turns += game.turn_count as u32;
    }

    println!(
        "A {wins_a} B {wins_b} draw {draws}, mean turns {}",
        turns as f32 / 5000.0
    );
    assert!(wins_a > 2000 && wins_b > 2000);
}
