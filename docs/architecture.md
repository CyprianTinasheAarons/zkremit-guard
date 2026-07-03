# Architecture

## Goal

Release a Stellar remittance transfer only after the sender proves, without revealing the raw balance, that their private balance meets the required threshold.

## High-level flow

```text
CLI or thin UI
  -> witness generation
  -> Noir circuit
  -> UltraHonk proof
  -> Soroban payment_gate
  -> transfer state changes only after proof verification
```

## Current status

- the Noir circuit (`circuits/reserve_threshold`) enforces `balance >= required_amount` and binds the proof to a Poseidon2 commitment (see `src/main.nr`)
- the contract (`contracts/payment_gate`) stores the verification key at deploy time and verifies real UltraHonk proofs via the vendored `rs-soroban-ultrahonk` verifier
- `create_transfer` escrows tokens; `submit_proof` verifies the proof and rejects any mismatch against the expected `transfer_id` / `required_amount` / `balance_commitment`; `release_transfer` only pays out after a verified proof
- `scripts/demo_pass.sh` and `scripts/demo_fail.sh` run the full pipeline end-to-end on localnet and testnet
- integration tests in `contracts/payment_gate/tests/payment_gate.rs` cover the happy path, blocked release while pending, mismatched public inputs, and replay protection after release

## Contract flow (implemented)

1. `create_transfer` stores a pending transfer keyed by `transfer_id` and escrows tokens
2. `submit_proof` rebuilds the expected public inputs from `transfer_id`, `required_amount`, and `balance_commitment`, rejects any mismatch, then verifies the UltraHonk proof against the stored verification key
3. `release_transfer` only succeeds once status is `ProofVerified`, and cannot be replayed once `Released`

## Known follow-ups (not blockers for the current demo)

1. replace demo token issuance with the intended production asset model
2. add contract event/indexing polish
3. extend the UI beyond the CLI-first control panel (e.g. client-side proof generation in-browser)
4. this contract and the vendored verifier have not been externally audited