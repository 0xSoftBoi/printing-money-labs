// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  PostQuantumBridge — VULNERABLE
/// @notice Claims to be post-quantum because it uses a lattice signature.
///         BUG: the lattice sig is INSIDE a Groth16 ZK proof.
///         Groth16 relies on elliptic curve pairings (BN254).
///         Shor's algorithm breaks BN254.
///         A quantum adversary attacks the PROOF, not the signature.
///         The lattice signature's post-quantum property is irrelevant.
contract PostQuantumBridge {
    address public relayer;

    // "ML-DSA-65 lattice signature" — verified inside the ZK proof
    // The bridge calls itself post-quantum because of this
    struct CrossChainMessage {
        bytes32 sourceHash;
        address recipient;
        uint256 amount;
        bytes   latticeSignature; // ML-DSA-65 — genuinely post-quantum
    }

    mapping(bytes32 => bool) public processed;

    // Mock Groth16 verifier — BN254 elliptic curve pairing
    // BUG: Groth16 on BN254 is NOT post-quantum — Shor breaks BN254
    IGroth16Verifier public zkVerifier;

    event MessageProcessed(bytes32 indexed msgHash, address recipient, uint256 amount);

    error AlreadyProcessed();
    error InvalidZKProof();
    error Unauthorized();

    constructor(address _relayer, address _zkVerifier) {
        relayer    = _relayer;
        zkVerifier = IGroth16Verifier(_zkVerifier);
    }

    /// @dev BUG: the lattice signature is a public input to a Groth16 proof.
    ///      A quantum computer that breaks BN254 can forge the Groth16 proof
    ///      entirely — it doesn't need to forge the lattice signature.
    ///      The "post-quantum" claim fails because the ZK proof system
    ///      wrapping the signature is quantum-vulnerable.
    function processMessage(
        CrossChainMessage calldata message,
        uint256[8] calldata zkProof,
        uint256[3] calldata publicInputs
        // publicInputs[0] = hash(latticeSignature)
        // publicInputs[1] = hash(message)
        // publicInputs[2] = attestedBlockNumber
    ) external {
        if (msg.sender != relayer) revert Unauthorized();

        bytes32 msgHash = keccak256(abi.encode(message));
        if (processed[msgHash]) revert AlreadyProcessed();

        // Verify the Groth16 proof — VULNERABLE to Shor's algorithm
        // A quantum adversary forges this proof without touching latticeSignature
        bool valid = zkVerifier.verifyProof(zkProof, publicInputs);
        if (!valid) revert InvalidZKProof();

        // At this point: the lattice sig was "verified" inside the ZK proof.
        // But the ZK proof itself just got forged by a quantum computer.
        // The lattice signature's post-quantum property never mattered.

        processed[msgHash] = true;
        // In a real bridge: transfer tokens to message.recipient
        emit MessageProcessed(msgHash, message.recipient, message.amount);
    }
}

/// @title  PostQuantumBridgeFixed — ZK proof system is also post-quantum
/// @dev    Replaces Groth16 (BN254) with a hash-based STARK system.
///         STARKs rely only on collision-resistant hash functions,
///         which are believed to be quantum-resistant.
///         Now both the signature AND the proof are post-quantum.
contract PostQuantumBridgeFixed {
    address public relayer;

    mapping(bytes32 => bool) public processed;

    // STARK verifier — hash-based, no elliptic curve pairings
    // Believed to be post-quantum (relies on hash collision resistance)
    IStarkVerifier public starkVerifier;

    event MessageProcessed(bytes32 indexed msgHash, address recipient, uint256 amount);
    error AlreadyProcessed();
    error InvalidSTARKProof();
    error Unauthorized();

    constructor(address _relayer, address _starkVerifier) {
        relayer       = _relayer;
        starkVerifier = IStarkVerifier(_starkVerifier);
    }

    function processMessage(
        PostQuantumBridge.CrossChainMessage calldata message,
        bytes calldata starkProof,
        bytes32[] calldata publicInputs
    ) external {
        if (msg.sender != relayer) revert Unauthorized();
        bytes32 msgHash = keccak256(abi.encode(message));
        if (processed[msgHash]) revert AlreadyProcessed();

        // FIX: STARK proof — no elliptic curve, no BN254, no Shor vulnerability
        bool valid = starkVerifier.verifyProof(starkProof, publicInputs);
        if (!valid) revert InvalidSTARKProof();

        processed[msgHash] = true;
        emit MessageProcessed(msgHash, message.recipient, message.amount);
    }
}

interface IGroth16Verifier {
    function verifyProof(uint256[8] calldata proof, uint256[3] calldata inputs)
        external view returns (bool);
}

interface IStarkVerifier {
    function verifyProof(bytes calldata proof, bytes32[] calldata inputs)
        external view returns (bool);
}
