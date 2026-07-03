#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RS_ROOT="$ROOT_DIR/rs-soroban-ultrahonk"

if [ -f "$ROOT_DIR/.env" ]; then
  set -a
  source "$ROOT_DIR/.env"
  set +a
fi

export STELLAR_NETWORK_NAME="${STELLAR_NETWORK_NAME:-local}"

case "$STELLAR_NETWORK_NAME" in
  testnet)
    export STELLAR_RPC_URL="${STELLAR_RPC_URL:-https://soroban-testnet.stellar.org}"
    export STELLAR_NETWORK_PASSPHRASE="${STELLAR_NETWORK_PASSPHRASE:-Test SDF Network ; September 2015}"
    ;;
  mainnet)
    export STELLAR_RPC_URL="${STELLAR_RPC_URL:-https://mainnet.sorobanrpc.com}"
    export STELLAR_NETWORK_PASSPHRASE="${STELLAR_NETWORK_PASSPHRASE:-Public Global Stellar Network ; September 2015}"
    ;;
  *)
    export STELLAR_RPC_URL="${STELLAR_RPC_URL:-http://localhost:8000/soroban/rpc}"
    export STELLAR_NETWORK_PASSPHRASE="${STELLAR_NETWORK_PASSPHRASE:-Standalone Network ; February 2017}"
    ;;
esac

if [[ "${GITHUB_ACTIONS:-false}" == "true" ]]; then
  export STELLAR_DEPLOY_RETRIES="${STELLAR_DEPLOY_RETRIES:-90}"
  export STELLAR_DEPLOY_RETRY_INTERVAL="${STELLAR_DEPLOY_RETRY_INTERVAL:-10}"
  export STELLAR_HEALTH_RETRIES="${STELLAR_HEALTH_RETRIES:-150}"
  export STELLAR_HEALTH_RETRY_INTERVAL="${STELLAR_HEALTH_RETRY_INTERVAL:-2}"
else
  export STELLAR_DEPLOY_RETRIES="${STELLAR_DEPLOY_RETRIES:-24}"
  export STELLAR_DEPLOY_RETRY_INTERVAL="${STELLAR_DEPLOY_RETRY_INTERVAL:-10}"
  export STELLAR_HEALTH_RETRIES="${STELLAR_HEALTH_RETRIES:-120}"
  export STELLAR_HEALTH_RETRY_INTERVAL="${STELLAR_HEALTH_RETRY_INTERVAL:-1}"
fi

export STELLAR_SOURCE_ACCOUNT="${STELLAR_SOURCE_ACCOUNT:-alice}"
export STELLAR_RECIPIENT_ACCOUNT="${STELLAR_RECIPIENT_ACCOUNT:-bob}"
export STELLAR_ISSUER_ACCOUNT="${STELLAR_ISSUER_ACCOUNT:-issuer}"
export STELLAR_CONTAINER_NAME="${STELLAR_CONTAINER_NAME:-stellar-local}"

export PAYMENT_GATE_WASM="$ROOT_DIR/contracts/payment_gate/target/wasm32v1-none/release/payment_gate.wasm"
export DATASET_DIR="$ROOT_DIR/circuits/reserve_threshold/target"
export PROVER_FILE="$ROOT_DIR/circuits/reserve_threshold/Prover.toml"
export STELLAR_ESCROW_ASSET_CODE="${STELLAR_ESCROW_ASSET_CODE:-ZKRM}"
export STELLAR_ESCROW_MINT_AMOUNT="${STELLAR_ESCROW_MINT_AMOUNT:-1000}"

export RED='\033[0;31m'
export GREEN='\033[0;32m'
export BLUE='\033[0;34m'
export NC='\033[0m'

refresh_network_paths() {
  export CONTRACT_ID_FILE="$ROOT_DIR/.payment_gate_contract_id.${STELLAR_NETWORK_NAME}"
  export TOKEN_ID_FILE="$ROOT_DIR/.payment_gate_token_id.${STELLAR_NETWORK_NAME}"
}

refresh_network_paths

ensure_tools() {
  for cmd in stellar cargo nargo bb; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      printf 'Missing dependency: %s\n' "$cmd" >&2
      exit 1
    fi
  done
}

ensure_localnet_running() {
  if [[ "$STELLAR_NETWORK_NAME" != "local" ]]; then
    return 0
  fi

  stellar network add local \
    --rpc-url "$STELLAR_RPC_URL" \
    --network-passphrase "$STELLAR_NETWORK_PASSPHRASE" >/dev/null 2>&1 || true
  stellar network use local >/dev/null 2>&1 || true

  if ! stellar network health >/dev/null 2>&1; then
    echo -e "${BLUE}Localnet not running, starting it...${NC}"
    start_localnet
  fi
}

