# PRD

## Product

`zkRemit Guard`: a Soroban-based remittance gate where a sender proves `balance >= required_amount` without revealing the underlying balance.

## v1 scope captured in this scaffold

- one Noir threshold circuit
- one Soroban payment gate contract
- CLI-first workflow
- pass/fail demo scripts
- architecture and demo docs

## Key binding rule

The proof must be tied to the specific `transfer_id` and `required_amount` so it cannot be replayed across transfers.

## Acceptance checklist

- circuit compiles
- proof and verification key generate successfully
- contract deploys with the verifier key
- valid proof unlocks release
- invalid proof blocks release
- repo contains setup and demo instructions
