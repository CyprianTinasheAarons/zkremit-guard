use payment_gate::{PaymentGate, PaymentGateClient, PaymentGateError, TransferStatus};
use soroban_sdk::{
    testutils::{Address as _, Ledger},
    token::{Client as TokenClient, StellarAssetClient},
    Address, Bytes, BytesN, Env,
};

const REQUIRED_AMOUNT: i128 = 50;

fn test_env() -> Env {
    let env = Env::default();
    env.ledger().set_protocol_version(26);
    env.cost_estimate().budget().reset_unlimited();
    env.mock_all_auths();
    env
}

fn load_fixture(env: &Env) -> (Bytes, Bytes, Bytes, BytesN<32>, BytesN<32>) {
    let vk = Bytes::from_slice(
        env,
        include_bytes!("../../../circuits/reserve_threshold/target/vk"),
    );
    let proof = Bytes::from_slice(
        env,
        include_bytes!("../../../circuits/reserve_threshold/target/proof"),
    );
    let public_inputs = Bytes::from_slice(
        env,
        include_bytes!("../../../circuits/reserve_threshold/target/public_inputs"),
    );

    let public_input_bytes = bytes_to_vec(&public_inputs);
    let transfer_id = bytesn_from_slice(env, &public_input_bytes[0..32]);
    let balance_commitment = bytesn_from_slice(env, &public_input_bytes[64..96]);
    (vk, proof, public_inputs, transfer_id, balance_commitment)
}

fn bytesn_from_slice(env: &Env, slice: &[u8]) -> BytesN<32> {
    let arr: [u8; 32] = slice.try_into().expect("expected 32-byte slice");
    BytesN::from_array(env, &arr)
}

fn bytes_to_vec(bytes: &Bytes) -> Vec<u8> {
    let mut out = vec![0u8; bytes.len() as usize];
    bytes.copy_into_slice(&mut out);
    out
}

fn setup_token(env: &Env, sender: &Address, recipient: &Address) -> Address {
    let asset = env.register_stellar_asset_contract_v2(sender.clone());
    let token_id = asset.address();
    let token_admin = StellarAssetClient::new(env, &token_id);

    token_admin.mint(sender, &1_000);
    token_admin.trust(recipient);

    token_id
}

fn token_balance(env: &Env, token_id: &Address, owner: &Address) -> i128 {
    TokenClient::new(env, token_id).balance(owner)
}

#[test]
fn create_submit_release_happy_path() {
    let env = test_env();
    let (vk, proof, public_inputs, transfer_id, balance_commitment) = load_fixture(&env);

    let sender = Address::generate(&env);
    let recipient = Address::generate(&env);
    let token_id = setup_token(&env, &sender, &recipient);

    let contract_id = env.register(PaymentGate, (vk, token_id.clone()));
    let client = PaymentGateClient::new(&env, &contract_id);

    assert_eq!(token_balance(&env, &token_id, &sender), 1_000);
    assert_eq!(token_balance(&env, &token_id, &contract_id), 0);
    assert_eq!(token_balance(&env, &token_id, &recipient), 0);

    client.create_transfer(&sender, &recipient, &REQUIRED_AMOUNT, &transfer_id);
    let created = client
        .get_transfer(&transfer_id)
        .expect("transfer should exist after create");
    assert_eq!(created.status, TransferStatus::PendingProof);
    assert_eq!(token_balance(&env, &token_id, &sender), 950);
    assert_eq!(token_balance(&env, &token_id, &contract_id), 50);

    client.submit_proof(
        &sender,
        &transfer_id,
        &REQUIRED_AMOUNT,
        &balance_commitment,
        &public_inputs,
        &proof,
    );
    let verified = client
        .get_transfer(&transfer_id)
        .expect("transfer should exist after proof");
    assert_eq!(verified.status, TransferStatus::ProofVerified);
    assert!(verified.proof_hash.is_some());

    client.release_transfer(&sender, &transfer_id);
    let released = client
        .get_transfer(&transfer_id)
        .expect("transfer should exist after release");
    assert_eq!(released.status, TransferStatus::Released);
    assert_eq!(token_balance(&env, &token_id, &contract_id), 0);
    assert_eq!(token_balance(&env, &token_id, &recipient), 50);
}