start_localnet() {
  stellar container stop "$STELLAR_CONTAINER_NAME" >/dev/null 2>&1 || true

  echo -e "${BLUE}Starting Stellar localnet container ($STELLAR_CONTAINER_NAME)...${NC}"
  stellar container start local \
    --name "$STELLAR_CONTAINER_NAME" \
    --protocol-version 26 \
    --limits unlimited

  echo -e "${BLUE}Configuring network profile (local)...${NC}"
  stellar network add local \
    --rpc-url "$STELLAR_RPC_URL" \
    --network-passphrase "$STELLAR_NETWORK_PASSPHRASE" >/dev/null 2>&1 || true
  stellar network use local >/dev/null 2>&1 || true

  echo -e "${BLUE}Waiting for local network to become healthy ($STELLAR_HEALTH_RETRIES attempts)...${NC}"
  for _ in $(seq 1 "$STELLAR_HEALTH_RETRIES"); do
    if stellar network health >/dev/null 2>&1; then
      break
    fi
    sleep "$STELLAR_HEALTH_RETRY_INTERVAL"
  done

  echo -e "${BLUE}Waiting for friendbot to become ready...${NC}"
  for _ in $(seq 1 "$STELLAR_HEALTH_RETRIES"); do
    fb_status=$(curl -s -o /dev/null -w "%{http_code}" \
      "http://localhost:8000/friendbot?addr=GAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAWHG" \
      2>/dev/null || echo "000")
    if [[ "$fb_status" != "502" && "$fb_status" != "000" ]]; then
      echo -e "${GREEN}✓ Friendbot ready (HTTP $fb_status)${NC}"
      break
    fi
    sleep "$STELLAR_HEALTH_RETRY_INTERVAL"
  done
}

ensure_account_funded() {
  ensure_named_account_funded "$STELLAR_SOURCE_ACCOUNT"
}

ensure_named_account_funded() {
  local account="$1"
  STELLAR_NETWORK_NAME="$STELLAR_NETWORK_NAME" \
  STELLAR_RPC_URL="$STELLAR_RPC_URL" \
  STELLAR_NETWORK_PASSPHRASE="$STELLAR_NETWORK_PASSPHRASE" \
  STELLAR_SOURCE_ACCOUNT="$account" \
  STELLAR_CONTAINER_NAME="$STELLAR_CONTAINER_NAME" \
  STELLAR_DEPLOY_RETRIES="$STELLAR_DEPLOY_RETRIES" \
  STELLAR_DEPLOY_RETRY_INTERVAL="$STELLAR_DEPLOY_RETRY_INTERVAL" \
  STELLAR_HEALTH_RETRIES="$STELLAR_HEALTH_RETRIES" \
  STELLAR_HEALTH_RETRY_INTERVAL="$STELLAR_HEALTH_RETRY_INTERVAL" \
  "$RS_ROOT/scripts/fund_account.sh"
}

ensure_recipient_identity() {
  stellar keys generate "$STELLAR_RECIPIENT_ACCOUNT" 2>/dev/null || true
  ensure_named_account_funded "$STELLAR_RECIPIENT_ACCOUNT"
}

ensure_issuer_identity() {
  stellar keys generate "$STELLAR_ISSUER_ACCOUNT" 2>/dev/null || true
  ensure_named_account_funded "$STELLAR_ISSUER_ACCOUNT"
}

sender_address() {
  stellar keys address "$STELLAR_SOURCE_ACCOUNT" | tail -n 1 | tr -d '[:space:]'
}

recipient_address() {
  stellar keys address "$STELLAR_RECIPIENT_ACCOUNT" | tail -n 1 | tr -d '[:space:]'
}

build_payment_gate() {
  echo -e "${BLUE}Building reserve-threshold proof artifacts...${NC}"
  "$ROOT_DIR/scripts/build_proof.sh"

  echo -e "${BLUE}Building payment_gate WASM...${NC}"
  cargo build --release --target wasm32v1-none --manifest-path "$ROOT_DIR/contracts/payment_gate/Cargo.toml"
}

read_prover_value() {
  local key="$1"
  while IFS= read -r line; do
    case "$line" in
      "$key"*'='*)
        local value="${line#*=}"
        value="${value//[[:space:]\"]/}"
        printf '%s' "$value"
        return 0
        ;;
    esac
  done < "$PROVER_FILE"

  printf 'Missing %s in %s\n' "$key" "$PROVER_FILE" >&2
  exit 1
}

