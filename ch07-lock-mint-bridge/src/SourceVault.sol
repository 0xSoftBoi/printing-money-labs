// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  SourceVault — home-chain side of a lock-and-mint bridge
/// @notice VULNERABLE VERSION — Chapter 7 lab exercise
contract SourceVault {
    address public owner;
    address public relayer;

    mapping(address => uint256) public locked;
    mapping(bytes32 => bool)    public committed;
    uint256 public totalLocked;

    event Deposit(address indexed user, uint256 amount, bytes32 commitId);
    event Finalized(bytes32 indexed commitId);
    event Refunded(bytes32 indexed commitId, address indexed user, uint256 amount);

    error Unauthorized();
    error NothingToRefund();
    // Declared but never checked — the bug lives here
    error CommitIdMismatch();

    constructor(address _relayer) {
        owner   = msg.sender;
        relayer = _relayer;
    }

    function deposit() external payable returns (bytes32 commitId) {
        require(msg.value > 0, "zero deposit");
        commitId = keccak256(
            abi.encodePacked(msg.sender, msg.value, block.timestamp, totalLocked)
        );
        locked[msg.sender] += msg.value;
        totalLocked        += msg.value;
        committed[commitId] = true;
        emit Deposit(msg.sender, msg.value, commitId);
    }

    /// @dev BUG: relayer can finalize any commitId, including fabricated ones
    function finalize(bytes32 commitId) external {
        if (msg.sender != relayer) revert Unauthorized();
        // MISSING: if (!committed[commitId]) revert CommitIdMismatch();
        emit Finalized(commitId);
    }

    /// @dev BUG: no check that finalize() was NOT called — double-spend path
    function refund(bytes32 commitId, address user, uint256 amount) external {
        if (msg.sender != relayer) revert Unauthorized();
        if (locked[user] < amount) revert NothingToRefund();
        locked[user] -= amount;
        totalLocked  -= amount;
        (bool ok,) = user.call{value: amount}("");
        require(ok, "transfer failed");
        emit Refunded(commitId, user, amount);
    }

    receive() external payable {}
}
