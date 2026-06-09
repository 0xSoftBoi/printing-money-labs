// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  TokenBridge — destination-chain release contract
/// @notice VULNERABLE VERSION — Chapter 6 lab exercise
/// @dev    The relayer calls release() on every Deposit event it observes.
///         Event delivery is not exactly-once: a reorg, reconnect, or restart
///         causes the relayer to re-deliver the same event.
///         The contract has no idempotency guard — it pays twice.
contract TokenBridge {
    address public relayer;
    address public token;

    // BUG: no record of which depositIds have been released
    // The fix is one mapping and two lines. Find them in Exercise 1.

    uint256 public totalReleased;

    event Released(bytes32 indexed depositId, address indexed to, uint256 amount);

    error Unauthorized();
    // AlreadyReleased is declared but never used — the bug
    error AlreadyReleased();

    constructor(address _relayer, address _token) {
        relayer = _relayer;
        token   = _token;
    }

    /// @dev BUG: called on every Deposit event observed by the relayer.
    ///      No check that depositId was not already released.
    ///      A chain reorg, relayer restart, or reconnect re-delivers
    ///      the event and this function releases tokens a second time.
    function release(
        bytes32 depositId,
        address to,
        uint256 amount
    ) external {
        if (msg.sender != relayer) revert Unauthorized();
        // MISSING: if (released[depositId]) revert AlreadyReleased();
        // MISSING: released[depositId] = true;

        totalReleased += amount;
        IToken(token).transfer(to, amount);
        emit Released(depositId, to, amount);
    }

    function fund(uint256 amount) external {
        IToken(token).transferFrom(msg.sender, address(this), amount);
    }
}

/// @title  SimpleToken — minimal ERC-20 for the lab
contract SimpleToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    uint256 public totalSupply;
    string  public name   = "Bridge Token";
    string  public symbol = "BRT";

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);

    constructor(uint256 supply) {
        totalSupply             = supply;
        balanceOf[msg.sender]   = supply;
        emit Transfer(address(0), msg.sender, supply);
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "insufficient");
        balanceOf[msg.sender] -= amount;
        balanceOf[to]         += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(balanceOf[from] >= amount, "insufficient");
        require(allowance[from][msg.sender] >= amount, "allowance");
        allowance[from][msg.sender] -= amount;
        balanceOf[from]             -= amount;
        balanceOf[to]               += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}

interface IToken {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address) external view returns (uint256);
}
