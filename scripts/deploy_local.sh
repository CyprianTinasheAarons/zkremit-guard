#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

export STELLAR_NETWORK_NAME="local"
refresh_network_paths

ensure_tools
ensure_localnet_running
build_payment_gate
ensure_account_funded
ensure_recipient_identity
ensure_issuer_identity
deploy_demo_token >/dev/null

echo -e "${BLUE}Deploying payment_gate to localnet...${NC}"
CONTRACT_ID="$(deploy_payment_gate)"
TOKEN_ID="$(load_token_id)"

echo -e "${GREEN}payment_gate deployed successfully!${NC}"
echo "Contract ID: $CONTRACT_ID"
echo "Token ID:    $TOKEN_ID"
echo "Saved to: $CONTRACT_ID_FILE"
