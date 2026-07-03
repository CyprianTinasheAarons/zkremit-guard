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

## Current scaffold boundaries

- the circuit shape exists, but its commitment is a placeholder
- the contract shape exists, but verifier wiring is intentionally not implemented yet
- scripts document the entry points, but they do not perform a full end-to-end deployment yet

## Intended contract flow

1. `create_transfer` stores a pending transfer keyed by `transfer_id`
2. `submit_proof` verifies that the proof is tied to the same `transfer_id` and `amount`
3. `release_transfer` only succeeds after proof verification

## Minimum integration work remaining

1. import the verifier adapter from `rs-soroban-ultrahonk`
2. align Noir public input encoding with the contract method arguments
3. replace the placeholder release transition with actual escrow or token logic
4. add pass/fail integration tests for localnet and testnet
