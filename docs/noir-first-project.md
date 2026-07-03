# Noir First Project

This guide adapts Noir's manual getting-started flow to the toolchain used in this repo.

## Why this guide exists

The current Noir docs page is written against a newer Noir release, while this repo is pinned to:
- `nargo 1.0.0-beta.9`
- `bb 0.87.0`

The core flow is the same, but the proving and verification commands we use in this repo are:
- `bb prove --scheme ultra_honk --oracle_hash keccak ...`
- `bb verify --scheme ultra_honk --oracle_hash keccak ...`

## 1. Install the toolchain

Install Noir:

```bash
curl -L https://raw.githubusercontent.com/noir-lang/noirup/main/install | bash
source ~/.zshrc
noirup -v 1.0.0-beta.9
```

What this does:
- installs `noirup`, Noir's installer
- installs the pinned `nargo` version for this repo

Install Barretenberg:

```bash
curl -L https://raw.githubusercontent.com/AztecProtocol/aztec-packages/refs/heads/next/barretenberg/bbup/install | bash
source ~/.zshrc
mkdir -p ~/.bb/bin
curl -L https://github.com/AztecProtocol/aztec-packages/releases/download/v0.87.0/barretenberg-arm64-darwin.tar.gz -o /tmp/bb.tar.gz
tar -xzf /tmp/bb.tar.gz -C ~/.bb/bin
chmod +x ~/.bb/bin/bb
```

What this does:
- installs the Barretenberg helper
- installs the `bb` prover/verifier CLI used to turn Noir outputs into proofs and verification keys

If your shell does not already include these paths, make sure it has:

```bash
export NARGO_HOME="$HOME/.nargo"
export BB_HOME="$HOME/.bb"
export PATH="$PATH:$NARGO_HOME/bin:$BB_HOME/bin:$BB_HOME"
```

Sanity check:

```bash
nargo --version
bb --version
```

## 2. Create your first Noir project

Pick a scratch directory and create a project:

```bash
mkdir -p /tmp/noir-playground
cd /tmp/noir-playground
nargo new hello_world
cd hello_world
```

What this does:
- creates a new Noir package named `hello_world`
- creates `src/main.nr` for circuit code
- creates `Nargo.toml` for package metadata

The generated example circuit usually checks that two inputs are different.

## 3. Generate the input template

Run:

```bash
nargo check
```

What this does:
- type-checks the Noir program
- generates `Prover.toml` if it does not already exist
- tells you which inputs the circuit expects

## 4. Fill in circuit inputs

Edit `Prover.toml` to contain valid values, for example:

```toml
x = "1"
y = "2"
```

What this does:
- provides the private inputs the prover will use when executing the circuit
- if the circuit has public inputs, they also live here, marked by the Noir program definition

## 5. Compile and execute the circuit

Run:

```bash
nargo execute
```

What this does:
- compiles the Noir program into ACIR bytecode at `target/hello_world.json`
- executes the circuit with your `Prover.toml` inputs
- writes the solved witness to `target/hello_world.gz`

After this step, you have:
- circuit bytecode: `target/hello_world.json`
- witness: `target/hello_world.gz`

## 6. Generate a proof and verification key

Run:

```bash
bb prove \
  --scheme ultra_honk \
  --oracle_hash keccak \
  --bytecode_path ./target/hello_world.json \
  --witness_path ./target/hello_world.gz \
  --output_path ./target \
  --output_format bytes_and_fields \
  --write_vk
```

What this does:
- reads the compiled circuit and witness
- generates a zero-knowledge proof in `target/proof`
- generates a verification key in `target/vk`
- writes `target/public_inputs` for the verifier side
- writes field-encoded helper files alongside the raw byte files

The important artifacts are:
- `target/proof`
- `target/vk`
- `target/public_inputs`

## 7. Verify the proof locally

Run:

```bash
bb verify \
  --scheme ultra_honk \
  --oracle_hash keccak \
  --public_inputs_path ./target/public_inputs \
  --proof_path ./target/proof \
  --vk_path ./target/vk
```

What this does:
- checks that the proof matches the circuit, witness-derived public inputs, and verification key
- proves the verifier can validate correctness without seeing the prover's private inputs

If this succeeds, you have completed the full local Noir flow:
1. write circuit
2. provide inputs
3. compile
4. execute
5. prove
6. verify

## 8. Map this to this repo

Inside `rs-soroban-ultrahonk`, the same flow already exists in wrapper commands.

First sanity check:

```bash
cd /Users/cyprian/Documents/zkremit-guard/rs-soroban-ultrahonk
just build-circuits simple_circuit
```

What this does:
- runs `nargo compile`
- runs `nargo execute`
- runs `bb prove`
- runs `bb write_vk`
- writes artifacts into `circuits/simple_circuit/target/`

Then try the identity example:

```bash
just build-circuits identity
just build-identity-contract
```

What this does:
- builds a real Noir circuit used by this repo
- builds the Soroban contract that verifies its proof on-chain

## 9. Minimal end-to-end project path here

Once the local circuit flow works, the project path is:

```bash
just start
just fund
just deploy-identity
just verify-identity
```

What this does:
- starts local Stellar
- funds the source account
- deploys the verifier-backed identity contract with its VK
- submits proof bytes and public inputs to the contract for on-chain verification

## 10. What each artifact means

- `src/main.nr`: the circuit logic
- `Nargo.toml`: Noir package metadata
- `Prover.toml`: prover input values
- `target/<name>.json`: compiled circuit bytecode
- `target/<name>.gz`: witness generated from your inputs
- `target/proof`: zero-knowledge proof
- `target/vk`: verification key
- `target/public_inputs`: the public values the verifier is allowed to see

## 11. Rule for this repo

When doing manual Noir work in this project:
- follow this file instead of the latest upstream quickstart verbatim
- use the repo-pinned versions and UltraHonk/Keccak commands
- use `simple_circuit` first, then `identity`, before touching larger flows
