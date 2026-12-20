use magicsvm::{MagicSVM, TransactionTarget, TransactionTarget::*};
use solana_address::{address, Address};
use solana_clock::Clock;
use solana_instruction::{AccountMeta, Instruction};
use solana_keypair::Keypair;
use solana_message::Message;
use solana_native_token::LAMPORTS_PER_SOL;
use solana_signer::Signer;
use solana_transaction::Transaction;

const VRF: Address = address!("Vrf1RNUjXmQGjmQrQLvJHs9SNkvDJEsRVFPkfSQUwGz");
const ER_QUEUE: Address = address!("5hBR571xnXppuCPveTrctfTU7tJLSN94nq7kv7FRK5Tc");
const DELEGATION: Address = address!("DELeGGvXpWV2fqJUhqcF5ZSYMS4JTLjteaAMARRSaeSh");
const MAGIC: Address = address!("Magic11111111111111111111111111111111111111");
const MAGIC_CONTEXT: Address = address!("MagicContext1111111111111111111111111111111");
const SYSTEM: Address = address!("11111111111111111111111111111111");
const SLOT_HASHES: Address = address!("SysvarS1otHashes111111111111111111111111111");

const CREATE: u64 = 0;
const JOIN: u64 = 1;
const CANCEL: u64 = 2;
const DELEGATE: u64 = 3;
const START: u64 = 4;
const PICK: u64 = 5;
const ROLL: u64 = 6;
const COMMIT: u64 = 7;
const RETRY: u64 = 8;
const CLAIM_TIMEOUT: u64 = 9;
const CLOSE: u64 = 10;
const SETTLE: u64 = 11;
const CALLBACK: u64 = 12;

const STAKE: u64 = LAMPORTS_PER_SOL / 20;
const KEEP: u8 = 255;

// Offsets into the match account.
const PHASE: usize = 0;
const OUTCOME: usize = 1;
const TURN: usize = 2;
const POOL: usize = 6;

const DRAFT: u8 = 2;
const TURN_START: u8 = 3;
const ROLLING: u8 = 4;
const CHOOSING: u8 = 5;
const FINISHED: u8 = 7;
const WIN_A: u8 = 1;
const WIN_B: u8 = 2;
const DRAW: u8 = 3;

struct Seat {
    wallet: Keypair,
    session: Keypair,
}

struct Duel {
    svm: MagicSVM,
    program: Address,
    seats: [Seat; 2],
    vs_bot: bool,
    game: Address,
    vault: Address,
    house: Address,
}

type Sent = Result<(), String>;

