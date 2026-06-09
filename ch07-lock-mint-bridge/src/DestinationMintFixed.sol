// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  DestinationMintFixed — patched version for Chapter 7 lab exercise 3
contract DestinationMintFixed {
    address public relayer;

    mapping(address => uint256) public minted;
    mapping(bytes32 => bool)    public consumed;
    uint256 public totalSupply;

    event Minted(bytes32 indexed commitId, address indexed to, uint256 amount);
    event Burned(address indexed from, uint256 amount);

    error Unauthorized();
    error AlreadyMinted();
    error InsufficientBalance();

    constructor(address _relayer) {
        relayer = _relayer;
    }

    /// FIX: consume the commitId on first mint; replay reverts
    function mint(bytes32 commitId, address to, uint256 amount) external {
        if (msg.sender != relayer) revert Unauthorized();
        if (consumed[commitId])    revert AlreadyMinted();
        consumed[commitId] = true;
        minted[to]  += amount;
        totalSupply += amount;
        emit Minted(commitId, to, amount);
    }

    function burn(uint256 amount) external {
        if (minted[msg.sender] < amount) revert InsufficientBalance();
        minted[msg.sender] -= amount;
        totalSupply        -= amount;
        emit Burned(msg.sender, amount);
    }
}
