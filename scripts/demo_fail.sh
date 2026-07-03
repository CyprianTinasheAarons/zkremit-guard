#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

export STELLAR_NETWORK_NAME="${STELLAR_NETWORK_NAME:-local}"
refresh_network_paths

ensure_tools
if [[ "$STELLAR_NETWORK_NAME" == "local" ]]; then
  ensure_localnet_running
fi

REUSE_CONTRACT="${REUSE_CONTRACT:-0}"
if [[ "$REUSE_CONTRACT" != "1" || ! -f "$CONTRACT_ID_FILE" ]]; then
  if [[ "$STELLAR_NETWORK_NAME" == "local" ]]; then
    "$SCRIPT_DIR/deploy_local.sh"
  else
    "$SCRIPT_DIR/deploy_testnet.sh"
  fi
fi

CONTRACT_ID="$(load_contract_id)"
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

echo -e "${BLUE}Using contract: ${CONTRACT_ID}${NC}"

prepare_demo_files "$TMPDIR"
REQUIRED_AMOUNT="$(read_prover_value required_amount)"
SENDER="$(sender_address)"
RECIPIENT="$(recipient_address)"
printf '\x01' | dd of="$TMPDIR/proof.bin" bs=1 seek=100 conv=notrunc status=none

echo -e "${BLUE}=== Fail Demo: create_transfer ===${NC}"
stellar contract invoke \
  --id "$CONTRACT_ID" \
  --source "$STELLAR_SOURCE_ACCOUNT" \
  --network "$STELLAR_NETWORK_NAME" \
  --send yes \
  -- \
  create_transfer \
  --sender "$SENDER" \
  --recipient "$RECIPIENT" \
  --amount "$REQUIRED_AMOUNT" \
  --transfer_id-file-path "$TMPDIR/transfer_id.bin"

echo -e "${BLUE}=== Fail Demo: submit_proof with corrupted proof ===${NC}"
if stellar contract invoke \
  --id "$CONTRACT_ID" \
  --source "$STELLAR_SOURCE_ACCOUNT" \
  --network "$STELLAR_NETWORK_NAME" \
  --send yes \
  -- \
  submit_proof \
  --sender "$SENDER" \
  --transfer_id-file-path "$TMPDIR/transfer_id.bin" \
  --required_amount "$REQUIRED_AMOUNT" \
  --balance_commitment-file-path "$TMPDIR/balance_commitment.bin" \
  --public_inputs-file-path "$TMPDIR/public_inputs.bin" \
  --proof_bytes-file-path "$TMPDIR/proof.bin"; then
  echo -e "${RED}submit_proof unexpectedly succeeded with a corrupted proof.${NC}"
  exit 1
fi

echo -e "${BLUE}=== Fail Demo: release_transfer should still fail ===${NC}"
if stellar contract invoke \
  --id "$CONTRACT_ID" \
  --source "$STELLAR_SOURCE_ACCOUNT" \
  --network "$STELLAR_NETWORK_NAME" \
  --send yes \
  -- \
  release_transfer \
  --sender "$SENDER" \
  --transfer_id-file-path "$TMPDIR/transfer_id.bin"; then
  echo -e "${RED}release_transfer unexpectedly succeeded after failed proof submission.${NC}"
  exit 1
fi

echo -e "${GREEN}Fail-path demo behaved as expected.${NC}"
