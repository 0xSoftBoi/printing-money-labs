// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  DiceGameFixed — corrected version for Chapter 10 lab Exercise 3
/// @dev    Two fixes:
///         FIX 1: Use blockhash(block.number - 1) — the previous block's
///                hash is available and unpredictable by players (though
///                still miner-manipulable; a VRF is the real solution).
///         FIX 2: Actually pay 2x on a win instead of 0.5x always.
contract DiceGameFixed {
    address public owner;
    uint256 public totalBets;
    uint256 public nonce;

    event RollResult(address indexed player, uint8 guess, uint8 result, bool won);

    error InsufficientBet();
    error InsufficientHouseFunds();
    error InvalidGuess();

    constructor() payable {
        owner = msg.sender;
    }

    function roll(uint8 guess) external payable {
        if (msg.value == 0)          revert InsufficientBet();
        if (guess < 1 || guess > 6)  revert InvalidGuess();
        if (address(this).balance < msg.value * 2) revert InsufficientHouseFunds();

        // FIX 1: blockhash(block.number - 1) is the most recent available hash.
        // Not production-grade randomness (validator can withhold blocks),
        // but it is not always zero. See Chapter 12 for the full randomness map.
        bytes32 seed   = blockhash(block.number - 1);
        uint8   result = uint8(uint256(keccak256(
            abi.encodePacked(seed, msg.sender, totalBets, ++nonce)
        )) % 6) + 1;

        totalBets++;

        // FIX 2: actually pay 2x on a correct guess
        if (guess == result) {
            payable(msg.sender).transfer(msg.value * 2);
            emit RollResult(msg.sender, guess, result, true);
        } else {
            // House keeps the bet — no partial refund
            emit RollResult(msg.sender, guess, result, false);
        }
    }

    function withdraw() external {
        require(msg.sender == owner, "not owner");
        payable(owner).transfer(address(this).balance);
    }

    receive() external payable {}
}
