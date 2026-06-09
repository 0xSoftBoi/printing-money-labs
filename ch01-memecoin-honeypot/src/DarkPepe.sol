// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  DarkPepe — the copy-pasted "token with a blacklist" template
/// @notice VULNERABLE VERSION — Chapter 1 lab exercise
/// @dev    Trades perfectly. Looks like every other ERC-20.
///         Also lets the deployer freeze any holder with one call.
///         Three owner levers:
///         1. blacklist(address, true) — freeze any holder permanently
///         2. setRule(bool, uint256, uint256) — gate trading until "started"
///         3. The contract mints 100% supply to deployer at construction
contract DarkPepe {
    address public owner;
    string  public name     = "DarkPepe";
    string  public symbol   = "DEPE";
    uint8   public decimals = 18;
    uint256 public totalSupply;

    mapping(address => uint256)                     public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    // THE BUG — owner can freeze any holder
    mapping(address => bool) public blacklists;

    // Trading gate — owner can block all transfers until they decide to start
    bool    public tradeStarted;
    address public uniswapPair;
    uint256 public maxBuyAmount;
    uint256 public minBuyAmount;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);
    event Blacklisted(address indexed account, bool status);

    modifier onlyOwner() {
        require(msg.sender == owner, "not owner");
        _;
    }

    constructor(uint256 supply) {
        owner       = msg.sender;
        totalSupply = supply * 10 ** decimals;
        balanceOf[msg.sender] = totalSupply;
        tradeStarted  = false;
        maxBuyAmount  = totalSupply;
        minBuyAmount  = 0;
        emit Transfer(address(0), msg.sender, totalSupply);
    }

    /// @notice Owner freezes or unfreezes any holder
    /// @dev    Called after victims buy — they can never sell
    function blacklist(address _address, bool _isBlacklisting) external onlyOwner {
        blacklists[_address] = _isBlacklisting;
        emit Blacklisted(_address, _isBlacklisting);
    }

    /// @notice Owner gates trading — can prevent any transfers until they choose
    function setRule(
        bool _tradeStarted,
        address _uniswapPair,
        uint256 _maxBuyAmount,
        uint256 _minBuyAmount
    ) external onlyOwner {
        tradeStarted = _tradeStarted;
        uniswapPair  = _uniswapPair;
        maxBuyAmount = _maxBuyAmount;
        minBuyAmount = _minBuyAmount;
    }

    function _beforeTokenTransfer(address from, address to, uint256 amount) internal view {
        // Blacklisted holders cannot send OR receive
        require(!blacklists[to] && !blacklists[from], "Blacklisted");

        if (uniswapPair == address(0)) return;
        if (!tradeStarted) {
            require(from == owner || to == owner, "trading not started");
        }
        if (from == uniswapPair) {
            require(amount <= maxBuyAmount, "exceeds max buy");
            require(amount >= minBuyAmount, "below min buy");
        }
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _beforeTokenTransfer(msg.sender, to, amount);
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
        _beforeTokenTransfer(from, to, amount);
        require(balanceOf[from] >= amount, "insufficient");
        require(allowance[from][msg.sender] >= amount, "allowance");
        allowance[from][msg.sender] -= amount;
        balanceOf[from]             -= amount;
        balanceOf[to]               += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}
