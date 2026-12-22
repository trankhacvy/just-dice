use dice_duel_svm_tests::{load_delegation, DELEGATION};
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
const TICK: u64 = 13;
const FUND: u64 = 14;
const WITHDRAW: u64 = 15;
const REQUEST_RESCUE: u64 = 16;
const RESCUE: u64 = 17;
const CLOSE_MATCH: u64 = 18;
const WITHDRAW_FEES: u64 = 19;
const ENQUEUE: u64 = 20;

/// How long after its end a match waits for its validator, and how long the
/// delegation program then waits for the answer to a request.
const RESCUE_MARGIN_SECONDS: i64 = 30 * 60;
const REQUEST_SLOTS: u64 = 9_000;
/// Delegation program accounts, by seed.
const REQUEST: &[u8] = b"undelegation-request";
const RECORD: &[u8] = b"delegation";
const METADATA: &[u8] = b"delegation-metadata";
const COMMIT_STATE: &[u8] = b"state-diff";
const COMMIT_RECORD: &[u8] = b"commit-state-record";
/// Delegation program instructions of the validator.
const COMMIT_STATE_IX: u64 = 1;
const FINALIZE: u64 = 2;
/// And the two only a match of this program can sign.
const REQUEST_UNDELEGATION: u64 = 26;
const ROLLBACK: u64 = 27;
/// The delegation program's `UndelegationRequestNotExpired`.
const NOT_EXPIRED: &str = "Custom(51)";
/// Positions in the accounts of `rescue`.
const AT_PROGRAM: usize = 1;
const AT_HOUSE: usize = 2;
const AT_REQUEST: usize = 3;
const AT_COMMIT_STATE: usize = 8;
const AT_REIMBURSEMENT: usize = 10;
const AT_VAULT: usize = 11;
const AT_WALLET_A: usize = 12;
const AT_WALLET_B: usize = 13;
const SIGNATURE_FEE: u64 = 5_000;
/// How long a lobby or an unstarted match waits, and how long a match may run.
const LOBBY_SECONDS: i64 = 15 * 60;
const MATCH_SECONDS: i64 = 90 * 60;
const TOO_LATE: &str = "Custom(9)";
/// How long a delegated match waits for its creator to start it.
const QUEUED_START_SECONDS: i64 = 60;
const INVITED_START_SECONDS: i64 = 5 * 60;
/// An entry this old may be replaced.
const STALE_SECONDS: i64 = 120;
/// What the house pays for a queue: the rent of 40 bytes, at 6,960 lamports a byte with 128 bytes of overhead.
const QUEUE_LEN: usize = 40;
const QUEUE_RENT: u64 = (128 + QUEUE_LEN as u64) * 6_960;
/// The stakes that have a queue.
const TIER_STAKE: u64 = 2 * STAKE;
const NOT_A_TIER: u64 = 60_000_000;
const ALL_ZERO: Address = Address::new_from_array([0; 32]);
/// What a purse starts with.
const DEPOSIT: u64 = LAMPORTS_PER_SOL / 2;

/// Ephemeral slots in one second.
const SLOTS_PER_SECOND: u64 = 20;
const DEVNET_VALIDATOR: Address = address!("MAS1Dt9qreoRMQ14YQuhg8UTZMMzDdKhmkZMECCzk57");

const STAKE: u64 = LAMPORTS_PER_SOL / 20;
/// What each player also pays for the rollup session, and the share of a pot a win pays.
const MATCH_COST: u64 = 1_500_000;
const FEE: u64 = STAKE * 2 * 500 / 10_000;
const KEEP: u8 = 255;

// Offsets into the match account.
const PHASE: usize = 0;
const OUTCOME: usize = 1;
const TURN: usize = 2;
const QUEUED: usize = 27;
const SETTLED: usize = 28;
const DEADLINE: usize = 46;
const ENDS_AT: usize = 230;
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
    purse: Address,
}

/// Which of the two program builds that `make test` leaves behind.
enum Build {
    /// Takes the local validator too.
    Test,
    /// What gets deployed.
    Deploy,
}

struct Duel {
    svm: MagicSVM,
    program: Address,
    seats: [Seat; 2],
    game: Address,
    vault: Address,
    house: Address,
}

type Sent = Result<(), String>;

/// The treasury authority of a test build.
fn authority() -> Keypair {
    Keypair::new_from_array([7; 32])
}

impl Duel {
    fn new() -> Self {
        Self::with_build(Build::Test)
    }

    fn with_build(build: Build) -> Self {
        let mut svm = MagicSVM::new();
        load_delegation(&mut svm);
        let program = Address::new_unique();
        let dir = match build {
            Build::Test => "test-deploy",
            Build::Deploy => "deploy",
        };
        let so = format!(
            "{}/../target/{dir}/dice_duel.so",
            env!("CARGO_MANIFEST_DIR")
        );
        svm.add_program_from_file(program, so)
            .expect("run make test first");

        let seats = [(); 2].map(|_| {
            let wallet = Keypair::new();
            let owner = wallet.pubkey();
            let purse = Address::find_program_address(&[b"purse", owner.as_ref()], &program).0;
            Seat {
                wallet,
                session: Keypair::new(),
                purse,
            }
        });
        for seat in &seats {
            svm.airdrop(&seat.wallet.pubkey(), LAMPORTS_PER_SOL)
                .unwrap();
            svm.airdrop(&seat.session.pubkey(), LAMPORTS_PER_SOL)
                .unwrap();
        }
        let house = Address::find_program_address(&[b"house"], &program).0;
        svm.airdrop(&house, LAMPORTS_PER_SOL).unwrap();

        let creator = seats[0].purse;
        let game = Address::find_program_address(
            &[b"match", creator.as_ref(), &1u64.to_le_bytes()],
            &program,
        )
        .0;
        let vault = Address::find_program_address(&[b"vault", game.as_ref()], &program).0;

        let mut duel = Duel {
            svm,
            program,
            seats,
            game,
            vault,
            house,
        };
        for seat in 0..2 {
            let session = duel.seats[seat].session.pubkey();
            duel.fund(seat, seat, &session).unwrap();
            let purse = duel.seats[seat].purse;
            duel.svm.airdrop(&purse, DEPOSIT).unwrap();
        }
        duel.create(0, 1).unwrap();
        duel
    }

    /// `signer` sets the session of the purse of `seat`, with no limit.
    fn fund(&mut self, signer: usize, seat: usize, session: &Address) -> Sent {
        self.fund_with(signer, seat, session, u64::MAX, u64::MAX)
    }

