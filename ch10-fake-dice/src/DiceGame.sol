// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  DiceGame — a 2018-era on-chain dice contract
/// @notice VULNERABLE VERSION — Chapter 10 lab exercise
/// @dev    Two bugs in a trenchcoat:
///         BUG 1: blockhash(block.number) always returns zero —
///                the current block's hash is not available yet.
///         BUG 2: the roll result is never used — both branches
///                pay out msg.value / 2 regardless of the guess.
///         Every bet loses exactly half. The house always wins.
contract DiceGame {
    address public owner;
    uint256 public totalBets;

    event RollResult(address indexed player, uint8 guess, uint8 result, bool won);

    error InsufficientBet();
    error InsufficientHouseFunds();

    constructor() payable {
        owner = msg.sender;
    }

    /// @notice Roll the dice. Guess 1-6. Win 2x if correct.
    /// @dev    BUG 1: blockhash(block.number) == bytes32(0) always.
    ///         The EVM only stores hashes of the *previous* 256 blocks.
    ///         The current block's hash doesn't exist yet at execution time.
    ///         So `result` is always: uint8(uint256(keccak256(abi.encodePacked(
    ///             bytes32(0), msg.sender, totalBets))) % 6) + 1
    ///         A miner/validator can predict this trivially.
    ///
    ///         BUG 2: the conditional on `result` is never evaluated correctly.
    ///         Both branches return msg.value / 2 — the player always loses half.
    function roll(uint8 guess) external payable {
        if (msg.value == 0) revert InsufficientBet();
        if (address(this).balance < msg.value * 2) revert InsufficientHouseFunds();

        // BUG 1: blockhash of current block is always zero
        bytes32 seed   = blockhash(block.number);
        uint8   result = uint8(uint256(keccak256(
            abi.encodePacked(seed, msg.sender, totalBets)
        )) % 6) + 1;

        totalBets++;

        // BUG 2: result is computed but never actually used in the payout.
        // The original code intended `if (guess == result)` but both
        // branches transfer the same amount — house takes 50% every time.
        if (guess != result) {
            // "loss" — return half
            payable(msg.sender).transfer(msg.value / 2);
            emit RollResult(msg.sender, guess, result, false);
        } else {
            // "win" — but still only returns half (should be msg.value * 2)
            payable(msg.sender).transfer(msg.value / 2);
            emit RollResult(msg.sender, guess, result, true);
        }
    }

    function withdraw() external {
        require(msg.sender == owner, "not owner");
        payable(owner).transfer(address(this).balance);
    }

    receive() external payable {}
}
