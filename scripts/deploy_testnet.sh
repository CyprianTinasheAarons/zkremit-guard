#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

export STELLAR_NETWORK_NAME="testnet"
export STELLAR_RPC_URL="https://soroban-testnet.stellar.org"
export STELLAR_NETWORK_PASSPHRASE="Test SDF Network ; September 2015"
refresh_network_paths

ensure_tools
build_payment_gate
ensure_account_funded
ensure_recipient_identity
ensure_issuer_identity
deploy_demo_token >/dev/null

echo -e "${BLUE}Deploying payment_gate to testnet...${NC}"
CONTRACT_ID="$(deploy_payment_gate)"
TOKEN_ID="$(load_token_id)"

echo -e "${GREEN}payment_gate deployed successfully!${NC}"
echo "Contract ID: $CONTRACT_ID"
echo "Token ID:    $TOKEN_ID"
echo "Saved to: $CONTRACT_ID_FILE"
