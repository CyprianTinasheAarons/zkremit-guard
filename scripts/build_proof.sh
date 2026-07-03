#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CIRCUIT_DIR="$ROOT_DIR/circuits/reserve_threshold"
TARGET_DIR="$CIRCUIT_DIR/target"

if ! command -v nargo >/dev/null 2>&1; then
    printf 'Missing dependency: nargo\n' >&2
    exit 1
fi

if ! command -v bb >/dev/null 2>&1; then
    printf 'Missing dependency: bb\n' >&2
    exit 1
fi

printf 'Building reserve_threshold circuit in %s\n' "$CIRCUIT_DIR"

cargo run --example prepare_reserve_inputs --manifest-path "$ROOT_DIR/contracts/payment_gate/Cargo.toml"

nargo check --program-dir "$CIRCUIT_DIR"
nargo compile --program-dir "$CIRCUIT_DIR"
nargo execute --program-dir "$CIRCUIT_DIR"

bb prove \
  --scheme ultra_honk \
  --oracle_hash keccak \
  --bytecode_path "$TARGET_DIR/reserve_threshold.json" \
  --witness_path "$TARGET_DIR/reserve_threshold.gz" \
  --output_path "$TARGET_DIR" \
  --output_format bytes_and_fields

bb write_vk \
  --scheme ultra_honk \
  --oracle_hash keccak \
  --bytecode_path "$TARGET_DIR/reserve_threshold.json" \
  --output_path "$TARGET_DIR" \
  --output_format bytes_and_fields

printf '\nGenerated artifacts:\n'
printf '  %s/proof\n' "$TARGET_DIR"
printf '  %s/vk\n' "$TARGET_DIR"
printf '  %s/public_inputs\n' "$TARGET_DIR"
