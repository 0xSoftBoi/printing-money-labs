// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  DestinationMint — remote-chain side of a lock-and-mint bridge
/// @notice VULNERABLE VERSION — Chapter 7 lab exercise
contract DestinationMint {
    address public relayer;

    mapping(address => uint256) public minted;
    uint256 public totalSupply;

    // BUG: no record of which commitIds have been minted against
    // A replay attack calls mint() twice with the same commitId

    event Minted(bytes32 indexed commitId, address indexed to, uint256 amount);
    event Burned(address indexed from, uint256 amount);

    error Unauthorized();
    error InsufficientBalance();

    constructor(address _relayer) {
        relayer = _relayer;
    }

    /// @dev BUG: no commitId consumption check — replay / double-mint possible
    function mint(bytes32 /* commitId */, address to, uint256 amount) external {
        if (msg.sender != relayer) revert Unauthorized();
        // MISSING: if (consumed[commitId]) revert AlreadyMinted();
        // MISSING: consumed[commitId] = true;
        minted[to]  += amount;
        totalSupply += amount;
        emit Minted(bytes32(0), to, amount);
    }

    function burn(uint256 amount) external {
        if (minted[msg.sender] < amount) revert InsufficientBalance();
        minted[msg.sender] -= amount;
        totalSupply        -= amount;
        emit Burned(msg.sender, amount);
    }
}