prepare_demo_files() {
  local tmpdir="$1"
  mkdir -p "$tmpdir"

  dd if="$DATASET_DIR/public_inputs" of="$tmpdir/transfer_id.bin" bs=1 count=32 status=none
  dd if="$DATASET_DIR/public_inputs" of="$tmpdir/balance_commitment.bin" bs=1 skip=64 count=32 status=none
  cp "$DATASET_DIR/public_inputs" "$tmpdir/public_inputs.bin"
  cp "$DATASET_DIR/proof" "$tmpdir/proof.bin"
}

load_contract_id() {
  if [[ -f "$CONTRACT_ID_FILE" ]]; then
    cat "$CONTRACT_ID_FILE"
    return 0
  fi

  printf 'Missing contract id file: %s\n' "$CONTRACT_ID_FILE" >&2
  exit 1
}

load_token_id() {
  if [[ -f "$TOKEN_ID_FILE" ]]; then
    cat "$TOKEN_ID_FILE"
    return 0
  fi

  printf 'Missing token id file: %s\n' "$TOKEN_ID_FILE" >&2
  exit 1
}

deploy_demo_token() {
  local issuer_address sender token_asset token_id

  issuer_address="$(stellar keys address "$STELLAR_ISSUER_ACCOUNT" | tail -n 1 | tr -d '[:space:]')"
  sender="$(sender_address)"
  token_asset="${STELLAR_ESCROW_ASSET_CODE}:${issuer_address}"
  token_id="$(stellar contract id asset --asset "$token_asset" --network "$STELLAR_NETWORK_NAME")"

  echo -e "${BLUE}Ensuring demo token contract exists for ${token_asset}...${NC}"
  stellar contract asset deploy \
    --asset "$token_asset" \
    --source "$STELLAR_ISSUER_ACCOUNT" \
    --network "$STELLAR_NETWORK_NAME" >/dev/null 2>&1 || true

  echo -e "${BLUE}Creating classic trustline for sender ${STELLAR_SOURCE_ACCOUNT}...${NC}"
  stellar tx new change-trust \
    --source "$STELLAR_SOURCE_ACCOUNT" \
    --network "$STELLAR_NETWORK_NAME" \
    --line "$token_asset" >/dev/null 2>&1 || true

  echo -e "${BLUE}Creating classic trustline for recipient ${STELLAR_RECIPIENT_ACCOUNT}...${NC}"
  stellar tx new change-trust \
    --source "$STELLAR_RECIPIENT_ACCOUNT" \
    --network "$STELLAR_NETWORK_NAME" \
    --line "$token_asset" >/dev/null 2>&1 || true

  echo -e "${BLUE}Minting demo token balance to ${STELLAR_SOURCE_ACCOUNT}...${NC}"
  stellar contract invoke \
    --id "$token_id" \
    --source "$STELLAR_ISSUER_ACCOUNT" \
    --network "$STELLAR_NETWORK_NAME" \
    --send yes \
    -- \
    mint \
    --to "$sender" \
    --amount "$STELLAR_ESCROW_MINT_AMOUNT" >/dev/null

  printf '%s\n' "$token_id" > "$TOKEN_ID_FILE"
  printf '%s\n' "$token_id"
}

deploy_payment_gate() {
  local contract_id token_id
  local deploy_ok=0

  token_id="$(load_token_id)"

  for attempt in $(seq 1 "$STELLAR_DEPLOY_RETRIES"); do
    echo "Deployment attempt $attempt/$STELLAR_DEPLOY_RETRIES..." >&2
    if contract_id=$(stellar contract deploy \
      --wasm "$PAYMENT_GATE_WASM" \
      --source "$STELLAR_SOURCE_ACCOUNT" \
      --network "$STELLAR_NETWORK_NAME" \
      -- \
      --vk_bytes-file-path "$DATASET_DIR/vk" \
      --token "$token_id"); then
      deploy_ok=1
      break
    fi
    echo -e "${RED}Deployment failed, retrying in ${STELLAR_DEPLOY_RETRY_INTERVAL}s...${NC}" >&2
    sleep "$STELLAR_DEPLOY_RETRY_INTERVAL"
  done

  if [[ "$deploy_ok" -ne 1 ]]; then
    echo -e "${RED}Failed to deploy contract after $STELLAR_DEPLOY_RETRIES attempts.${NC}" >&2
    exit 1
  fi

  printf '%s\n' "$contract_id" > "$CONTRACT_ID_FILE"
  printf '%s\n' "$contract_id"
}
