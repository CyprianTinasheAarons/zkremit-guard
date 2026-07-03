#![no_std]

use soroban_sdk::{contract, contracterror, contractevent, contractimpl, contracttype, symbol_short, token::Client as TokenClient, Address, Bytes, BytesN, Env, Symbol};
use ultrahonk_soroban_verifier::{UltraHonkVerifier, VkLoadError, PROOF_BYTES};

type ContractResult<T> = core::result::Result<T, PaymentGateError>;

#[contracttype]
#[derive(Clone, Debug, Eq, PartialEq)]
pub enum TransferStatus {
    PendingProof,
    ProofVerified,
    Released,
    Cancelled,
}

#[contracttype]
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Transfer {
    pub id: BytesN<32>,
    pub sender: Address,
    pub recipient: Address,
    pub amount: i128,
    pub status: TransferStatus,
    pub created_at: u64,
    pub proof_hash: Option<BytesN<32>>,
}

#[contractevent]
pub struct TransferCreated {
    #[topic]
    pub transfer_id: BytesN<32>,
    pub amount: i128,
}

#[contractevent]
pub struct ProofFailed {
    #[topic]
    pub transfer_id: BytesN<32>,
    pub code: u32,
}

#[contractevent]
pub struct ProofVerified {
    #[topic]
    pub transfer_id: BytesN<32>,
    pub balance_commitment: BytesN<32>,
}

#[contractevent]
pub struct TransferReleased {
    #[topic]
    pub transfer_id: BytesN<32>,
    pub amount: i128,
}

#[contracttype]
#[derive(Clone)]
enum DataKey {
    Token,
    Transfer(BytesN<32>),
}

#[contracterror]
#[derive(Copy, Clone, Debug, Eq, PartialEq)]
#[repr(u32)]
pub enum PaymentGateError {
    TransferAlreadyExists = 1,
    TransferNotFound = 2,
    InvalidAmount = 3,
    Unauthorized = 4,
    ProofStillPending = 5,
    InvalidProof = 6,
    TransferAlreadyReleased = 7,
    TransferNotPendingProof = 8,
    VkInvalidLength = 9,
    VkInvalidParameters = 10,
    ProofParseError = 11,
    VerificationFailed = 12,
    VkNotSet = 13,
    AlreadyInitialized = 14,
    InvalidPublicInputs = 15,
    PublicInputsMismatch = 16,
    TokenNotSet = 17,
}

#[contract]
pub struct PaymentGate;

#[contractimpl]
impl PaymentGate {
    fn key_vk() -> Symbol {
        symbol_short!("vk")
    }

    pub fn __constructor(
        env: Env,
        vk_bytes: Bytes,
        token: Address,
    ) -> Result<(), PaymentGateError> {
        if env.storage().instance().has(&Self::key_vk()) {
            return Err(PaymentGateError::AlreadyInitialized);
        }

        let _ = UltraHonkVerifier::new(&env, &vk_bytes).map_err(|err| match err {
            VkLoadError::WrongLength => PaymentGateError::VkInvalidLength,
            VkLoadError::InvalidParameters => PaymentGateError::VkInvalidParameters,
        })?;

        env.storage().instance().set(&Self::key_vk(), &vk_bytes);
        env.storage().instance().set(&DataKey::Token, &token);
        Ok(())
    }

    pub fn vk_bytes(env: Env) -> Result<Bytes, PaymentGateError> {
        env.storage()
            .instance()
            .get(&Self::key_vk())
            .ok_or(PaymentGateError::VkNotSet)
    }

    pub fn token(env: Env) -> Result<Address, PaymentGateError> {
        env.storage()
            .instance()
            .get(&DataKey::Token)
            .ok_or(PaymentGateError::TokenNotSet)
    }

    pub fn create_transfer(
        env: Env,
        sender: Address,
        recipient: Address,
        amount: i128,
        transfer_id: BytesN<32>,
    ) -> Result<(), PaymentGateError> {
        sender.require_auth();

        if amount <= 0 || amount > u64::MAX as i128 {
            return Err(PaymentGateError::InvalidAmount);
        }

        let key = transfer_key(&transfer_id);
        if env.storage().persistent().has(&key) {
            return Err(PaymentGateError::TransferAlreadyExists);
        }

        let transfer = Transfer {
            id: transfer_id.clone(),
            sender,
            recipient,
            amount,
            status: TransferStatus::PendingProof,
            created_at: env.ledger().timestamp(),
            proof_hash: None,
        };

        escrow_tokens(&env, &transfer)?;

        save_transfer(&env, &transfer);
        TransferCreated {
            transfer_id,
            amount: transfer.amount,
        }
        .publish(&env);

        Ok(())
    }

