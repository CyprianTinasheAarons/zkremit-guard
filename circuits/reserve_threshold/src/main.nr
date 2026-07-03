use dep::poseidon::poseidon2::Poseidon2;

fn main(
    balance: u64,
    salt: Field,
    transfer_id: pub Field,
    required_amount: pub u64,
    balance_commitment: pub Field,
) {
    assert(balance >= required_amount);

    let computed_commitment = Poseidon2::hash([balance as Field, salt, transfer_id], 3);
    assert(computed_commitment == balance_commitment);
}
