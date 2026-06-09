// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  ChessSettlement — VULNERABLE ZK settlement contract
/// @notice Chapter 14 lab: the proof verifies correctly but proves the wrong thing.
///         The contract verifies that a valid game state transition occurred
///         but does NOT verify that the transition starts from THIS game's state.
///         An attacker can steal any in-progress game by submitting a valid proof
///         for a *different* game's final state.
contract ChessSettlement {
    struct Game {
        address playerA;
        address playerB;
        bytes32 boardCommitment;  // Poseidon hash of current board
        bool    settled;
        address winner;
    }

    mapping(uint256 => Game) public games;
    uint256 public gameCount;

    // Mock verifier — in production this would be a Groth16 verifier contract
    IVerifier public verifier;

    event GameCreated(uint256 indexed id, address playerA, address playerB);
    event GameSettled(uint256 indexed id, address winner);

    error GameNotFound();
    error AlreadySettled();
    error InvalidProof();

    constructor(address _verifier) {
        verifier = IVerifier(_verifier);
    }

    function createGame(address playerB, bytes32 boardCommitment)
        external returns (uint256 id)
    {
        id = gameCount++;
        games[id] = Game({
            playerA:         msg.sender,
            playerB:         playerB,
            boardCommitment: boardCommitment,
            settled:         false,
            winner:          address(0)
        });
        emit GameCreated(id, msg.sender, playerB);
    }

    /// @dev BUG: verifies proof is valid for SOME game state transition,
    ///           but does NOT check that publicInputs.prevBoardCommitment
    ///           matches THIS game's current boardCommitment.
    ///           An attacker submits a valid proof from a different game
    ///           to steal any in-progress game.
    function settleGame(
        uint256 gameId,
        address claimedWinner,
        uint256[8] calldata proof,
        uint256[2] calldata publicInputs  // [prevBoardHash, finalBoardHash]
    ) external {
        Game storage game = games[gameId];
        if (game.playerA == address(0)) revert GameNotFound();
        if (game.settled)               revert AlreadySettled();

        // Verify the ZK proof
        bool valid = verifier.verify(proof, publicInputs);
        if (!valid) revert InvalidProof();

        // BUG: publicInputs[0] is the "previous board commitment" in the proof,
        // but we never check it equals game.boardCommitment.
        // An attacker can use a valid proof from ANY game to settle THIS one.
        //
        // MISSING: require(
        //     bytes32(publicInputs[0]) == game.boardCommitment,
        //     "proof not for this game"
        // );

        game.settled = true;
        game.winner  = claimedWinner;
        emit GameSettled(gameId, claimedWinner);
    }
}

/// @title  ChessSettlementFixed
contract ChessSettlementFixed {
    struct Game {
        address playerA;
        address playerB;
        bytes32 boardCommitment;
        bool    settled;
        address winner;
    }

    mapping(uint256 => Game) public games;
    uint256 public gameCount;
    IVerifier public verifier;

    event GameCreated(uint256 indexed id, address playerA, address playerB);
    event GameSettled(uint256 indexed id, address winner);

    error GameNotFound();
    error AlreadySettled();
    error InvalidProof();
    error WrongGame();

    constructor(address _verifier) { verifier = IVerifier(_verifier); }

    function createGame(address playerB, bytes32 boardCommitment)
        external returns (uint256 id)
    {
        id = gameCount++;
        games[id] = Game(msg.sender, playerB, boardCommitment, false, address(0));
        emit GameCreated(id, msg.sender, playerB);
    }

    function settleGame(
        uint256 gameId,
        address claimedWinner,
        uint256[8] calldata proof,
        uint256[2] calldata publicInputs
    ) external {
        Game storage game = games[gameId];
        if (game.playerA == address(0)) revert GameNotFound();
        if (game.settled)               revert AlreadySettled();

        bool valid = verifier.verify(proof, publicInputs);
        if (!valid) revert InvalidProof();

        // FIX: verify the proof is for THIS game's board state
        if (bytes32(publicInputs[0]) != game.boardCommitment) revert WrongGame();

        game.settled = true;
        game.winner  = claimedWinner;
        emit GameSettled(gameId, claimedWinner);
    }
}

/// @title  MockVerifier — accepts any proof where publicInputs[1] != 0
/// @dev    Simulates a real Groth16 verifier for lab testing purposes.
///         A "valid" proof is one where the public outputs are non-zero.
contract MockVerifier {
    function verify(uint256[8] calldata, uint256[2] calldata publicInputs)
        external pure returns (bool)
    {
        // In production: actual pairing check
        // Here: any proof with non-zero public inputs is "valid"
        return publicInputs[0] != 0 && publicInputs[1] != 0;
    }
}

interface IVerifier {
    function verify(uint256[8] calldata proof, uint256[2] calldata publicInputs)
        external view returns (bool);
}
