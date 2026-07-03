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

if [[ ! -f "$TOKEN_ID_FILE" ]]; then
  printf 'Missing token id file: %s\n' "$TOKEN_ID_FILE" >&2
  exit 1
fi

TOKEN_ID="$(load_token_id)"
SENDER="$(sender_address)"
RECIPIENT="$(recipient_address)"

echo "Network   : $STELLAR_NETWORK_NAME"
echo "Token ID  : $TOKEN_ID"
echo "Sender    : $SENDER"
echo "Recipient : $RECIPIENT"

if [[ -f "$CONTRACT_ID_FILE" ]]; then
  CONTRACT_ID="$(load_contract_id)"
  echo "Contract  : $CONTRACT_ID"
else
  CONTRACT_ID=""
  echo "Contract  : <not deployed>"
fi

echo
echo "Sender balance:"
stellar contract invoke \
  --id "$TOKEN_ID" \
  --source "$STELLAR_SOURCE_ACCOUNT" \
  --network "$STELLAR_NETWORK_NAME" \
  -- \
  balance \
  --id "$SENDER"

echo
echo "Recipient balance:"
stellar contract invoke \
  --id "$TOKEN_ID" \
  --source "$STELLAR_SOURCE_ACCOUNT" \
  --network "$STELLAR_NETWORK_NAME" \
  -- \
  balance \
  --id "$RECIPIENT"

if [[ -n "$CONTRACT_ID" ]]; then
  echo
  echo "Escrow contract balance:"
  stellar contract invoke \
    --id "$TOKEN_ID" \
    --source "$STELLAR_SOURCE_ACCOUNT" \
    --network "$STELLAR_NETWORK_NAME" \
    -- \
    balance \
    --id "$CONTRACT_ID"
fi
