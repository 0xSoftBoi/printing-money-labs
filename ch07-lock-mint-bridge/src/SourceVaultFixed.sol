// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  SourceVaultFixed — patched version for Chapter 7 lab exercise 3
contract SourceVaultFixed {
    address public owner;
    address public relayer;

    mapping(address  => uint256) public locked;
    mapping(bytes32  => bool)    public committed;
    mapping(bytes32  => bool)    public finalized;
    mapping(bytes32  => bool)    public refunded;
    uint256 public totalLocked;

    event Deposit(address indexed user, uint256 amount, bytes32 commitId);
    event Finalized(bytes32 indexed commitId);
    event Refunded(bytes32 indexed commitId, address indexed user, uint256 amount);

    error Unauthorized();
    error CommitIdMismatch();
    error AlreadyFinalized();
    error AlreadyRefunded();
    error NothingToRefund();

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

    /// FIX 1: verify the commitId was actually committed on this chain
    /// FIX 2: mark it finalized so refund() can no longer claim it
    function finalize(bytes32 commitId) external {
        if (msg.sender != relayer)  revert Unauthorized();
        if (!committed[commitId])   revert CommitIdMismatch();
        if (finalized[commitId])    revert AlreadyFinalized();
        finalized[commitId] = true;
        emit Finalized(commitId);
    }

    /// FIX 3: block refund if the commit was already finalized (mint occurred)
    function refund(bytes32 commitId, address user, uint256 amount) external {
        if (msg.sender != relayer)  revert Unauthorized();
        if (finalized[commitId])    revert AlreadyFinalized();
        if (refunded[commitId])     revert AlreadyRefunded();
        if (locked[user] < amount)  revert NothingToRefund();
        refunded[commitId] = true;
        locked[user] -= amount;
        totalLocked  -= amount;
        (bool ok,) = user.call{value: amount}("");
        require(ok, "transfer failed");
        emit Refunded(commitId, user, amount);
    }

    receive() external payable {}
}