#[test]
fn release_transfer_blocks_while_proof_is_pending() {
    let env = test_env();
    let (vk, _, _, transfer_id, _) = load_fixture(&env);

    let sender = Address::generate(&env);
    let recipient = Address::generate(&env);
    let token_id = setup_token(&env, &sender, &recipient);

    let contract_id = env.register(PaymentGate, (vk, token_id.clone()));

    env.as_contract(&contract_id, || {
        PaymentGate::create_transfer(
            env.clone(),
            sender.clone(),
            recipient.clone(),
            REQUIRED_AMOUNT,
            transfer_id.clone(),
        )
    })
    .expect("create_transfer ok");
    assert_eq!(token_balance(&env, &token_id, &contract_id), 50);

    let err = env
        .as_contract(&contract_id, || {
            PaymentGate::release_transfer(env.clone(), sender.clone(), transfer_id.clone())
        })
        .expect_err("release should fail before proof verification");
    assert_eq!(err as u32, PaymentGateError::ProofStillPending as u32);
    assert_eq!(token_balance(&env, &token_id, &contract_id), 50);
}

#[test]
fn submit_proof_rejects_mismatched_public_inputs() {
    let env = test_env();
    let (vk, proof, public_inputs, transfer_id, balance_commitment) = load_fixture(&env);

    let sender = Address::generate(&env);
    let recipient = Address::generate(&env);
    let token_id = setup_token(&env, &sender, &recipient);

    let contract_id = env.register(PaymentGate, (vk, token_id.clone()));

    env.as_contract(&contract_id, || {
        PaymentGate::create_transfer(
            env.clone(),
            sender.clone(),
            recipient.clone(),
            REQUIRED_AMOUNT,
            transfer_id.clone(),
        )
    })
    .expect("create_transfer ok");
    assert_eq!(token_balance(&env, &token_id, &contract_id), 50);

    let mut bad_inputs = bytes_to_vec(&public_inputs);
    bad_inputs[95] ^= 0x01;
    let bad_inputs = Bytes::from_slice(&env, &bad_inputs);

    let err = env
        .as_contract(&contract_id, || {
            PaymentGate::submit_proof(
                env.clone(),
                sender.clone(),
                transfer_id.clone(),
                REQUIRED_AMOUNT,
                balance_commitment.clone(),
                bad_inputs.clone(),
                proof.clone(),
            )
        })
        .expect_err("submit_proof should fail when public inputs are tampered");
    assert_eq!(err as u32, PaymentGateError::PublicInputsMismatch as u32);
    assert_eq!(token_balance(&env, &token_id, &contract_id), 50);
    assert_eq!(token_balance(&env, &token_id, &recipient), 0);
}

#[test]
fn released_transfers_cannot_be_replayed() {
    let env = test_env();
    let (vk, proof, public_inputs, transfer_id, balance_commitment) = load_fixture(&env);

    let sender = Address::generate(&env);
    let recipient = Address::generate(&env);
    let token_id = setup_token(&env, &sender, &recipient);

    let contract_id = env.register(PaymentGate, (vk, token_id.clone()));

    env.as_contract(&contract_id, || {
        PaymentGate::create_transfer(
            env.clone(),
            sender.clone(),
            recipient.clone(),
            REQUIRED_AMOUNT,
            transfer_id.clone(),
        )
    })
    .expect("create_transfer ok");

    env.as_contract(&contract_id, || {
        PaymentGate::submit_proof(
            env.clone(),
            sender.clone(),
            transfer_id.clone(),
            REQUIRED_AMOUNT,
            balance_commitment.clone(),
            public_inputs.clone(),
            proof.clone(),
        )
    })
    .expect("submit_proof ok");

    env.as_contract(&contract_id, || {
        PaymentGate::release_transfer(env.clone(), sender.clone(), transfer_id.clone())
    })
    .expect("release_transfer ok");

    let err = env
        .as_contract(&contract_id, || {
            PaymentGate::release_transfer(env.clone(), sender.clone(), transfer_id.clone())
        })
        .expect_err("release_transfer should not be replayable");
    assert_eq!(err as u32, PaymentGateError::TransferAlreadyReleased as u32);
    assert_eq!(token_balance(&env, &token_id, &contract_id), 0);
    assert_eq!(token_balance(&env, &token_id, &recipient), 50);
}