impl Duel {
    fn new(vs_bot: bool) -> Self {
        let mut svm = MagicSVM::new();
        let program = Address::new_unique();
        let so = concat!(env!("CARGO_MANIFEST_DIR"), "/../target/deploy/dice_duel.so");
        svm.add_program_from_file(program, so).expect("run cargo build-sbf first");

        let seats = [(); 2].map(|_| Seat { wallet: Keypair::new(), session: Keypair::new() });
        for seat in &seats {
            svm.airdrop(&seat.wallet.pubkey(), LAMPORTS_PER_SOL).unwrap();
            svm.airdrop(&seat.session.pubkey(), LAMPORTS_PER_SOL).unwrap();
        }
        let house = Address::find_program_address(&[b"house"], &program).0;
        svm.airdrop(&house, LAMPORTS_PER_SOL).unwrap();

        let creator = seats[0].wallet.pubkey();
        let game = Address::find_program_address(
            &[b"match", creator.as_ref(), &1u64.to_le_bytes()],
            &program,
        )
        .0;
        let vault = Address::find_program_address(&[b"vault", game.as_ref()], &program).0;

        let mut duel = Duel { svm, program, seats, vs_bot, game, vault, house };
        let data = [
            &1u64.to_le_bytes()[..],
            &STAKE.to_le_bytes(),
            duel.seats[0].session.pubkey().as_ref(),
            &[vs_bot as u8],
        ]
        .concat();
        let accounts = vec![
            AccountMeta::new(creator, true),
            AccountMeta::new(game, false),
            AccountMeta::new(vault, false),
            AccountMeta::new(house, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        duel.wallet_send(0, CREATE, &data, accounts).unwrap();
        duel
    }

    fn join(&mut self) -> Sent {
        let data = self.seats[1].session.pubkey().to_bytes();
        let accounts = vec![
            AccountMeta::new(self.seats[1].wallet.pubkey(), true),
            AccountMeta::new(self.game, false),
            AccountMeta::new(self.vault, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        self.wallet_send(1, JOIN, &data, accounts)
    }

    fn delegate(&mut self, validator: Address) -> Sent {
        let (game, program) = (self.game, self.program);
        let pda = |seed: &[u8], owner: &Address| {
            Address::find_program_address(&[seed, game.as_ref()], owner).0
        };
        let accounts = vec![
            AccountMeta::new(self.seats[0].wallet.pubkey(), true),
            AccountMeta::new(game, false),
            AccountMeta::new_readonly(program, false),
            AccountMeta::new(pda(b"buffer", &program), false),
            AccountMeta::new(pda(b"delegation", &DELEGATION), false),
            AccountMeta::new(pda(b"delegation-metadata", &DELEGATION), false),
            AccountMeta::new_readonly(SYSTEM, false),
            AccountMeta::new_readonly(DELEGATION, false),
            AccountMeta::new_readonly(validator, false),
        ];
        self.wallet_send(0, DELEGATE, &[], accounts)
    }

    fn send(
        &mut self,
        target: TransactionTarget,
        signer: &Keypair,
        ix: u64,
        data: &[u8],
        accounts: Vec<AccountMeta>,
    ) -> Sent {
        let instruction = Instruction {
            program_id: self.program,
            accounts,
            data: [&ix.to_le_bytes()[..], data].concat(),
        };
        let message = Message::new(&[instruction], Some(&signer.pubkey()));
        let tx = Transaction::new(&[signer], message, self.svm.latest_blockhash_for(target));
        let result = self.svm.send_transaction_to(target, tx);
        self.svm.expire_blockhash_for(target);
        result.map(|_| ()).map_err(|failed| format!("{:?} {:#?}", failed.err, failed.meta.logs))
    }

    fn wallet_send(&mut self, seat: usize, ix: u64, data: &[u8], accounts: Vec<AccountMeta>) -> Sent {
        let signer = self.seats[seat].wallet.insecure_clone();
        self.send(Base, &signer, ix, data, accounts)
    }

    /// A move signed by a session key on the rollup.
    fn act(&mut self, signer: &Keypair, ix: u64, data: &[u8]) -> Sent {
        let accounts = vec![
            AccountMeta::new_readonly(signer.pubkey(), true),
            AccountMeta::new(self.game, false),
        ];
        self.send(Ephemeral, signer, ix, data, accounts)
    }

    fn oracle_accounts(&self, signer: &Keypair, vrf: Address, queue: Address) -> Vec<AccountMeta> {
        let identity = Address::find_program_address(&[b"identity"], &self.program).0;
        vec![
            AccountMeta::new(signer.pubkey(), true),
            AccountMeta::new(self.game, false),
            AccountMeta::new(queue, false),
            AccountMeta::new_readonly(identity, false),
            AccountMeta::new_readonly(vrf, false),
            AccountMeta::new_readonly(SLOT_HASHES, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ]
    }

    /// A move that asks for randomness, then the oracle's answer.
    fn draw(&mut self, signer: &Keypair, ix: u64, data: &[u8]) -> Sent {
        let accounts = self.oracle_accounts(signer, VRF, ER_QUEUE);
        self.send(Ephemeral, signer, ix, data, accounts)?;

        let slot = self.svm.get_sysvar::<Clock>().slot;
        let results = self.svm.warp_to_slot(slot + 1);
        assert_eq!(results.len(), 1);
        assert!(results[0].is_ok(), "callback failed: {:?}", results[0]);
        Ok(())
    }

    fn data(&self, target: TransactionTarget) -> Vec<u8> {
        self.svm.get_account_for(target, &self.game).unwrap().data
    }

    /// Who signs for the current turn: the human also moves the bot.
    fn mover(&self) -> Keypair {
        let turn = self.data(Ephemeral)[TURN] as usize;
        let seat = if self.vs_bot { 0 } else { turn };
        self.seats[seat].session.insecure_clone()
    }

    fn open(vs_bot: bool) -> Self {
        let mut duel = Self::new(vs_bot);
        if !vs_bot {
            duel.join().unwrap();
        }
        let validator = duel.svm.validator_identity();
        duel.delegate(validator).unwrap();
        duel
    }

    fn play(&mut self) {
        let opener = self.seats[0].session.insecure_clone();
        self.draw(&opener, START, &[]).unwrap();

        while self.data(Ephemeral)[PHASE] == DRAFT {
            let pool = &self.data(Ephemeral)[POOL..POOL + 6];
            let index = pool.iter().position(|face| *face != 0).unwrap() as u8;
            let mover = self.mover();
            // Each pick lands on its own slot of the first die.
            let slot = pool.iter().filter(|face| **face == 0).count() as u8;
            self.act(&mover, PICK, &[index, 0, slot]).unwrap();
        }

        while self.data(Ephemeral)[PHASE] == TURN_START {
            let mover = self.mover();
            self.draw(&mover, ROLL, &[]).unwrap();
            assert_eq!(self.data(Ephemeral)[PHASE], CHOOSING);
            self.draw(&mover, COMMIT, &[KEEP]).unwrap();
        }
        assert_eq!(self.data(Ephemeral)[PHASE], FINISHED);
    }

    fn close(&mut self) -> Sent {
        let signer = self.seats[0].session.insecure_clone();
        let accounts = vec![
            AccountMeta::new(signer.pubkey(), true),
            AccountMeta::new(self.game, false),
            AccountMeta::new(MAGIC_CONTEXT, false),
            AccountMeta::new_readonly(MAGIC, false),
        ];
        self.send(Ephemeral, &signer, CLOSE, &[], accounts)
    }

    fn second_wallet(&self) -> Address {
        if self.vs_bot {
            self.house
        } else {
            self.seats[1].wallet.pubkey()
        }
    }

    fn payout_accounts(&self) -> Vec<AccountMeta> {
        vec![
            AccountMeta::new(self.game, false),
            AccountMeta::new(self.vault, false),
            AccountMeta::new(self.seats[0].wallet.pubkey(), false),
            AccountMeta::new(self.second_wallet(), false),
            AccountMeta::new_readonly(SYSTEM, false),
        ]
    }

    /// Settled by a bystander, to show the caller does not matter.
    fn settle(&mut self) -> Sent {
        let crank = Keypair::new();
        self.svm.airdrop(&crank.pubkey(), LAMPORTS_PER_SOL).unwrap();
        let accounts = self.payout_accounts();
        self.send(Base, &crank, SETTLE, &[], accounts)
    }

    fn balance(&self, address: &Address) -> u64 {
        self.svm.get_balance(address).unwrap_or(0)
    }

    fn wait(&mut self, seconds: i64) {
        let mut clock = self.svm.get_sysvar::<Clock>();
        clock.unix_timestamp += seconds;
        self.svm.set_sysvar(&clock);
    }

    fn timeout(&mut self) -> Sent {
        let crank = self.seats[1].wallet.insecure_clone();
        let accounts = vec![AccountMeta::new(self.game, false)];
        self.send(Ephemeral, &crank, CLAIM_TIMEOUT, &[], accounts)
    }
}

fn play_and_settle(vs_bot: bool) {
    let mut duel = Duel::open(vs_bot);
    duel.play();
    let outcome = duel.data(Ephemeral)[OUTCOME];
    let (a, b) = (duel.seats[0].wallet.pubkey(), duel.second_wallet());
    let before = [duel.balance(&a), duel.balance(&b)];

    assert!(duel.settle().is_err(), "money cannot move while the match is delegated");
    duel.close().unwrap();
    duel.settle().unwrap();

    let won = [duel.balance(&a) - before[0], duel.balance(&b) - before[1]];
    let expected = match outcome {
        WIN_A => [2 * STAKE, 0],
        WIN_B => [0, 2 * STAKE],
        DRAW => [STAKE, STAKE],
        other => panic!("no outcome: {other}"),
    };
    assert_eq!(won, expected);
    assert_eq!(duel.balance(&duel.vault), 0);

    assert!(duel.settle().is_err(), "paid twice");
    assert_eq!([duel.balance(&a) - before[0], duel.balance(&b) - before[1]], expected);
}

#[test]
fn a_staked_bot_match_plays_to_the_end_and_pays_the_winner() {
    for _ in 0..3 {
        play_and_settle(true);
    }
}

#[test]
fn a_staked_match_between_two_players_pays_the_winner() {
    play_and_settle(false);
}

#[test]
fn only_the_player_whose_turn_it_is_can_move() {
    let mut duel = Duel::open(false);
    let opener = duel.seats[0].session.insecure_clone();
    duel.draw(&opener, START, &[]).unwrap();
    let turn = duel.data(Ephemeral)[TURN] as usize;
    let waiting = duel.seats[1 - turn].session.insecure_clone();
    let stranger = Keypair::new();
    duel.svm.airdrop(&stranger.pubkey(), LAMPORTS_PER_SOL).unwrap();

    for signer in [waiting, stranger] {
        let error = duel.act(&signer, PICK, &[0, 0, 0]).unwrap_err();
        assert!(error.contains("Custom(2)"), "{error}");
    }
}

#[test]
fn nobody_can_fake_the_randomness() {
    let mut duel = Duel::open(true);
    let player = duel.seats[0].session.insecure_clone();
    let identity = Address::find_program_address(&[b"identity"], &duel.program).0;
    let accounts = vec![
        AccountMeta::new_readonly(identity, false),
        AccountMeta::new(duel.game, false),
    ];

    let error = duel.send(Ephemeral, &player, CALLBACK, &[0; 36], accounts).unwrap_err();

    assert!(error.contains("InvalidSeeds") || error.contains("Signature"), "{error}");
}

#[test]
fn a_player_cannot_pick_who_runs_the_match() {
    let mut duel = Duel::new(true);

    let error = duel.delegate(Address::new_unique()).unwrap_err();

    assert!(error.contains("Custom(7)"), "{error}");
}

#[test]
fn a_silent_player_loses_a_bot_match_even_on_the_bots_turn() {
    let mut duel = Duel::open(true);
    let player = duel.seats[0].session.insecure_clone();
    duel.draw(&player, START, &[]).unwrap();
    assert!(duel.timeout().unwrap_err().contains("Custom(4)"), "too early");

    duel.wait(61);
    duel.timeout().unwrap();

    assert_eq!(duel.data(Ephemeral)[OUTCOME], WIN_B);
}

#[test]
fn cancelling_before_the_match_refunds_both_stakes() {
    let mut duel = Duel::new(false);
    duel.join().unwrap();
    let (a, b) = (duel.seats[0].wallet.pubkey(), duel.seats[1].wallet.pubkey());
    let before = [duel.balance(&a), duel.balance(&b)];

    let accounts = [vec![AccountMeta::new(b, true)], duel.payout_accounts()].concat();
    duel.wallet_send(1, CANCEL, &[], accounts).unwrap();

    // B also paid the fee of its own cancel.
    assert_eq!(duel.balance(&a) - before[0], STAKE);
    assert!(duel.balance(&b) > before[1] + STAKE - 10_000);
    assert_eq!(duel.balance(&duel.vault), 0);
}

#[test]
fn only_the_real_oracle_can_be_asked() {
    let mut duel = Duel::open(true);
    let player = duel.seats[0].session.insecure_clone();

    for (vrf, queue) in [(SYSTEM, ER_QUEUE), (VRF, Address::new_unique())] {
        let mut accounts = duel.oracle_accounts(&player, vrf, queue);
        // Read-only, so the rollup lets the transaction reach the program.
        accounts[2].is_writable = queue == ER_QUEUE;
        let error = duel.send(Ephemeral, &player, START, &[], accounts).unwrap_err();
        assert!(error.contains("Custom(8)"), "{error}");
    }
}

#[test]
fn a_silent_oracle_refunds_the_match_and_retries_do_not_postpone_it() {
    let mut duel = Duel::open(true);
    let player = duel.seats[0].session.insecure_clone();
    duel.draw(&player, START, &[]).unwrap();
    while duel.data(Ephemeral)[PHASE] == DRAFT {
        let index = duel.data(Ephemeral)[POOL..POOL + 6].iter().position(|face| *face != 0).unwrap();
        let mover = duel.mover();
        duel.act(&mover, PICK, &[index as u8, 0, 4]).unwrap();
    }
    // Ask for a roll and never let the oracle answer.
    let mover = duel.mover();
    let accounts = duel.oracle_accounts(&mover, VRF, ER_QUEUE);
    duel.send(Ephemeral, &mover, ROLL, &[], accounts).unwrap();
    assert_eq!(duel.data(Ephemeral)[PHASE], ROLLING);

    duel.wait(61);
    let accounts = duel.oracle_accounts(&player, VRF, ER_QUEUE);
    duel.send(Ephemeral, &player, RETRY, &[], accounts).unwrap();
    assert!(duel.timeout().unwrap_err().contains("Custom(4)"));
    duel.wait(300);
    duel.timeout().unwrap();

    assert_eq!(duel.data(Ephemeral)[OUTCOME], DRAW);
}

#[test]
fn an_open_match_outlives_a_turn_timer() {
    let mut duel = Duel::new(false);
    duel.wait(61);
    let crank = duel.seats[1].wallet.insecure_clone();
    let accounts = [vec![AccountMeta::new(crank.pubkey(), true)], duel.payout_accounts()].concat();

    let error = duel.wallet_send(1, CANCEL, &[], accounts).unwrap_err();

    assert!(error.contains("Custom(2)"), "{error}");
}

#[test]
fn sending_lamports_ahead_does_not_block_a_match() {
    let mut duel = Duel::new(true);
    let creator = duel.seats[0].wallet.pubkey();
    let id = 2u64.to_le_bytes();
    let game = Address::find_program_address(&[b"match", creator.as_ref(), &id], &duel.program).0;
    duel.svm.airdrop(&game, 1_000_000).unwrap();
    let vault = Address::find_program_address(&[b"vault", game.as_ref()], &duel.program).0;

    let data = [&id[..], &STAKE.to_le_bytes(), &[0; 32], &[1]].concat();
    let accounts = vec![
        AccountMeta::new(creator, true),
        AccountMeta::new(game, false),
        AccountMeta::new(vault, false),
        AccountMeta::new(duel.house, false),
        AccountMeta::new_readonly(SYSTEM, false),
    ];

    duel.wallet_send(0, CREATE, &data, accounts).unwrap();
}
