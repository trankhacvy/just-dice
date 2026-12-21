//! The delegation program as devnet runs it. magicsvm bundles another build, and
//! a rescue is only as good as the one on chain. `make test` dumps it.

use magicsvm::MagicSVM;
use solana_address::{address, Address};

pub const DELEGATION: Address = address!("DELeGGvXpWV2fqJUhqcF5ZSYMS4JTLjteaAMARRSaeSh");

const DUMP: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/fixtures/delegation.so");
const DUMP_SHA256: &str = include_str!("../delegation.sha256");

/// Replaces the bundled delegation program on both ledgers.
pub fn load_delegation(svm: &mut MagicSVM) {
    let program = std::fs::read(DUMP).expect("run make test, which dumps the delegation program");
    let found: String = solana_sha256_hasher::hash(&program)
        .to_bytes()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect();
    assert_eq!(
        found,
        DUMP_SHA256.trim(),
        "the delegation program changed: check that rescue still works, then update delegation.sha256"
    );

    svm.add_program(DELEGATION, &program).unwrap();
}
