use num_bigint::BigUint;
use soroban_poseidon::{poseidon2_hash, Field};
use soroban_sdk::{crypto::BnScalar, Bytes, Env, U256, Vec as SorobanVec};
use std::{fs, path::Path};

fn be32_from_biguint(x: &BigUint) -> [u8; 32] {
    let mut be = x.to_bytes_be();
    if be.len() > 32 {
        be = be[be.len() - 32..].to_vec();
    }

    let mut out = [0u8; 32];
    let start = 32 - be.len();
    out[start..].copy_from_slice(&be);
    out
}

fn biguint_from_dec(s: &str) -> BigUint {
    BigUint::parse_bytes(s.as_bytes(), 10).expect("invalid decimal")
}

fn parse_value(content: &str, key: &str) -> BigUint {
    for line in content.lines() {
        let trimmed = line.trim();
        let prefix = format!("{key} = ");
        if trimmed.starts_with(&prefix) {
            let value = trimmed
                .split('=')
                .nth(1)
                .expect("value after =")
                .trim()
                .trim_matches('"');
            return biguint_from_dec(value);
        }
    }

    panic!("missing {key}")
}

fn compute_commitment(env: &Env, balance: &BigUint, salt: &BigUint, transfer_id: &BigUint) -> BigUint {
    let modulus = <BnScalar as Field>::modulus(env);
    let mut inputs = SorobanVec::new(env);

    for value in [balance, salt, transfer_id] {
        let bytes = Bytes::from_array(env, &be32_from_biguint(value));
        inputs.push_back(U256::from_be_bytes(env, &bytes).rem_euclid(&modulus));
    }

    let out = poseidon2_hash::<4, BnScalar>(env, &inputs);
    let out_bytes = out.to_be_bytes();
    let mut out_arr = [0u8; 32];
    out_bytes.copy_into_slice(&mut out_arr);
    BigUint::from_bytes_be(&out_arr)
}

fn upsert_balance_commitment(content: &str, commitment: &BigUint) -> String {
    let mut replaced = false;
    let mut out = String::new();

    for line in content.lines() {
        if line.trim_start().starts_with("balance_commitment = ") {
            out.push_str(&format!("balance_commitment = \"{}\"\n", commitment));
            replaced = true;
        } else {
            out.push_str(line);
            out.push('\n');
        }
    }

    if !replaced {
        if !out.ends_with('\n') {
            out.push('\n');
        }
        out.push_str(&format!("balance_commitment = \"{}\"\n", commitment));
    }

    out
}

fn main() {
    let env = Env::default();
    env.cost_estimate().budget().reset_unlimited();

    let prover_path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../circuits/reserve_threshold/Prover.toml");
    let content = fs::read_to_string(&prover_path).expect("read Prover.toml");

    let balance = parse_value(&content, "balance");
    let salt = parse_value(&content, "salt");
    let transfer_id = parse_value(&content, "transfer_id");
    let commitment = compute_commitment(&env, &balance, &salt, &transfer_id);

    let updated = upsert_balance_commitment(&content, &commitment);
    fs::write(&prover_path, updated).expect("write Prover.toml");

    println!("balance_commitment={commitment}");
}
