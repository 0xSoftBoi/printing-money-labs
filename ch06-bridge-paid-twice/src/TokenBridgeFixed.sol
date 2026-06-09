// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./TokenBridge.sol";

/// @title  TokenBridgeFixed — idempotent release for Chapter 6 lab Exercise 3
/// @dev    One mapping + two lines closes the EDNI exploit entirely.
///         The fix makes release() a state machine: a depositId moves from
///         "unreleased" to "released" exactly once. Any subsequent call reverts.
contract TokenBridgeFixed {
    address public relayer;
    address public token;

    // FIX: track which depositIds have been consumed
    mapping(bytes32 => bool) public released;

    uint256 public totalReleased;

    event Released(bytes32 indexed depositId, address indexed to, uint256 amount);

    error Unauthorized();
    error AlreadyReleased();

    constructor(address _relayer, address _token) {
        relayer = _relayer;
        token   = _token;
    }

    /// FIX 1: check — revert if this depositId was already processed
    /// FIX 2: mark — set released[depositId] = true before transferring
    ///
    /// Order matters: mark before transfer to prevent reentrancy.
    function release(
        bytes32 depositId,
        address to,
        uint256 amount
    ) external {
        if (msg.sender != relayer)  revert Unauthorized();
        if (released[depositId])    revert AlreadyReleased();   // FIX 1
        released[depositId] = true;                              // FIX 2

        totalReleased += amount;
        IToken(token).transfer(to, amount);
        emit Released(depositId, to, amount);
    }

    function fund(uint256 amount) external {
        IToken(token).transferFrom(msg.sender, address(this), amount);
    }
}
