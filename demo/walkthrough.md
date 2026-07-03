# Demo Walkthrough

## Pass case

Use the built-in sample values:
- private balance: `120`
- required amount: `50`
- transfer id: `0x01` in the generated public inputs
- token amount escrowed: `50`

Expected flow:
1. deploy the demo token and `payment_gate`
2. observe sender token balance before escrow
3. call `create_transfer`
4. observe token transfer from sender to contract escrow
5. call `submit_proof`
6. observe `proof_verified`
7. call `release_transfer`
8. observe token transfer from escrow to recipient
9. observe `transfer_released`

Recommended commands:

```bash
./scripts/deploy_local.sh
STELLAR_NETWORK_NAME=local ./scripts/show_balances.sh
STELLAR_NETWORK_NAME=local ./scripts/demo_pass.sh
STELLAR_NETWORK_NAME=local ./scripts/show_balances.sh
```

## Fail case

The current fail demo uses:
- a corrupted proof blob with the same transfer context

Expected flow:
1. call `create_transfer`
2. observe token transfer from sender into escrow
3. submit an invalid proof
4. observe `proof_failed`
5. call `release_transfer`
6. observe rejection because the transfer is still pending proof
7. confirm escrow balance is still held by the contract

Recommended commands:

```bash
./scripts/deploy_local.sh
STELLAR_NETWORK_NAME=local ./scripts/show_balances.sh
STELLAR_NETWORK_NAME=local ./scripts/demo_fail.sh
STELLAR_NETWORK_NAME=local ./scripts/show_balances.sh
```

## Judge talking points

- the proof gates a real escrowed token release
- the raw balance never appears on-chain
- replay is blocked by binding proof inputs to `transfer_id`, `amount`, and `balance_commitment`
- the fail path leaves funds locked in escrow rather than paying out anyway