    pub fn submit_proof(
        env: Env,
        sender: Address,
        transfer_id: BytesN<32>,
        required_amount: i128,
        balance_commitment: BytesN<32>,
        public_inputs: Bytes,
        proof_bytes: Bytes,
    ) -> Result<(), PaymentGateError> {
        sender.require_auth();

        if proof_bytes.len() as usize != PROOF_BYTES {
            return Err(PaymentGateError::ProofParseError);
        }

        let mut transfer = load_transfer(&env, &transfer_id)?;
        ensure_sender(&transfer, &sender)?;

        if transfer.status != TransferStatus::PendingProof {
            return Err(PaymentGateError::TransferNotPendingProof);
        }

        if transfer.amount != required_amount {
            return Err(PaymentGateError::PublicInputsMismatch);
        }

        let expected_public_inputs = expected_public_inputs(
            &env,
            &transfer_id,
            required_amount,
            &balance_commitment,
        )?;

        if public_inputs != expected_public_inputs {
            return Err(PaymentGateError::PublicInputsMismatch);
        }

        if let Err(err) = verify_proof(
            &env,
            &public_inputs,
            &proof_bytes,
        ) {
            ProofFailed {
                transfer_id,
                code: err as u32,
            }
            .publish(&env);
            return Err(err);
        }

        transfer.status = TransferStatus::ProofVerified;
        transfer.proof_hash = Some(env.crypto().sha256(&proof_bytes).into());

        save_transfer(&env, &transfer);
        ProofVerified {
            transfer_id: transfer.id.clone(),
            balance_commitment,
        }
        .publish(&env);

        Ok(())
    }

    pub fn release_transfer(
        env: Env,
        sender: Address,
        transfer_id: BytesN<32>,
    ) -> Result<(), PaymentGateError> {
        sender.require_auth();

        let mut transfer = load_transfer(&env, &transfer_id)?;
        ensure_sender(&transfer, &sender)?;

        if transfer.status == TransferStatus::Released {
            return Err(PaymentGateError::TransferAlreadyReleased);
        }

        if transfer.status != TransferStatus::ProofVerified {
            return Err(PaymentGateError::ProofStillPending);
        }

        release_escrowed_tokens(&env, &transfer)?;
        transfer.status = TransferStatus::Released;
        save_transfer(&env, &transfer);

        TransferReleased {
            transfer_id: transfer.id.clone(),
            amount: transfer.amount,
        }
        .publish(&env);

        Ok(())
    }

    pub fn get_transfer(env: Env, transfer_id: BytesN<32>) -> Option<Transfer> {
        env.storage().persistent().get(&transfer_key(&transfer_id))
    }
}

fn transfer_key(transfer_id: &BytesN<32>) -> DataKey {
    DataKey::Transfer(transfer_id.clone())
}

fn load_transfer(env: &Env, transfer_id: &BytesN<32>) -> ContractResult<Transfer> {
    env.storage()
        .persistent()
        .get(&transfer_key(transfer_id))
        .ok_or(PaymentGateError::TransferNotFound)
}

fn save_transfer(env: &Env, transfer: &Transfer) {
    env.storage()
        .persistent()
        .set(&transfer_key(&transfer.id), transfer);
}

fn ensure_sender(transfer: &Transfer, sender: &Address) -> ContractResult<()> {
    if transfer.sender != *sender {
        return Err(PaymentGateError::Unauthorized);
    }

    Ok(())
}

fn verify_proof(env: &Env, public_inputs: &Bytes, proof_bytes: &Bytes) -> ContractResult<()> {
    let vk_bytes: Bytes = env
        .storage()
        .instance()
        .get(&PaymentGate::key_vk())
        .ok_or(PaymentGateError::VkNotSet)?;

    let verifier = UltraHonkVerifier::new(env, &vk_bytes).map_err(|err| match err {
        VkLoadError::WrongLength => PaymentGateError::VkInvalidLength,
        VkLoadError::InvalidParameters => PaymentGateError::VkInvalidParameters,
    })?;

    verifier
        .verify(env, proof_bytes, public_inputs)
        .map_err(|_| PaymentGateError::VerificationFailed)
}

fn expected_public_inputs(
    env: &Env,
    transfer_id: &BytesN<32>,
    required_amount: i128,
    balance_commitment: &BytesN<32>,
) -> ContractResult<Bytes> {
    if required_amount <= 0 || required_amount > u64::MAX as i128 {
        return Err(PaymentGateError::InvalidAmount);
    }

    let mut out = Bytes::new(env);
    out.append(&Bytes::from_array(env, &transfer_id.to_array()));
    out.append(&Bytes::from_array(env, &u64_to_be32(required_amount as u64)));
    out.append(&Bytes::from_array(env, &balance_commitment.to_array()));

    if out.len() != 96 {
        return Err(PaymentGateError::InvalidPublicInputs);
    }

    Ok(out)
}

fn u64_to_be32(value: u64) -> [u8; 32] {
    let mut out = [0u8; 32];
    out[24..32].copy_from_slice(&value.to_be_bytes());
    out
}

fn token_client(env: &Env) -> ContractResult<TokenClient<'_>> {
    let token: Address = env
        .storage()
        .instance()
        .get(&DataKey::Token)
        .ok_or(PaymentGateError::TokenNotSet)?;
    Ok(TokenClient::new(env, &token))
}

fn escrow_tokens(env: &Env, transfer: &Transfer) -> ContractResult<()> {
    let token = token_client(env)?;
    token.transfer(
        &transfer.sender,
        env.current_contract_address(),
        &transfer.amount,
    );
    Ok(())
}

fn release_escrowed_tokens(env: &Env, transfer: &Transfer) -> ContractResult<()> {
    let token = token_client(env)?;
    token.transfer(
        &env.current_contract_address(),
        transfer.recipient.clone(),
        &transfer.amount,
    );
    Ok(())
}
