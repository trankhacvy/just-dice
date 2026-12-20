//! The rollup's own scheduler runs `tick` once a second until the match leaves it.

use ephemeral_rollups_pinocchio::crank::{CrankInstruction, ScheduleCrankCpi};
use pinocchio::{
    cpi::{Seed, Signer},
    instruction::InstructionAccount,
    AccountView, Address, ProgramResult,
};

use crate::instructions::money::require_address;
use crate::instructions::Error;
use crate::state::{Meta, MATCH_SEED};
use crate::Ix;

pub const ACCOUNTS: usize = 9;
const INTERVAL_MILLIS: i64 = 1_000;
/// Far more than a match of 30 turns needs. A finished match ends its crank early.
const ITERATIONS: i64 = 10_000;
const DATA_LEN: usize = 512;
/// The payer and the accounts of `tick`.
const CPI_ACCOUNTS: usize = ACCOUNTS + 1;
/// The match, the oracle queue and the magic context.
const WRITABLE: [usize; 3] = [0, 1, 6];

const ROLLUP_QUEUE: Address =
    Address::from_str_const("5hBR571xnXppuCPveTrctfTU7tJLSN94nq7kv7FRK5Tc");
const MAGIC_PROGRAM: Address =
    Address::from_str_const("Magic11111111111111111111111111111111111111");
const MAGIC_CONTEXT: Address =
    Address::from_str_const("MagicContext1111111111111111111111111111111");

/// The match signs calls to the magic program, so its address is not the
/// caller's choice: any other program could use that signature.
pub fn require_magic(
    program_id: &Address,
    magic_context: &AccountView,
    magic_program: &AccountView,
    program: &AccountView,
) -> ProgramResult {
    require_address(magic_context, &MAGIC_CONTEXT)?;
    require_address(magic_program, &MAGIC_PROGRAM)?;
    require_address(program, program_id)
}

/// The match itself owns the crank: whoever owns it can cancel it, and a player
/// who could stop the bot could stop a match they are losing.
pub fn schedule(
    program_id: &Address,
    meta: &Meta,
    accounts: &[&AccountView; ACCOUNTS],
) -> ProgramResult {
    let [match_account, .., magic_context, magic_program, program] = *accounts;
    require_magic(program_id, magic_context, magic_program, program)?;
    // The crank asks this queue for as long as the match runs.
    if accounts[1].address() != &ROLLUP_QUEUE {
        return Err(Error::UnknownOracle.into());
    }

    // Fixed here: flags copied from the caller could make every tick fail.
    let metas: [InstructionAccount; ACCOUNTS] = core::array::from_fn(|i| InstructionAccount {
        address: accounts[i].address(),
        is_signer: false,
        is_writable: WRITABLE.contains(&i),
    });
    let tag = (Ix::Tick as u64).to_le_bytes();
    let instructions = [CrankInstruction::new(*program_id, &metas, &tag)];

    let match_id = meta.match_id.to_le_bytes();
    let bump = [meta.bump];
    let seeds = [
        Seed::from(MATCH_SEED),
        Seed::from(meta.creator().as_ref()),
        Seed::from(&match_id),
        Seed::from(&bump),
    ];
    let mut data = [0_u8; DATA_LEN];
    ScheduleCrankCpi::builder(*match_account, *magic_program)
        .task_id(meta.match_id as i64)
        .execution_interval_millis(INTERVAL_MILLIS)
        .iterations(ITERATIONS)
        .instruction_accounts(accounts)
        .instructions(&instructions)
        .build_and_invoke_signed::<CPI_ACCOUNTS>(&mut data, &[Signer::from(&seeds)])
}
