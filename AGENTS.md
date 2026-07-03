# Project Rules

- For manual Noir onboarding and first-project walkthroughs, follow `docs/noir-first-project.md`.
- When Noir upstream docs differ from this repo, prefer this repo's pinned toolchain and commands.
- This repo is currently aligned to `nargo 1.0.0-beta.9` and `bb 0.87.0`.
- For proof generation and verification in this repo, use UltraHonk with Keccak:
  - `bb prove --scheme ultra_honk --oracle_hash keccak ...`
  - `bb verify --scheme ultra_honk --oracle_hash keccak ...`
- Inside `rs-soroban-ultrahonk`, prefer repo-native wrapper commands once the toolchain works:
  - `just build-circuits <name>`
  - `just build-identity-contract`
  - `just deploy`
  - `just verify`
- Use `simple_circuit` as the first sanity check before moving to larger circuits.
