#![no_std]

extern crate alloc;

mod instructions;
mod state;

use pinocchio::{
    error::ProgramError, no_allocator, nostd_panic_handler, program_entrypoint, AccountView,
    Address, ProgramResult,
};

program_entrypoint!(process_instruction);
no_allocator!();
nostd_panic_handler!();

#[repr(u64)]
pub enum Ix {
    Create = 0,
    Join = 1,
    Cancel = 2,
    Delegate = 3,
    Start = 4,
    Pick = 5,
    Roll = 6,
    Commit = 7,
    Retry = 8,
    ClaimTimeout = 9,
    Close = 10,
    Settle = 11,
    CallbackRandomness = 12,
    Tick = 13,
    Fund = 14,
    Withdraw = 15,
    RequestRescue = 16,
    Rescue = 17,
    CloseMatch = 18,
    WithdrawFees = 19,
    Enqueue = 20,
}

/// Fixed by the delegation program.
pub const CALLBACK_UNDELEGATE: [u8; 8] = [196, 28, 41, 206, 48, 37, 51, 167];

pub fn process_instruction(
    program_id: &Address,
    accounts: &[AccountView],
    data: &[u8],
) -> ProgramResult {
    let Some((head, payload)) = data.split_first_chunk::<8>() else {
        return Err(ProgramError::InvalidInstructionData);
    };

    if *head == CALLBACK_UNDELEGATE {
        return instructions::callback_undelegate(program_id, accounts, payload);
    }

    use instructions::*;

    match u64::from_le_bytes(*head) {
        x if x == Ix::Create as u64 => create(program_id, accounts, payload),
        x if x == Ix::Join as u64 => join(program_id, accounts, payload),
        x if x == Ix::Cancel as u64 => cancel(program_id, accounts),
        x if x == Ix::Delegate as u64 => delegate(program_id, accounts),
        x if x == Ix::Start as u64 => start(program_id, accounts),
        x if x == Ix::Pick as u64 => pick(program_id, accounts, payload),
        x if x == Ix::Roll as u64 => roll(program_id, accounts),
        x if x == Ix::Commit as u64 => commit(program_id, accounts, payload),
        x if x == Ix::Retry as u64 => retry(program_id, accounts),
        x if x == Ix::ClaimTimeout as u64 => claim_timeout(program_id, accounts),
        x if x == Ix::Close as u64 => close(program_id, accounts),
        x if x == Ix::Settle as u64 => settle(program_id, accounts),
        x if x == Ix::Tick as u64 => tick(program_id, accounts),
        x if x == Ix::Fund as u64 => fund(program_id, accounts, payload),
        x if x == Ix::Withdraw as u64 => withdraw(program_id, accounts, payload),
        x if x == Ix::RequestRescue as u64 => request_rescue(program_id, accounts),
        x if x == Ix::Rescue as u64 => rescue(program_id, accounts),
        x if x == Ix::CloseMatch as u64 => close_match(program_id, accounts),
        x if x == Ix::WithdrawFees as u64 => withdraw_fees(program_id, accounts, payload),
        x if x == Ix::Enqueue as u64 => enqueue(program_id, accounts),
        x if x == Ix::CallbackRandomness as u64 => {
            callback_randomness(program_id, accounts, payload)
        }
        _ => Err(ProgramError::InvalidInstructionData),
    }
}