    fn fund_with(
        &mut self,
        signer: usize,
        seat: usize,
        session: &Address,
        expires_at: u64,
        budget: u64,
    ) -> Sent {
        let data = [
            &session.to_bytes()[..],
            &expires_at.to_le_bytes(),
            &budget.to_le_bytes(),
        ]
        .concat();
        let accounts = vec![
            AccountMeta::new(self.seats[signer].wallet.pubkey(), true),
            AccountMeta::new(self.seats[seat].purse, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        self.wallet_send(signer, FUND, &data, accounts)
    }

    fn withdraw(&mut self, signer: usize, seat: usize, lamports: u64) -> Sent {
        let accounts = vec![
            AccountMeta::new(self.seats[signer].wallet.pubkey(), true),
            AccountMeta::new(self.seats[seat].purse, false),
        ];
        self.wallet_send(signer, WITHDRAW, &lamports.to_le_bytes(), accounts)
    }

    /// The match of seat 0 with this id, staked by `signer`'s session.
    fn create(&mut self, signer: usize, id: u64) -> Sent {
        self.create_full(signer, id, STAKE)
    }

    fn create_full(&mut self, signer: usize, id: u64, stake: u64) -> Sent {
        self.create_raw(signer, 0, id, stake, Address::default())
    }

    /// A match of seat `owner`, staked by the session of seat `signer`.
    fn create_raw(
        &mut self,
        signer: usize,
        owner: usize,
        id: u64,
        stake: u64,
        guest: Address,
    ) -> Sent {
        let purse = self.seats[owner].purse;
        let game = self.game_of(owner, id);
        let vault = Address::find_program_address(&[b"vault", game.as_ref()], &self.program).0;
        let data = [
            &id.to_le_bytes()[..],
            &stake.to_le_bytes(),
            guest.as_ref(),
        ]
        .concat();
        let accounts = vec![
            AccountMeta::new(self.seats[signer].session.pubkey(), true),
            AccountMeta::new(purse, false),
            AccountMeta::new(game, false),
            AccountMeta::new(vault, false),
            AccountMeta::new(self.house, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        self.session_send(signer, CREATE, &data, accounts)
    }

    fn game_of(&self, owner: usize, id: u64) -> Address {
        let purse = self.seats[owner].purse;
        Address::find_program_address(&[b"match", purse.as_ref(), &id.to_le_bytes()], &self.program).0
    }

    /// A second creator: seat 1 opens a match of its own.
    fn rival(&mut self, id: u64, stake: u64) -> Address {
        self.create_raw(1, 1, id, stake, Address::default()).unwrap();
        self.game_of(1, id)
    }

    fn join(&mut self) -> Sent {
        let accounts = vec![
            AccountMeta::new(self.seats[1].session.pubkey(), true),
            AccountMeta::new(self.seats[1].purse, false),
            AccountMeta::new(self.game, false),
            AccountMeta::new(self.vault, false),
        ];
        self.session_send(1, JOIN, &STAKE.to_le_bytes(), accounts)
    }

    /// Seat 0's match with its second seat kept for `guest`. Later calls act on it.
    fn keep_seat(&mut self, id: u64, guest: Address) {
        self.create_raw(0, 0, id, STAKE, guest).unwrap();
        self.game = self.game_of(0, id);
        self.vault = Address::find_program_address(&[b"vault", self.game.as_ref()], &self.program).0;
    }

    /// Seat 1 joins, naming `key` as the guest key. Signed by it or not.
    fn join_with(&mut self, stake: u64, key: &Keypair, signed: bool) -> Sent {
        let session = self.seats[1].session.insecure_clone();
        let instruction = Instruction {
            program_id: self.program,
            accounts: vec![
                AccountMeta::new(session.pubkey(), true),
                AccountMeta::new(self.seats[1].purse, false),
                AccountMeta::new(self.game, false),
                AccountMeta::new(self.vault, false),
                AccountMeta::new_readonly(key.pubkey(), signed),
            ],
            data: [&JOIN.to_le_bytes()[..], &stake.to_le_bytes()].concat(),
        };
        let message = Message::new(&[instruction], Some(&session.pubkey()));
        let blockhash = self.svm.latest_blockhash_for(Base);
        let mut tx = Transaction::new_unsigned(message);
        if signed {
            tx.sign(&[&session, key], blockhash);
        } else {
            tx.sign(&[&session], blockhash);
        }
        self.deliver(Base, tx)
    }

    fn session_send(
        &mut self,
        seat: usize,
        ix: u64,
        data: &[u8],
        accounts: Vec<AccountMeta>,
    ) -> Sent {
        let signer = self.seats[seat].session.insecure_clone();
        self.send(Base, &signer, ix, data, accounts)
    }

    fn delegate(&mut self, validator: Address) -> Sent {
        let accounts = self.delegate_accounts(validator);
        self.session_send(0, DELEGATE, &[], accounts)
    }

    fn delegate_accounts(&self, validator: Address) -> Vec<AccountMeta> {
        let (game, program) = (self.game, self.program);
        let pda = |seed: &[u8], owner: &Address| {
            Address::find_program_address(&[seed, game.as_ref()], owner).0
        };
        vec![
            AccountMeta::new(self.seats[0].session.pubkey(), true),
            AccountMeta::new(game, false),
            AccountMeta::new_readonly(program, false),
            AccountMeta::new(pda(b"buffer", &program), false),
            AccountMeta::new(pda(b"delegation", &DELEGATION), false),
            AccountMeta::new(pda(b"delegation-metadata", &DELEGATION), false),
            AccountMeta::new_readonly(SYSTEM, false),
            AccountMeta::new_readonly(DELEGATION, false),
            AccountMeta::new_readonly(validator, false),
            AccountMeta::new(self.house, false),
        ]
    }

    /// Who the delegation program returns its deposit to.
    fn rent_payer(&self) -> Address {
        let seeds: &[&[u8]] = &[b"delegation-metadata", self.game.as_ref()];
        let metadata = Address::find_program_address(seeds, &DELEGATION).0;
        let data = self.svm.get_account(&metadata).unwrap().data;

        // The last field of the metadata.
        Address::try_from(&data[data.len() - 32..]).unwrap()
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
        self.deliver(target, tx)
    }

    fn deliver(&mut self, target: TransactionTarget, tx: Transaction) -> Sent {
        let result = self.svm.send_transaction_to(target, tx);
        self.svm.expire_blockhash_for(target);
        result
            .map(|_| ())
            .map_err(|failed| format!("{:?} {:#?}", failed.err, failed.meta.logs))
    }

    fn wallet_send(
        &mut self,
        seat: usize,
        ix: u64,
        data: &[u8],
        accounts: Vec<AccountMeta>,
    ) -> Sent {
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
        let mut accounts = self.oracle_accounts(signer, VRF, ER_QUEUE);
        if ix == START {
            accounts.extend(self.crank_accounts());
        }
        self.send(Ephemeral, signer, ix, data, accounts)?;
        self.advance(1);
        Ok(())
    }

    fn crank_accounts(&self) -> Vec<AccountMeta> {
        vec![
            AccountMeta::new(MAGIC_CONTEXT, false),
            AccountMeta::new_readonly(MAGIC, false),
            AccountMeta::new_readonly(self.program, false),
        ]
    }

    /// Runs whatever the rollup has due: oracle callbacks and cranks.
    fn advance(&mut self, slots: u64) {
        let slot = self.svm.get_sysvar::<Clock>().slot;
        for result in self.svm.warp_to_slot(slot + slots) {
            // A crank that outlives its match fails until the rollup drops it.
            // magicsvm also delegates the match again when the payout writes it.
            if !self.settled() {
                assert!(result.is_ok(), "scheduled transaction failed: {result:?}");
            }
        }
    }

    fn pass(&mut self, seconds: u64) {
        for _ in 0..seconds {
            self.wait(1);
            self.advance(SLOTS_PER_SECOND);
        }
    }

    /// Paid out on Solana.
    fn settled(&self) -> bool {
        self.data(Base)[SETTLED] == 1
    }

    fn ends_at(&self) -> u64 {
        u64::from_le_bytes(
            self.data(Ephemeral)[ENDS_AT..ENDS_AT + 8]
                .try_into()
                .unwrap(),
        )
    }

    /// Plays on until the given seat has the move.
    fn until_turn(&mut self, seat: u8) {
        while self.data(Ephemeral)[TURN] != seat {
            self.pick();
        }
    }

    fn tick(&mut self) -> Sent {
        let identity = Address::find_program_address(&[b"identity"], &self.program).0;
        let mut accounts = vec![
            AccountMeta::new(self.game, false),
            AccountMeta::new(ER_QUEUE, false),
            AccountMeta::new_readonly(identity, false),
            AccountMeta::new_readonly(VRF, false),
            AccountMeta::new_readonly(SLOT_HASHES, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        accounts.extend(self.crank_accounts());
        let bystander = Keypair::new();
        self.svm
            .airdrop(&bystander.pubkey(), LAMPORTS_PER_SOL)
            .unwrap();
        self.send(Ephemeral, &bystander, TICK, &[], accounts)
    }

    fn data(&self, target: TransactionTarget) -> Vec<u8> {
        self.svm.get_account_for(target, &self.game).unwrap().data
    }

    /// Who signs for the current turn.
    fn mover(&self) -> Keypair {
        let turn = self.data(Ephemeral)[TURN] as usize;
        self.seats[turn].session.insecure_clone()
    }

    fn open() -> Self {
        let mut duel = Self::new();
        duel.join().unwrap();
        let validator = duel.svm.validator_identity();
        duel.delegate(validator).unwrap();
        duel
    }

    fn start(&mut self) {
        let opener = self.seats[0].session.insecure_clone();
        self.draw(&opener, START, &[]).unwrap();
    }

    /// Picks the first face offered, onto the next free slot of the first die.
    fn pick(&mut self) {
        let pool = &self.data(Ephemeral)[POOL..POOL + 6];
        let index = pool.iter().position(|face| *face != 0).unwrap() as u8;
        let slot = pool.iter().filter(|face| **face == 0).count() as u8;
        let mover = self.mover();
        self.act(&mover, PICK, &[index, 0, slot]).unwrap();
    }

    /// Plays every move.
    fn play(&mut self) {
        self.start();

        while !self.settled() && self.data(Ephemeral)[PHASE] != FINISHED {
            let mover = self.mover();
            match self.data(Ephemeral)[PHASE] {
                DRAFT => self.pick(),
                TURN_START => self.draw(&mover, ROLL, &[]).unwrap(),
                CHOOSING => self.draw(&mover, COMMIT, &[KEEP]).unwrap(),
                other => panic!("stuck in phase {other}"),
            }
        }
    }

    /// Both stakes and both costs left the vault: the winner took the pot minus the fee,
    /// the treasury the fee, the house the costs.
    fn assert_paid_out(&self, before: [u64; 2]) {
        let outcome = self.data(Base)[OUTCOME];
        let (a, b) = (self.seats[0].purse, self.second_wallet());
        let won = [self.balance(&a) - before[0], self.balance(&b) - before[1]];
        let (expected, fee) = match outcome {
            WIN_A => ([2 * STAKE - FEE, 0], FEE),
            WIN_B => ([0, 2 * STAKE - FEE], FEE),
            DRAW => ([STAKE, STAKE], 0),
            other => panic!("no outcome: {other}"),
        };

        assert!(self.settled(), "not paid out");
        assert_eq!(won, expected);
        assert_eq!(self.balance(&self.treasury()), fee);
        assert_eq!(self.balance(&self.vault), 0);
    }

    fn balances(&self) -> [u64; 2] {
        let a = self.seats[0].purse;
        [self.balance(&a), self.balance(&self.second_wallet())]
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
        self.seats[1].purse
    }

    fn payout_accounts(&self) -> Vec<AccountMeta> {
        vec![
            AccountMeta::new(self.game, false),
            AccountMeta::new(self.vault, false),
            AccountMeta::new(self.seats[0].purse, false),
            AccountMeta::new(self.second_wallet(), false),
            AccountMeta::new_readonly(SYSTEM, false),
        ]
    }

    /// The authority of a test build, whose key the tests hold.
    fn withdraw_fees(&mut self, signer: &Keypair, to: Address, lamports: u64) -> Sent {
        let accounts = vec![
            AccountMeta::new(signer.pubkey(), true),
            AccountMeta::new(self.treasury(), false),
            AccountMeta::new(to, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        self.send(Base, signer, WITHDRAW_FEES, &lamports.to_le_bytes(), accounts)
    }

    fn treasury(&self) -> Address {
        Address::find_program_address(&[b"treasury"], &self.program).0
    }

    /// What `settle` takes: the payout accounts, then who gets the rest.
    fn settle_accounts(&self) -> Vec<AccountMeta> {
        let mut accounts = self.payout_accounts();
        accounts.push(AccountMeta::new(self.house, false));
        accounts.push(AccountMeta::new(self.treasury(), false));
        accounts
    }

    /// Settled by a bystander, to show the caller does not matter.
    fn settle(&mut self) -> Sent {
        let crank = Keypair::new();
        self.svm.airdrop(&crank.pubkey(), LAMPORTS_PER_SOL).unwrap();
        let accounts = self.settle_accounts();
        self.send(Base, &crank, SETTLE, &[], accounts)
    }

    /// A match that never left Solana, cancelled and refunded. The test chain does not
    /// hand a delegated match back to the program, so this is the paid match it can hold.
    fn cancel_by_hand(&mut self) {
        self.join().unwrap();
        let signer = self.seats[0].session.pubkey();
        let accounts = [vec![AccountMeta::new(signer, true)], self.payout_accounts()].concat();
        self.session_send(0, CANCEL, &[], accounts).unwrap();
    }

    /// Closed by a bystander: only the house can receive the rent.
    fn close_match_to(&mut self, house: Address) -> Sent {
        let crank = Keypair::new();
        self.svm.airdrop(&crank.pubkey(), LAMPORTS_PER_SOL).unwrap();
        let accounts = vec![
            AccountMeta::new(self.game, false),
            AccountMeta::new(house, false),
        ];
        self.send(Base, &crank, CLOSE_MATCH, &[], accounts)
    }

    fn balance(&self, address: &Address) -> u64 {
        self.svm.get_balance(address).unwrap_or(0)
    }

    fn wait(&mut self, seconds: i64) {
        let mut clock = self.svm.get_sysvar::<Clock>();
        clock.unix_timestamp += seconds;
        self.svm.set_sysvar(&clock);
    }

    fn dlp_pda(&self, seed: &[u8]) -> Address {
        Address::find_program_address(&[seed, self.game.as_ref()], &DELEGATION).0
    }

    /// The validator is gone, and what only it held with it. Nothing may move the
    /// rollup after this. magicsvm would copy its rollup state onto Solana at a
    /// rollback, which a dead validator cannot do.
    fn kill_validator(&mut self) {
        let rollup = self.svm.ephemeral_mut();
        rollup.set_account(self.game, Default::default()).unwrap();
    }

    /// Slots pass on Solana with no validator there to run cranks.
    fn skip_slots(&mut self, slots: u64) {
        let mut clock = self.svm.get_sysvar::<Clock>();
        clock.slot += slots;
        self.svm.set_sysvar(&clock);
    }

    /// The validator proposes a finished match on Solana.
    fn commit_result(&mut self, outcome: u8) {
        let mut account = self.svm.get_account(&self.game).unwrap();
        account.data[PHASE] = FINISHED;
        account.data[OUTCOME] = outcome;
        let args = [
            &1u64.to_le_bytes()[..],
            &account.lamports.to_le_bytes(),
            // Stays delegated.
            &[0],
            &(account.data.len() as u32).to_le_bytes(),
            &account.data,
        ]
        .concat();
        let config =
            Address::find_program_address(&[b"p-conf", self.program.as_ref()], &DELEGATION).0;

        self.as_validator(
            COMMIT_STATE_IX,
            &args,
            vec![
                AccountMeta::new_readonly(self.game, false),
                AccountMeta::new(self.dlp_pda(COMMIT_STATE), false),
                AccountMeta::new(self.dlp_pda(COMMIT_RECORD), false),
                AccountMeta::new_readonly(self.dlp_pda(RECORD), false),
                AccountMeta::new(self.dlp_pda(METADATA), false),
                AccountMeta::new_readonly(self.fees_vault(), false),
                AccountMeta::new_readonly(config, false),
                AccountMeta::new_readonly(SYSTEM, false),
            ],
        );
    }

    fn finalize_commit(&mut self) {
        let accounts = vec![
            AccountMeta::new(self.game, false),
            AccountMeta::new(self.dlp_pda(COMMIT_STATE), false),
            AccountMeta::new(self.dlp_pda(COMMIT_RECORD), false),
            AccountMeta::new(self.dlp_pda(RECORD), false),
            AccountMeta::new(self.dlp_pda(METADATA), false),
            AccountMeta::new(self.fees_vault(), false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        self.as_validator(FINALIZE, &[], accounts);
    }

    fn fees_vault(&self) -> Address {
        let validator = self.svm.validator_identity();
        Address::find_program_address(&[b"v-fees-vault", validator.as_ref()], &DELEGATION).0
    }

    /// A delegation program instruction signed by the validator.
    fn as_validator(&mut self, ix: u64, data: &[u8], accounts: Vec<AccountMeta>) {
        let validator = self.svm.validator_keypair().insecure_clone();
        let instruction = Instruction {
            program_id: DELEGATION,
            accounts: [vec![AccountMeta::new(validator.pubkey(), true)], accounts].concat(),
            data: [&ix.to_le_bytes()[..], data].concat(),
        };
        let message = Message::new(&[instruction], Some(&validator.pubkey()));
        let tx = Transaction::new(&[&validator], message, self.svm.latest_blockhash());
        self.svm.send_transaction(tx).unwrap();
        self.svm.expire_blockhash();
    }

    /// A delegation program instruction signed by a player alone.
    fn as_player(&mut self, ix: u64, accounts: Vec<AccountMeta>) -> Sent {
        let player = self.seats[0].session.insecure_clone();
        let instruction = Instruction {
            program_id: DELEGATION,
            accounts,
            data: ix.to_le_bytes().to_vec(),
        };
        let message = Message::new(&[instruction], Some(&player.pubkey()));
        let tx = Transaction::new(&[&player], message, self.svm.latest_blockhash());
        let result = self.svm.send_transaction(tx);
        self.svm.expire_blockhash();
        result
            .map(|_| ())
            .map_err(|failed| format!("{:?}", failed.err))
    }

    fn request_accounts(&self) -> Vec<AccountMeta> {
        vec![
            AccountMeta::new(self.game, false),
            AccountMeta::new_readonly(self.program, false),
            AccountMeta::new(self.house, false),
            AccountMeta::new(self.dlp_pda(REQUEST), false),
            AccountMeta::new(self.dlp_pda(RECORD), false),
            AccountMeta::new(self.dlp_pda(METADATA), false),
            AccountMeta::new_readonly(SYSTEM, false),
            AccountMeta::new_readonly(DELEGATION, false),
        ]
    }

    fn rescue_accounts(&self) -> Vec<AccountMeta> {
        let mut accounts = self.request_accounts();
        accounts.extend([
            AccountMeta::new(self.dlp_pda(COMMIT_STATE), false),
            AccountMeta::new(self.dlp_pda(COMMIT_RECORD), false),
            AccountMeta::new(self.house, false),
            AccountMeta::new(self.vault, false),
            AccountMeta::new(self.seats[0].purse, false),
            AccountMeta::new(self.second_wallet(), false),
            AccountMeta::new(self.treasury(), false),
        ]);
        accounts
    }

    /// Sent by a bystander, to show the caller does not matter.
    fn anyone(&mut self, ix: u64, accounts: Vec<AccountMeta>) -> Sent {
        let bystander = Keypair::new();
        self.svm
            .airdrop(&bystander.pubkey(), LAMPORTS_PER_SOL)
            .unwrap();
        self.send(Base, &bystander, ix, &[], accounts)
    }

    fn request_rescue(&mut self) -> Sent {
        let accounts = self.request_accounts();
        self.anyone(REQUEST_RESCUE, accounts)
    }

    fn rescue(&mut self) -> Sent {
        let accounts = self.rescue_accounts();
        self.anyone(RESCUE, accounts)
    }

    /// A match that stopped moving mid draft, with its validator gone.
    fn stranded() -> Self {
        let mut duel = Self::open();
        duel.start();
        duel.until_turn(0);
        duel.pick();
        duel.kill_validator();
        duel
    }

    /// Past everything a rescue waits for.
    fn request_and_wait(&mut self) {
        self.wait(MATCH_SECONDS + RESCUE_MARGIN_SECONDS + 1);
        self.request_rescue().unwrap();
        self.skip_slots(REQUEST_SLOTS);
    }

    fn exists(&self, address: &Address) -> bool {
        self.balance(address) > 0
    }

    fn queue_of(&self, stake: u64) -> Address {
        Address::find_program_address(&[b"queue", &stake.to_le_bytes()], &self.program).0
    }

    /// The match a queue names and when it was queued. All zeros while it is empty.
    fn entry(&self, stake: u64) -> (Address, u64) {
        let data = match self.svm.get_account(&self.queue_of(stake)) {
            Some(account) if account.data.len() == QUEUE_LEN => account.data,
            _ => return (ALL_ZERO, 0),
        };
        let at = u64::from_le_bytes(data[32..].try_into().unwrap());

        (Address::try_from(&data[..32]).unwrap(), at)
    }

    fn data_of(&self, game: &Address) -> Vec<u8> {
        self.svm.get_account(game).unwrap().data
    }

    fn now(&self) -> u64 {
        self.svm.get_sysvar::<Clock>().unix_timestamp as u64
    }

    fn field(&self, game: &Address, at: usize) -> u64 {
        let data = self.svm.get_account(game).unwrap().data;
        u64::from_le_bytes(data[at..at + 8].try_into().unwrap())
    }

    fn enqueue_raw(&mut self, signer: usize, game: Address, queue: Address, queued: Address) -> Sent {
        let accounts = vec![
            AccountMeta::new(self.seats[signer].session.pubkey(), true),
            AccountMeta::new(game, false),
            AccountMeta::new(queue, false),
            AccountMeta::new_readonly(queued, false),
            AccountMeta::new(self.house, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        self.session_send(signer, ENQUEUE, &[], accounts)
    }

    /// What a client sends: the queue of the stake, and the match it names now.
    fn enqueue(&mut self, signer: usize, game: Address) -> Sent {
        let (head, _) = self.entry(STAKE);
        let queued = if head == ALL_ZERO { game } else { head };
        self.enqueue_raw(signer, game, self.queue_of(STAKE), queued)
    }

    /// The match of seat 0 went through the queue, a rival joined and it is delegated.
    fn queued_open() -> Self {
        let mut duel = Self::new();
        duel.enqueue(0, duel.game).unwrap();
        duel.join().unwrap();
        let validator = duel.svm.validator_identity();
        duel.delegate(validator).unwrap();
        duel
    }

    /// The match of seat 0 waits in the queue and seat 1 has one of its own.
    fn queue_with_rival() -> (Self, Address) {
        let mut duel = Self::new();
        duel.enqueue(0, duel.game).unwrap();
        let rival = duel.rival(7, STAKE);
        (duel, rival)
    }

    /// Seat 0 cancels its match while nobody has joined.
    fn cancel_alone(&mut self) {
        let purse = self.seats[0].purse;
        let accounts = vec![
            AccountMeta::new(self.seats[0].session.pubkey(), true),
            AccountMeta::new(self.game, false),
            AccountMeta::new(self.vault, false),
            AccountMeta::new(purse, false),
            AccountMeta::new(purse, false),
            AccountMeta::new_readonly(SYSTEM, false),
        ];
        self.session_send(0, CANCEL, &[], accounts).unwrap();
    }

    /// Ends the queued match with nobody having started it.
    fn assert_draw_after(&mut self, seconds: i64) {
        let before = self.balances();
        self.wait(seconds);
        self.timeout().unwrap();

        self.close().unwrap();
        self.settle().unwrap();

        assert_eq!(self.data(Base)[OUTCOME], DRAW);
        self.assert_paid_out(before);
    }

    fn timeout(&mut self) -> Sent {
        let crank = self.seats[1].wallet.insecure_clone();
        let accounts = vec![AccountMeta::new(self.game, false)];
        self.send(Ephemeral, &crank, CLAIM_TIMEOUT, &[], accounts)
    }
}

fn play_to_the_payout() {
    let mut duel = Duel::open();
    let before = duel.balances();
    duel.play();

    duel.pass(3);

    duel.assert_paid_out(before);
    assert!(duel.settle().is_err(), "paid twice");
}

#[test]
fn a_win_pays_the_house_both_match_costs() {
    let mut duel = Duel::open();
    let house = duel.balance(&duel.house);
    let before = duel.balances();
    duel.play();
    duel.pass(3);

    duel.assert_paid_out(before);

    assert_eq!(duel.balance(&duel.house), house + 2 * MATCH_COST);
}

#[test]
fn a_stray_transfer_into_the_vault_changes_no_payout() {
    let mut duel = Duel::open();
    let house = duel.balance(&duel.house);
    let before = duel.balances();
    duel.svm.airdrop(&duel.vault, 1_000_000).unwrap();
    duel.play();
    duel.pass(3);

    // The winner and the treasury get exactly their share. The extra goes to the house.
    duel.assert_paid_out(before);

    assert_eq!(duel.balance(&duel.house), house + 2 * MATCH_COST + 1_000_000);
}

#[test]
fn only_the_authority_takes_fees_out_and_never_below_rent() {
    let mut duel = Duel::open();
    duel.play();
    duel.pass(3);
    let fees = duel.balance(&duel.treasury());
    assert_eq!(fees, FEE);
    let keep = 890_880;
    let dest = Address::new_unique();
    let thief = Keypair::new();
    duel.svm.airdrop(&thief.pubkey(), LAMPORTS_PER_SOL).unwrap();

    let error = duel.withdraw_fees(&thief, dest, 1).unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");
    let authority = authority();
    duel.svm.airdrop(&authority.pubkey(), LAMPORTS_PER_SOL).unwrap();
    assert!(duel.withdraw_fees(&authority, dest, fees - keep + 1).is_err());

    duel.withdraw_fees(&authority, dest, fees - keep).unwrap();

    assert_eq!(duel.balance(&duel.treasury()), keep);
    assert_eq!(duel.balance(&dest), fees - keep);
}

#[test]
fn a_stake_below_the_minimum_is_refused() {
    let mut duel = Duel::new();

    let error = duel.create_full(0, 2, STAKE - 1).unwrap_err();

    assert!(error.contains("Custom(3)"), "{error}");
}

#[test]
fn a_purse_must_cover_the_match_cost_too() {
    let mut duel = Duel::new();
    let held = duel.balance(&duel.seats[0].purse);
    let rent = held - (DEPOSIT - STAKE - MATCH_COST);
    // Enough for the stake, short of the cost by one lamport.
    duel.withdraw(0, 0, held - rent - STAKE - MATCH_COST + 1).unwrap();

    let error = duel.create(0, 2).unwrap_err();

    assert!(error.contains("InsufficientFunds"), "{error}");
}

#[test]
fn a_match_between_two_players_pays_the_winner() {
    play_to_the_payout();
}

#[test]
fn a_finished_match_can_still_be_closed_and_settled_by_hand() {
    let mut duel = Duel::open();
    let before = duel.balances();
    duel.start();
    // No slot passes, so the crank does not get to it first.
    duel.wait(61);
    duel.timeout().unwrap();
    assert!(
        duel.settle().is_err(),
        "money cannot move while the match is delegated"
    );

    duel.close().unwrap();
    duel.settle().unwrap();

    duel.assert_paid_out(before);
}

#[test]
fn a_settled_match_is_closed_and_its_rent_goes_back_to_the_house() {
    let mut duel = Duel::new();
    duel.cancel_by_hand();
    assert!(duel.settled());
    let rent = duel.balance(&duel.game);
    let house = duel.balance(&duel.house);

    duel.close_match_to(duel.house).unwrap();

    assert_eq!(duel.balance(&duel.game), 0);
    assert_eq!(duel.balance(&duel.house), house + rent);
    assert!(duel.close_match_to(duel.house).is_err(), "closed twice");
}

#[test]
fn only_a_paid_match_can_be_closed() {
    let mut duel = Duel::new();
    duel.join().unwrap();
    let rent = duel.balance(&duel.game);

    // Staked and waiting to start.
    let error = duel.close_match_to(duel.house).unwrap_err();
    assert!(error.contains("Custom(0)"), "{error}");

    // Delegated.
    let validator = duel.svm.validator_identity();
    duel.delegate(validator).unwrap();
    assert!(duel.close_match_to(duel.house).is_err());
    assert_eq!(duel.balance(&duel.game), rent);
}

#[test]
fn a_closed_match_pays_only_the_house() {
    let mut duel = Duel::new();
    duel.cancel_by_hand();
    let rent = duel.balance(&duel.game);

    for wrong in [duel.seats[0].purse, duel.seats[0].wallet.pubkey(), duel.vault] {
        let error = duel.close_match_to(wrong).unwrap_err();
        assert!(error.contains("InvalidSeeds"), "{error}");
    }

    assert_eq!(duel.balance(&duel.game), rent);
}

#[test]
fn a_rescued_match_can_be_closed_too() {
    let mut duel = Duel::stranded();
    duel.request_and_wait();
    duel.rescue().unwrap();
    let rent = duel.balance(&duel.game);
    let house = duel.balance(&duel.house);

    duel.close_match_to(duel.house).unwrap();

    assert_eq!(duel.balance(&duel.house), house + rent);
}

#[test]
fn a_silent_player_loses_without_anyone_calling() {
    let mut duel = Duel::open();
    let before = duel.balances();
    duel.start();
    let silent = duel.data(Ephemeral)[TURN];

    duel.pass(90);

    let winner = if silent == 0 { WIN_B } else { WIN_A };
    assert_eq!(duel.data(Base)[OUTCOME], winner);
    duel.assert_paid_out(before);
}

#[test]
fn a_match_past_its_end_is_a_draw() {
    let mut duel = Duel::open();
    let before = duel.balances();
    assert_eq!(duel.ends_at(), MATCH_SECONDS as u64);
    duel.start();
    duel.wait(MATCH_SECONDS);
    let mover = duel.mover();
    let index = duel.data(Ephemeral)[POOL..POOL + 6]
        .iter()
        .position(|face| *face != 0)
        .unwrap() as u8;
    // The turn limit is long gone, so at the end itself the mover still loses.
    duel.wait(1);

    let error = duel.act(&mover, PICK, &[index, 0, 4]).unwrap_err();
    assert!(error.contains(TOO_LATE), "{error}");
    duel.timeout().unwrap();

    assert_eq!(duel.data(Ephemeral)[OUTCOME], DRAW);
    duel.close().unwrap();
    duel.settle().unwrap();
    duel.assert_paid_out(before);
}

#[test]
fn a_late_oracle_answer_cannot_win_a_match_past_its_end() {
    let mut duel = Duel::open();
    duel.start();
    while duel.data(Ephemeral)[PHASE] == DRAFT {
        duel.pick();
    }
    // Just after a crank run, so the oracle's answer comes before the next one.
    duel.pass(1);
    let mover = duel.mover();
    let accounts = duel.oracle_accounts(&mover, VRF, ER_QUEUE);
    duel.send(Ephemeral, &mover, ROLL, &[], accounts).unwrap();
    duel.wait(MATCH_SECONDS);

    let slot = duel.svm.get_sysvar::<Clock>().slot;
    let answered = duel.svm.warp_to_slot(slot + 1);

    assert_eq!(answered.len(), 1);
    assert!(answered[0].is_err(), "the roll landed");
    assert_eq!(duel.data(Ephemeral)[PHASE], ROLLING);
}

#[test]
fn a_match_cannot_start_after_its_deadline() {
    let mut duel = Duel::open();
    duel.wait(INVITED_START_SECONDS + 1);
    let opener = duel.seats[0].session.insecure_clone();

    let error = duel.draw(&opener, START, &[]).unwrap_err();

    assert!(error.contains(TOO_LATE), "{error}");
}

#[test]
fn a_match_that_has_an_end_is_not_delegated_again() {
    let mut duel = Duel::new();
    // As a match that came back from the rollup unstarted would look.
    let mut account = duel.svm.get_account(&duel.game).unwrap();
    account.data[ENDS_AT] = 1;
    duel.svm.set_account(duel.game, account).unwrap();
    let validator = duel.svm.validator_identity();

    let error = duel.delegate(validator).unwrap_err();

    assert!(error.contains("Custom(0)"), "{error}");
}

#[test]
fn a_tick_with_nothing_to_do_changes_nothing() {
    let mut duel = Duel::open();
    duel.start();
    let before = duel.data(Ephemeral);

    duel.tick().unwrap();

    assert_eq!(duel.data(Ephemeral), before);
}

#[test]
fn only_the_player_whose_turn_it_is_can_move() {
    let mut duel = Duel::open();
    duel.start();
    let turn = duel.data(Ephemeral)[TURN] as usize;
    let waiting = duel.seats[1 - turn].session.insecure_clone();
    let stranger = Keypair::new();
    duel.svm
        .airdrop(&stranger.pubkey(), LAMPORTS_PER_SOL)
        .unwrap();

    for signer in [waiting, stranger] {
        let error = duel.act(&signer, PICK, &[0, 0, 0]).unwrap_err();
        assert!(error.contains("Custom(2)"), "{error}");
    }
}

#[test]
fn nobody_can_fake_the_randomness() {
    let mut duel = Duel::open();
    let player = duel.seats[0].session.insecure_clone();
    let identity = Address::find_program_address(&[b"identity"], &duel.program).0;
    let accounts = vec![
        AccountMeta::new_readonly(identity, false),
        AccountMeta::new(duel.game, false),
    ];

    let error = duel
        .send(Ephemeral, &player, CALLBACK, &[0; 36], accounts)
        .unwrap_err();

    assert!(
        error.contains("InvalidSeeds") || error.contains("Signature"),
        "{error}"
    );
}

/// The local validator's key is public: whoever holds it could commit any result.
#[test]
fn a_deployed_build_refuses_the_test_validator() {
    let mut duel = Duel::with_build(Build::Deploy);
    duel.join().unwrap();
    let test_validator = duel.svm.validator_identity();

    let error = duel.delegate(test_validator).unwrap_err();

    assert!(error.contains("Custom(7)"), "{error}");
    duel.delegate(DEVNET_VALIDATOR).unwrap();
}

#[test]
fn a_player_cannot_pick_who_runs_the_match() {
    let mut duel = Duel::new();
    duel.join().unwrap();

    let error = duel.delegate(Address::new_unique()).unwrap_err();

    assert!(error.contains("Custom(7)"), "{error}");
}

#[test]
fn cancelling_before_the_match_refunds_both_stakes() {
    let mut duel = Duel::new();
    duel.join().unwrap();
    let (a, b) = (duel.seats[0].purse, duel.seats[1].purse);
    let before = [duel.balance(&a), duel.balance(&b)];

    // The joiner may not: it would throw waiting players out for the price of a fee.
    let joiner = duel.seats[1].session.pubkey();
    let accounts = [vec![AccountMeta::new(joiner, true)], duel.payout_accounts()].concat();
    let error = duel.session_send(1, CANCEL, &[], accounts).unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");

    let signer = duel.seats[0].session.pubkey();
    let accounts = [vec![AccountMeta::new(signer, true)], duel.payout_accounts()].concat();
    duel.session_send(0, CANCEL, &[], accounts).unwrap();

    assert_eq!(duel.balance(&a) - before[0], STAKE + MATCH_COST);
    assert_eq!(duel.balance(&b) - before[1], STAKE + MATCH_COST);
    assert_eq!(duel.balance(&duel.vault), 0);
    assert_eq!(duel.balance(&duel.treasury()), 0, "a refund pays no fee");
}

#[test]
fn only_the_real_oracle_can_be_asked() {
    let mut duel = Duel::open();
    let player = duel.seats[0].session.insecure_clone();

    for (vrf, queue) in [(SYSTEM, ER_QUEUE), (VRF, Address::new_unique())] {
        let mut accounts = duel.oracle_accounts(&player, vrf, queue);
        // Read-only, so the rollup lets the transaction reach the program.
        accounts[2].is_writable = queue == ER_QUEUE;
        accounts.extend(duel.crank_accounts());
        let error = duel
            .send(Ephemeral, &player, START, &[], accounts)
            .unwrap_err();
        assert!(error.contains("Custom(8)"), "{error}");
    }
}

#[test]
fn a_silent_oracle_refunds_the_match_and_retries_do_not_postpone_it() {
    let mut duel = Duel::open();
    let player = duel.seats[0].session.insecure_clone();
    duel.draw(&player, START, &[]).unwrap();
    while duel.data(Ephemeral)[PHASE] == DRAFT {
        let index = duel.data(Ephemeral)[POOL..POOL + 6]
            .iter()
            .position(|face| *face != 0)
            .unwrap();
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
    let mut duel = Duel::new();
    duel.wait(61);
    let crank = duel.seats[1].wallet.insecure_clone();
    let accounts = [
        vec![AccountMeta::new(crank.pubkey(), true)],
        duel.payout_accounts(),
    ]
    .concat();

    let error = duel.wallet_send(1, CANCEL, &[], accounts).unwrap_err();

    assert!(error.contains("Custom(2)"), "{error}");
}

#[test]
fn sending_lamports_ahead_does_not_block_a_match() {
    let mut duel = Duel::new();
    let purse = duel.seats[0].purse;
    let id = 2u64.to_le_bytes();
    let game = Address::find_program_address(&[b"match", purse.as_ref(), &id], &duel.program).0;
    duel.svm.airdrop(&game, 1_000_000).unwrap();

    duel.create(0, 2).unwrap();
}

#[test]
fn a_player_pays_exactly_the_stake() {
    let mut duel = Duel::new();
    let before = duel.balance(&duel.seats[0].purse);

    duel.create(0, 2).unwrap();

    assert_eq!(
        before - duel.balance(&duel.seats[0].purse),
        STAKE + MATCH_COST
    );
}

#[test]
fn the_house_pays_the_delegation_and_the_session_gains_nothing() {
    let mut duel = Duel::new();
    duel.join().unwrap();
    let session = duel.seats[0].session.pubkey();
    let before = duel.balance(&session);
    let held = duel.balance(&duel.house);
    let validator = duel.svm.validator_identity();

    duel.delegate(validator).unwrap();

    assert_eq!(duel.rent_payer(), duel.house);
    assert!(held > duel.balance(&duel.house));
    assert_eq!(before - duel.balance(&session), SIGNATURE_FEE);

    duel.play();
    duel.pass(3);

    assert!(duel.settled());
    assert_eq!(before - duel.balance(&session), SIGNATURE_FEE);
}

#[test]
fn only_a_player_can_delegate_and_only_with_the_real_house() {
    let mut duel = Duel::new();
    duel.join().unwrap();
    let validator = duel.svm.validator_identity();
    let held = duel.balance(&duel.house);

    let stranger = Keypair::new();
    duel.svm
        .airdrop(&stranger.pubkey(), LAMPORTS_PER_SOL)
        .unwrap();
    let mut accounts = duel.delegate_accounts(validator);
    accounts[0].pubkey = stranger.pubkey();
    let error = duel
        .send(Base, &stranger, DELEGATE, &[], accounts)
        .unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");

    // 2 the owner program, 3 the buffer, 9 the house.
    for index in [2, 3, 9] {
        let mut accounts = duel.delegate_accounts(validator);
        accounts[index].pubkey = Address::new_unique();
        let error = duel.session_send(0, DELEGATE, &[], accounts).unwrap_err();
        assert!(error.contains("InvalidSeeds"), "{index}: {error}");
    }
    // The delegation program checks its record and metadata.
    for index in [4, 5] {
        let mut accounts = duel.delegate_accounts(validator);
        accounts[index].pubkey = Address::new_unique();
        let sent = duel.session_send(0, DELEGATE, &[], accounts);
        assert!(sent.is_err(), "{index}");
    }

    assert_eq!(duel.balance(&duel.house), held);
}

#[test]
fn only_the_owner_takes_money_out() {
    let mut duel = Duel::new();
    let owner = duel.seats[0].wallet.pubkey();
    let (purse, held) = (duel.seats[0].purse, duel.balance(&duel.seats[0].purse));

    let error = duel.withdraw(1, 0, STAKE).unwrap_err();
    assert!(error.contains("InvalidSeeds"), "{error}");
    assert_eq!(duel.balance(&purse), held);

    let before = duel.balance(&owner);
    duel.withdraw(0, 0, STAKE).unwrap();
    assert_eq!(duel.balance(&purse), held - STAKE);
    assert!(duel.balance(&owner) > before + STAKE - 10_000);
}

#[test]
fn a_purse_keeps_its_rent() {
    let mut duel = Duel::new();
    let held = duel.balance(&duel.seats[0].purse);

    let error = duel.withdraw(0, 0, held).unwrap_err();

    assert!(error.contains("InsufficientFunds"), "{error}");
}

#[test]
fn a_stranger_cannot_stake_from_a_purse() {
    let mut duel = Duel::new();

    let error = duel.create(1, 2).unwrap_err();

    assert!(error.contains("Custom(2)"), "{error}");
}

#[test]
fn only_the_owner_chooses_the_session() {
    let mut duel = Duel::new();
    let session = duel.seats[1].session.pubkey();

    let error = duel.fund(1, 0, &session).unwrap_err();

    assert!(error.contains("InvalidSeeds"), "{error}");
}

#[test]
fn a_session_cannot_stake_past_its_budget() {
    let mut duel = Duel::new();
    let session = duel.seats[0].session.pubkey();
    // The match made by `new` already took one stake.
    duel.fund_with(0, 0, &session, u64::MAX, STAKE).unwrap();
    duel.create(0, 2).unwrap();

    let error = duel.create(0, 3).unwrap_err();

    assert!(error.contains("Custom(12)"), "{error}");
}

#[test]
fn the_budget_covers_joining_too() {
    let mut duel = Duel::new();
    let session = duel.seats[1].session.pubkey();
    duel.fund_with(1, 1, &session, u64::MAX, STAKE - 1).unwrap();

    let error = duel.join().unwrap_err();

    assert!(error.contains("Custom(12)"), "{error}");
}

#[test]
fn an_expired_session_cannot_stake() {
    let mut duel = Duel::new();
    let session = duel.seats[0].session.pubkey();
    let now = duel.svm.get_sysvar::<Clock>().unix_timestamp as u64;
    duel.fund_with(0, 0, &session, now + 100, u64::MAX).unwrap();
    duel.create(0, 2).unwrap();
    duel.wait(101);

    let error = duel.create(0, 3).unwrap_err();

    assert!(error.contains("Custom(11)"), "{error}");
}

#[test]
fn funding_again_renews_an_expired_session() {
    let mut duel = Duel::new();
    let session = duel.seats[0].session.pubkey();
    let now = duel.svm.get_sysvar::<Clock>().unix_timestamp as u64;
    duel.fund_with(0, 0, &session, now + 100, u64::MAX).unwrap();
    duel.wait(101);
    assert!(duel.create(0, 2).is_err());

    duel.fund(0, 0, &session).unwrap();

    duel.create(0, 2).unwrap();
}

#[test]
fn a_replaced_session_can_no_longer_stake() {
    let mut duel = Duel::new();
    duel.fund(0, 0, &Address::new_unique()).unwrap();

    let error = duel.create(0, 2).unwrap_err();

    assert!(error.contains("Custom(2)"), "{error}");
}

#[test]
fn a_purse_cannot_stake_more_than_it_holds() {
    let mut duel = Duel::new();
    let held = duel.balance(&duel.seats[0].purse);
    // One match has already been staked from it.
    let rent = held - (DEPOSIT - STAKE - MATCH_COST);
    duel.withdraw(0, 0, held - rent - STAKE / 2).unwrap();

    let error = duel.create(0, 2).unwrap_err();

    assert!(error.contains("InsufficientFunds"), "{error}");
}

#[test]
fn the_match_never_signs_for_a_program_the_caller_picks() {
    let mut duel = Duel::open();
    let player = duel.seats[0].session.insecure_clone();
    // 7 to 9: magic context, magic program, this program.
    for index in 7..10 {
        let mut accounts = duel.oracle_accounts(&player, VRF, ER_QUEUE);
        accounts.extend(duel.crank_accounts());
        accounts[index].pubkey = SYSTEM;
        accounts[index].is_writable = false;

        let error = duel
            .send(Ephemeral, &player, START, &[], accounts)
            .unwrap_err();

        assert!(error.contains("InvalidSeeds"), "{index}: {error}");
    }
}

#[test]
fn a_match_whose_validator_never_answers_gives_both_stakes_back() {
    let mut duel = Duel::new();
    duel.join().unwrap();
        let before = duel.balances();
        let house = duel.balance(&duel.house);
    let sessions = duel.seats.each_ref().map(|seat| seat.session.pubkey());
    let validator = duel.svm.validator_identity();
    duel.delegate(validator).unwrap();
    duel.start();
    let held = sessions.map(|session| duel.balance(&session));
    duel.kill_validator();

    duel.request_and_wait();
    duel.rescue().unwrap();

    let after = duel.balances();
    assert_eq!(after[0] - before[0], STAKE + MATCH_COST);
    assert_eq!(after[1] - before[1], STAKE + MATCH_COST);
    assert_eq!(duel.balance(&duel.vault), 0);
    assert_eq!(duel.balance(&duel.treasury()), 0, "a refund pays no fee");
    assert_eq!(duel.balance(&duel.house), house, "the house lost rent");
    assert_eq!(sessions.map(|session| duel.balance(&session)), held);
    for seed in [REQUEST, RECORD, METADATA] {
        assert!(!duel.exists(&duel.dlp_pda(seed)));
    }
    let account = duel.svm.get_account(&duel.game).unwrap();
    assert_eq!(account.owner, duel.program);
    assert_eq!(account.data.len(), ENDS_AT + 8);
    assert_eq!(account.data[PHASE], FINISHED);
    assert_eq!(account.data[OUTCOME], DRAW);
    assert_eq!(account.data[SETTLED], 1);
}

#[test]
fn a_rescued_match_pays_nothing_more() {
    let mut duel = Duel::stranded();
    duel.request_and_wait();
    duel.rescue().unwrap();
    // As if someone had funded the vault again.
    duel.svm.airdrop(&duel.vault, STAKE).unwrap();
    let before = duel.balances();

    assert!(duel.settle().unwrap_err().contains("Custom(5)"));
    let player = duel.seats[0].session.pubkey();
    let accounts = [vec![AccountMeta::new(player, true)], duel.payout_accounts()].concat();
    let error = duel.session_send(0, CANCEL, &[], accounts).unwrap_err();
    assert!(error.contains("Custom(0)"), "{error}");
    assert!(duel.rescue().is_err(), "rescued twice");
    assert!(duel.request_rescue().is_err(), "asked back again");

    assert_eq!(duel.balances(), before);
    assert_eq!(duel.balance(&duel.vault), STAKE);
}

#[test]
fn a_healthy_match_cannot_be_asked_back() {
    let mut duel = Duel::open();
    duel.start();
    let held = duel.balance(&duel.house);

    let error = duel.request_rescue().unwrap_err();
    assert!(error.contains("Custom(4)"), "{error}");

    // The last second of the margin.
    duel.wait(MATCH_SECONDS + RESCUE_MARGIN_SECONDS - 1);
    let error = duel.request_rescue().unwrap_err();
    assert!(error.contains("Custom(4)"), "{error}");

    assert!(!duel.exists(&duel.dlp_pda(REQUEST)));
    assert_eq!(duel.balance(&duel.house), held);
}

#[test]
fn only_a_delegated_match_with_an_end_can_be_asked_back() {
    let mut duel = Duel::new();
    duel.wait(MATCH_SECONDS + RESCUE_MARGIN_SECONDS + 1);
    let error = duel.request_rescue().unwrap_err();
    assert!(error.contains("InvalidAccountOwner"), "{error}");

    let mut duel = Duel::open();
    duel.kill_validator();
    let mut account = duel.svm.get_account(&duel.game).unwrap();
    account.data[ENDS_AT..ENDS_AT + 8].fill(0);
    duel.svm.set_account(duel.game, account).unwrap();
    duel.wait(MATCH_SECONDS + RESCUE_MARGIN_SECONDS + 1);

    let error = duel.request_rescue().unwrap_err();

    assert!(error.contains("Custom(0)"), "{error}");
}

#[test]
fn a_request_needs_the_real_accounts_and_a_match_of_this_program() {
    let mut duel = Duel::stranded();
    duel.wait(MATCH_SECONDS + RESCUE_MARGIN_SECONDS + 1);
    let held = duel.balance(&duel.house);

    for index in [AT_PROGRAM, AT_HOUSE] {
        let mut accounts = duel.request_accounts();
        accounts[index].pubkey = Address::new_unique();
        let error = duel.anyone(REQUEST_RESCUE, accounts).unwrap_err();
        assert!(error.contains("InvalidSeeds"), "{index}: {error}");
    }
    // The delegation program checks its own accounts.
    for index in AT_REQUEST..AT_REQUEST + 3 {
        let mut accounts = duel.request_accounts();
        accounts[index].pubkey = Address::new_unique();
        assert!(duel.anyone(REQUEST_RESCUE, accounts).is_err(), "{index}");
    }
    // The same data at another address cannot sign.
    let copy = Address::new_unique();
    let account = duel.svm.get_account(&duel.game).unwrap();
    duel.svm.set_account(copy, account).unwrap();
    let mut accounts = duel.request_accounts();
    accounts[0].pubkey = copy;
    let error = duel.anyone(REQUEST_RESCUE, accounts).unwrap_err();
    assert!(error.contains("PrivilegeEscalation"), "{error}");

    assert_eq!(duel.balance(&duel.house), held);
}

/// The time gate and the refund are this program's, so nobody may go around it:
/// both exits need the match to sign.
#[test]
fn a_player_cannot_drive_the_delegation_program_directly() {
    let mut duel = Duel::stranded();
    let player = duel.seats[0].session.pubkey();
    let request = vec![
        AccountMeta::new(player, true),
        AccountMeta::new_readonly(duel.game, false),
        AccountMeta::new_readonly(duel.program, false),
        AccountMeta::new(duel.dlp_pda(REQUEST), false),
        AccountMeta::new_readonly(duel.dlp_pda(RECORD), false),
        AccountMeta::new(duel.dlp_pda(METADATA), false),
        AccountMeta::new_readonly(SYSTEM, false),
    ];
    let error = duel.as_player(REQUEST_UNDELEGATION, request).unwrap_err();
    assert!(error.contains("MissingRequiredSignature"), "{error}");

    // With a real request timed out, the rollback still needs the match.
    duel.request_and_wait();
    let rollback = vec![
        AccountMeta::new(duel.game, false),
        AccountMeta::new_readonly(duel.program, false),
        AccountMeta::new(duel.dlp_pda(REQUEST), false),
        AccountMeta::new(duel.dlp_pda(RECORD), false),
        AccountMeta::new(duel.dlp_pda(METADATA), false),
        AccountMeta::new(duel.house, false),
        AccountMeta::new(duel.dlp_pda(COMMIT_STATE), false),
        AccountMeta::new(duel.dlp_pda(COMMIT_RECORD), false),
        AccountMeta::new(player, true),
    ];
    let error = duel.as_player(ROLLBACK, rollback).unwrap_err();
    assert!(error.contains("MissingRequiredSignature"), "{error}");
}

#[test]
fn a_rescue_waits_for_the_request_to_time_out() {
    let mut duel = Duel::stranded();
    duel.wait(MATCH_SECONDS + RESCUE_MARGIN_SECONDS + 1);
    let before = duel.balances();
    assert!(duel.rescue().is_err(), "rescued without a request");

    duel.request_rescue().unwrap();
    duel.skip_slots(REQUEST_SLOTS - 1);
    let error = duel.rescue().unwrap_err();
    assert!(error.contains(NOT_EXPIRED), "{error}");
    assert_eq!(duel.balances(), before);

    duel.skip_slots(1);
    duel.rescue().unwrap();
}

#[test]
fn a_rescue_pays_nobody_else() {
    let mut duel = Duel::stranded();
    duel.request_and_wait();
    let before = duel.balances();
    let thief = Address::new_unique();
    let (a, b) = (duel.seats[0].purse, duel.seats[1].purse);

    let swaps = [
        (AT_PROGRAM, thief),
        (AT_HOUSE, thief),
        (AT_VAULT, thief),
        (AT_WALLET_A, thief),
        (AT_WALLET_B, thief),
        (AT_WALLET_A, b),
        (AT_WALLET_B, a),
    ];
    for (index, wrong) in swaps {
        let mut accounts = duel.rescue_accounts();
        accounts[index].pubkey = wrong;
        let error = duel.anyone(RESCUE, accounts).unwrap_err();
        assert!(error.contains("InvalidSeeds"), "{index}: {error}");
    }
    // The delegation program checks its own accounts.
    for index in [
        AT_REQUEST,
        AT_REQUEST + 1,
        AT_REQUEST + 2,
        AT_COMMIT_STATE,
        AT_COMMIT_STATE + 1,
    ] {
        let mut accounts = duel.rescue_accounts();
        accounts[index].pubkey = thief;
        assert!(duel.anyone(RESCUE, accounts).is_err(), "{index}");
    }
    assert_eq!(duel.balances(), before);
    assert_eq!(duel.balance(&duel.vault), 2 * (STAKE + MATCH_COST));

    duel.rescue().unwrap();
}

#[test]
fn a_rescue_pays_a_result_solana_already_holds() {
    let mut duel = Duel::stranded();
    duel.commit_result(WIN_B);
    duel.finalize_commit();
    assert_eq!(duel.svm.get_account(&duel.game).unwrap().owner, DELEGATION);
    let before = duel.balances();

    duel.request_and_wait();
    duel.rescue().unwrap();

    assert_eq!(duel.balances(), [before[0], before[1] + 2 * STAKE - FEE]);
    assert_eq!(duel.balance(&duel.treasury()), FEE);
    assert_eq!(duel.data(Base)[OUTCOME], WIN_B);
}

#[test]
fn a_commit_that_was_never_finalized_is_thrown_away() {
    let mut duel = Duel::stranded();
    duel.commit_result(WIN_A);
    duel.request_and_wait();
    let validator = duel.svm.validator_identity();
    let (state, record) = (duel.dlp_pda(COMMIT_STATE), duel.dlp_pda(COMMIT_RECORD));
    let before = duel.balances();

    // Its rent goes back to the validator and to nobody else.
    assert!(duel.rescue().is_err());
    let held = duel.balance(&validator);
    let mut accounts = duel.rescue_accounts();
    accounts[AT_REIMBURSEMENT].pubkey = validator;
    duel.anyone(RESCUE, accounts).unwrap();

    assert!(duel.balance(&validator) > held);
    assert!(!duel.exists(&state) && !duel.exists(&record));
    assert_eq!(
        duel.balances(),
        [before[0] + STAKE + MATCH_COST, before[1] + STAKE + MATCH_COST]
    );
}

/// A validator that answers may return the match in the middle of play.
#[test]
fn a_match_returned_unfinished_is_drawn_on_solana() {
    let mut duel = Duel::stranded();
    let before = duel.balances();
    duel.wait(MATCH_SECONDS + RESCUE_MARGIN_SECONDS + 1);
    let mut account = duel.svm.get_account(&duel.game).unwrap();
    account.owner = duel.program;
    duel.svm.set_account(duel.game, account).unwrap();

    let caller = duel.seats[1].wallet.insecure_clone();
    let claim = vec![AccountMeta::new(duel.game, false)];
    duel.send(Base, &caller, CLAIM_TIMEOUT, &[], claim).unwrap();
    duel.settle().unwrap();

    assert_eq!(duel.balances(), [before[0] + STAKE, before[1] + STAKE]);
}

#[test]
fn an_empty_queue_takes_the_match_and_costs_the_house_only_rent() {
    let mut duel = Duel::new();
    let house = duel.balance(&duel.house);
    let now = duel.now();
    assert_eq!(duel.entry(STAKE).0, ALL_ZERO);

    duel.enqueue(0, duel.game).unwrap();

    assert_eq!(duel.entry(STAKE), (duel.game, now));
    assert_eq!(house - duel.balance(&duel.house), QUEUE_RENT);
    assert_eq!(duel.balance(&duel.queue_of(STAKE)), QUEUE_RENT);
    assert_eq!(duel.data(Base)[QUEUED], 1);
    assert_eq!(duel.field(&duel.game, DEADLINE), now + LOBBY_SECONDS as u64);
}

#[test]
fn enqueue_moves_no_player_money() {
    let mut duel = Duel::new();
    let rival = duel.rival(7, STAKE);
    let purses = duel.balances();
    let vault = duel.balance(&duel.vault);

    duel.enqueue(0, duel.game).unwrap();
    duel.enqueue(0, duel.game).unwrap();
    duel.wait(STALE_SECONDS + 1);
    duel.enqueue(1, rival).unwrap();

    assert_eq!(duel.balances(), purses);
    assert_eq!(duel.balance(&duel.vault), vault);
}

#[test]
fn the_owner_refreshes_its_entry_and_its_deadline() {
    let mut duel = Duel::new();
    duel.enqueue(0, duel.game).unwrap();
    let house = duel.balance(&duel.house);
    duel.wait(100);

    duel.enqueue(0, duel.game).unwrap();

    assert_eq!(duel.entry(STAKE), (duel.game, 100));
    assert_eq!(duel.field(&duel.game, DEADLINE), 100 + LOBBY_SECONDS as u64);
    assert_eq!(duel.balance(&duel.house), house, "the queue exists already");
}

#[test]
fn a_fresh_entry_of_another_player_is_kept() {
    let (mut duel, rival) = Duel::queue_with_rival();

    let error = duel.enqueue(1, rival).unwrap_err();
    assert!(error.contains("Custom(13)"), "{error}");

    // The last second it is still fresh.
    duel.wait(STALE_SECONDS);
    let error = duel.enqueue(1, rival).unwrap_err();
    assert!(error.contains("Custom(13)"), "{error}");
    assert_eq!(duel.entry(STAKE), (duel.game, 0));
    assert_eq!(duel.data_of(&rival)[QUEUED], 0);
}

#[test]
fn a_stale_entry_is_replaced() {
    let (mut duel, rival) = Duel::queue_with_rival();
    duel.wait(STALE_SECONDS + 1);

    duel.enqueue(1, rival).unwrap();

    assert_eq!(duel.entry(STAKE), (rival, STALE_SECONDS as u64 + 1));
}

#[test]
fn a_joined_match_is_replaced() {
    let (mut duel, rival) = Duel::queue_with_rival();
    duel.join().unwrap();

    duel.enqueue(1, rival).unwrap();

    assert_eq!(duel.entry(STAKE).0, rival);
}

#[test]
fn a_cancelled_match_is_replaced_even_when_closed() {
    let (mut duel, rival) = Duel::queue_with_rival();
    duel.cancel_alone();
    assert!(duel.settled());
    duel.enqueue(1, rival).unwrap();
    assert_eq!(duel.entry(STAKE).0, rival);

    let (mut duel, rival) = Duel::queue_with_rival();
    duel.cancel_alone();
    duel.close_match_to(duel.house).unwrap();
    assert_eq!(duel.balance(&duel.game), 0);

    duel.enqueue(1, rival).unwrap();

    assert_eq!(duel.entry(STAKE).0, rival);
}

#[test]
fn a_delegated_match_is_replaced() {
    let (mut duel, rival) = Duel::queue_with_rival();
    duel.join().unwrap();
    let validator = duel.svm.validator_identity();
    duel.delegate(validator).unwrap();

    duel.enqueue(1, rival).unwrap();

    assert_eq!(duel.entry(STAKE).0, rival);
}

#[test]
fn the_queued_match_must_be_the_one_the_entry_names() {
    let (mut duel, rival) = Duel::queue_with_rival();
    let queue = duel.queue_of(STAKE);

    // Fresh entry: naming the caller's own match does not get around it.
    for wrong in [rival, Address::new_unique()] {
        let error = duel.enqueue_raw(1, rival, queue, wrong).unwrap_err();
        assert!(error.contains("InvalidSeeds"), "{error}");
    }

    // Empty queue: the match itself.
    let mut duel = Duel::new();
    let queue = duel.queue_of(STAKE);
    let error = duel.enqueue_raw(0, duel.game, queue, Address::new_unique()).unwrap_err();
    assert!(error.contains("InvalidSeeds"), "{error}");
}

#[test]
fn only_the_session_of_the_creator_can_enqueue() {
    let mut duel = Duel::new();

    let error = duel.enqueue(1, duel.game).unwrap_err();

    assert!(error.contains("Custom(2)"), "{error}");
    assert_eq!(duel.entry(STAKE).0, ALL_ZERO);
}

#[test]
fn a_match_cannot_use_the_queue_of_another_stake() {
    let mut duel = Duel::new();
    let other = duel.queue_of(TIER_STAKE);

    let error = duel.enqueue_raw(0, duel.game, other, duel.game).unwrap_err();

    assert!(error.contains("InvalidSeeds"), "{error}");
    assert_eq!(duel.balance(&other), 0);
}

#[test]
fn a_stake_that_is_not_a_tier_gets_no_queue() {
    let mut duel = Duel::new();
    duel.create_full(0, 2, NOT_A_TIER).unwrap();
    let odd = duel.game_of(0, 2);
    let queue = duel.queue_of(NOT_A_TIER);
    let house = duel.balance(&duel.house);

    for queue in [queue, duel.queue_of(STAKE)] {
        let error = duel.enqueue_raw(0, odd, queue, odd).unwrap_err();
        assert!(error.contains("Custom(3)"), "{error}");
    }

    assert_eq!(duel.balance(&queue), 0);
    assert_eq!(duel.balance(&duel.house), house);
}

#[test]
fn only_a_waiting_match_can_be_queued() {
    let mut duel = Duel::new();
    duel.join().unwrap();
    let error = duel.enqueue(0, duel.game).unwrap_err();
    assert!(error.contains("Custom(0)"), "{error}");

    let validator = duel.svm.validator_identity();
    duel.delegate(validator).unwrap();
    let error = duel.enqueue(0, duel.game).unwrap_err();
    assert!(error.contains("InvalidAccountOwner"), "{error}");

    let mut duel = Duel::new();
    duel.cancel_alone();
    let error = duel.enqueue(0, duel.game).unwrap_err();
    assert!(error.contains("Custom(0)"), "{error}");
    assert_eq!(duel.entry(STAKE).0, ALL_ZERO);
}

#[test]
fn a_match_past_its_deadline_cannot_be_queued() {
    let mut duel = Duel::new();
    duel.wait(LOBBY_SECONDS + 1);

    let error = duel.enqueue(0, duel.game).unwrap_err();

    assert!(error.contains(TOO_LATE), "{error}");
}

#[test]
fn lamports_sent_ahead_do_not_block_the_queue() {
    let mut duel = Duel::new();
    let queue = duel.queue_of(STAKE);
    let ahead = 1_000_000;
    duel.svm.airdrop(&queue, ahead).unwrap();
    let house = duel.balance(&duel.house);

    duel.enqueue(0, duel.game).unwrap();

    assert_eq!(duel.entry(STAKE).0, duel.game);
    assert_eq!(house - duel.balance(&duel.house), QUEUE_RENT - ahead);
}

#[test]
fn a_joiner_cannot_hold_a_match_and_delegate_it_later() {
    let mut duel = Duel::new();
    duel.join().unwrap();
    let validator = duel.svm.validator_identity();
    let before = duel.balances();
    duel.wait(61);

    let error = duel.delegate(validator).unwrap_err();
    assert!(error.contains("Custom(9)"), "{error}");

    // Anyone may now refund it, so a match held back does not lock the stakes.
    let bystander = Keypair::new();
    duel.svm.airdrop(&bystander.pubkey(), LAMPORTS_PER_SOL).unwrap();
    let accounts = [vec![AccountMeta::new(bystander.pubkey(), true)], duel.payout_accounts()].concat();
    duel.send(Base, &bystander, CANCEL, &[], accounts).unwrap();
    assert_eq!(duel.balances(), before.map(|held| held + STAKE + MATCH_COST));
}

#[test]
fn only_the_creator_starts_the_match() {
    let mut duel = Duel::open();
    let joiner = duel.seats[1].session.insecure_clone();

    let error = duel.draw(&joiner, START, &[]).unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");
    assert_eq!(duel.data(Ephemeral)[PHASE], 0);

    duel.start();

    assert_eq!(duel.data(Ephemeral)[PHASE], DRAFT);
}

#[test]
fn a_queued_match_starts_within_60_seconds_and_not_after() {
    let mut duel = Duel::queued_open();
    duel.wait(QUEUED_START_SECONDS);
    duel.start();
    assert_eq!(duel.data(Ephemeral)[PHASE], DRAFT);

    let mut duel = Duel::queued_open();
    duel.wait(QUEUED_START_SECONDS + 1);
    let opener = duel.seats[0].session.insecure_clone();

    let error = duel.draw(&opener, START, &[]).unwrap_err();

    assert!(error.contains(TOO_LATE), "{error}");
}

#[test]
fn an_invited_match_waits_longer_for_its_start() {
    let mut duel = Duel::open();
    duel.wait(QUEUED_START_SECONDS + 1);
    duel.start();
    assert_eq!(duel.data(Ephemeral)[PHASE], DRAFT);

    let mut duel = Duel::open();
    duel.wait(INVITED_START_SECONDS + 1);
    let opener = duel.seats[0].session.insecure_clone();

    let error = duel.draw(&opener, START, &[]).unwrap_err();

    assert!(error.contains(TOO_LATE), "{error}");
}

#[test]
fn a_queued_match_never_started_is_a_draw_with_both_stakes_back() {
    let mut duel = Duel::queued_open();
    duel.wait(QUEUED_START_SECONDS);
    assert!(duel.timeout().unwrap_err().contains("Custom(4)"));

    duel.assert_draw_after(1);
}

#[test]
fn an_invited_match_never_started_is_a_draw_with_both_stakes_back() {
    let mut duel = Duel::open();
    duel.wait(INVITED_START_SECONDS);
    assert!(duel.timeout().unwrap_err().contains("Custom(4)"));

    duel.assert_draw_after(1);
}

#[test]
fn a_seat_kept_for_a_purse_takes_nobody_else() {
    let mut duel = Duel::new();
    duel.keep_seat(2, Address::new_unique());
    let before = duel.balances();

    let error = duel.join().unwrap_err();

    assert!(error.contains("Custom(14)"), "{error}");
    assert_eq!(duel.balances(), before);

    let purse = duel.seats[1].purse;
    duel.keep_seat(3, purse);
    duel.join().unwrap();
}

#[test]
fn an_invite_key_opens_the_seat_only_with_its_signature() {
    let mut duel = Duel::new();
    let key = Keypair::new();
    duel.keep_seat(2, key.pubkey());

    let nothing = duel.join().unwrap_err();
    let unsigned = duel.join_with(STAKE, &key, false).unwrap_err();
    let other = duel.join_with(STAKE, &Keypair::new(), true).unwrap_err();
    for error in [nothing, unsigned, other] {
        assert!(error.contains("Custom(14)"), "{error}");
    }

    duel.join_with(STAKE, &key, true).unwrap();
}

#[test]
fn a_kept_seat_plays_and_pays_like_any_other() {
    let mut duel = Duel::new();
    let key = Keypair::new();
    duel.keep_seat(2, key.pubkey());
    duel.join_with(STAKE, &key, true).unwrap();
    let validator = duel.svm.validator_identity();
    duel.delegate(validator).unwrap();
    let before = duel.balances();

    duel.play();
    duel.pass(3);

    duel.assert_paid_out(before);
}

#[test]
fn an_invite_key_cannot_do_anything_but_open_the_seat() {
    let mut duel = Duel::new();
    let key = Keypair::new();
    duel.svm.airdrop(&key.pubkey(), LAMPORTS_PER_SOL).unwrap();
    duel.keep_seat(2, key.pubkey());

    let accounts = [vec![AccountMeta::new(key.pubkey(), true)], duel.payout_accounts()].concat();
    let error = duel.send(Base, &key, CANCEL, &[], accounts.clone()).unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");

    let validator = duel.svm.validator_identity();
    let mut early = duel.delegate_accounts(validator);
    early[0].pubkey = key.pubkey();
    let error = duel.send(Base, &key, DELEGATE, &[], early).unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");

    // Nor after someone sat down: the seat's session is the player's by then.
    duel.join_with(STAKE, &key, true).unwrap();
    let error = duel.send(Base, &key, CANCEL, &[], accounts).unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");
    let validator = duel.svm.validator_identity();
    let mut accounts = duel.delegate_accounts(validator);
    accounts[0].pubkey = key.pubkey();
    let error = duel.send(Base, &key, DELEGATE, &[], accounts).unwrap_err();
    assert!(error.contains("Custom(2)"), "{error}");
}

#[test]
fn a_kept_match_nobody_joined_is_refunded_in_full() {
    let mut duel = Duel::new();
    let purse = duel.seats[0].purse;
    let before = duel.balance(&purse);
    duel.keep_seat(2, Keypair::new().pubkey());

    duel.cancel_alone();

    assert_eq!(duel.balance(&purse), before);
}

#[test]
fn a_joiner_pays_only_the_stake_they_agreed_to() {
    let mut duel = Duel::new();
    let key = Keypair::new();
    let before = duel.balance(&duel.seats[1].purse);

    let error = duel.join_with(STAKE * 2, &key, true).unwrap_err();
    assert!(error.contains("Custom(15)"), "{error}");
    let error = duel.join_with(STAKE - 1, &key, true).unwrap_err();
    assert!(error.contains("Custom(15)"), "{error}");
    assert_eq!(duel.balance(&duel.seats[1].purse), before);

    duel.join_with(STAKE, &key, true).unwrap();
}

#[test]
fn a_kept_match_stays_out_of_the_queue() {
    let mut duel = Duel::new();
    duel.keep_seat(2, Keypair::new().pubkey());
    let game = duel.game;

    let error = duel.enqueue(0, game).unwrap_err();

    assert!(error.contains("Custom(0)"), "{error}");
}

/// A creator can cancel, close and create again, all at the address the queue names.
#[test]
fn a_match_swapped_behind_the_queue_does_not_block_it() {
    let other_stake = 2 * STAKE;
    for (stake, guest, queue_again) in [
        (STAKE, Address::new_unique(), false),
        (other_stake, Address::default(), false),
        (other_stake, Address::default(), true),
    ] {
        let mut duel = Duel::new();
        let game = duel.game;
        duel.enqueue(0, game).unwrap();
        duel.cancel_alone();
        duel.close_match_to(duel.house).unwrap();
        duel.create_raw(0, 0, 1, stake, guest).unwrap();
        if queue_again {
            let queue = duel.queue_of(stake);
            duel.enqueue_raw(0, game, queue, game).unwrap();
        }

        let rival = duel.rival(7, STAKE);
        duel.enqueue(1, rival).unwrap();

        assert_eq!(duel.entry(STAKE).0, rival, "{stake} {guest} {queue_again}");
    }
}
