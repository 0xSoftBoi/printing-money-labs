// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  CryptoIndexFund — VULNERABLE
/// @notice Claims to give BTC/ETH/XRP/ADA/MATIC exposure.
///         Actually holds SUI and pays basket gains it doesn't have.
///         Insolvent by construction — no exploit needed.
contract CryptoIndexFund {
    address public owner;

    // The basket the fund claims to track
    string[5] public basketAssets = ["BTC","ETH","XRP","ADA","MATIC"];
    uint256[5] public basketWeights = [30,25,20,15,10]; // %

    // BUG: the fund holds only SUI, never buys the basket assets
    // All deposits sit in this contract as "SUI" (just ETH in the lab)
    mapping(address => uint256) public deposits;
    uint256 public totalDeposits;

    // Fake price oracle — returns hardcoded "gains"
    // BUG: no real oracle, no real basket, gains are fictional
    mapping(string => uint256) internal _fakePrice;

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount, uint256 gain);

    constructor() {
        owner = msg.sender;
        // Seed fake prices — owner can manipulate these
        _fakePrice["BTC"]   = 60_000e18;
        _fakePrice["ETH"]   =  3_000e18;
        _fakePrice["XRP"]   =      1e18;
        _fakePrice["ADA"]   =    0.5e18;
        _fakePrice["MATIC"] =      1e18;
    }

    /// @notice Deposit SUI for "basket exposure"
    function deposit() external payable {
        require(msg.value > 0, "zero deposit");
        deposits[msg.sender] += msg.value;
        totalDeposits        += msg.value;
        // BUG: no basket assets are purchased — ETH just sits here
        emit Deposited(msg.sender, msg.value);
    }

    /// @notice Withdraw deposit + "basket gains"
    /// @dev    BUG: gains are computed from fake prices the owner controls.
    ///         The contract pays them from ETH it doesn't have if basket
    ///         gains exceed total deposits. It prints money.
    function withdraw() external {
        uint256 principal = deposits[msg.sender];
        require(principal > 0, "nothing to withdraw");

        // Compute fictional basket gain
        uint256 gain = _computeGain(principal);

        deposits[msg.sender] = 0;
        totalDeposits        -= principal;

        uint256 payout = principal + gain;
        // BUG: payout can exceed contract balance — insolvency
        require(address(this).balance >= payout, "insolvent");
        payable(msg.sender).transfer(payout);
        emit Withdrawn(msg.sender, principal, gain);
    }

    /// @dev Owner sets fake prices — can manufacture any gain
    function setPrice(string calldata asset, uint256 price) external {
        require(msg.sender == owner, "not owner");
        _fakePrice[asset] = price;
    }

    function _computeGain(uint256 principal) internal view returns (uint256) {
        // Fictional 10% annual gain distributed across basket weights
        // This number is made up — no real assets back it
        return principal / 10;
    }

    receive() external payable {}
}

/// @title  RealIndexFund — Fixed version
/// @notice Transparent: holds only ETH, pays only ETH returns.
///         No fake oracle, no fictional basket.
contract RealIndexFund {
    address public owner;
    mapping(address => uint256) public deposits;
    uint256 public totalDeposits;

    // FIX: no fake basket, no fictional prices
    // The fund is transparent about what it holds and what it pays

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);

    constructor() { owner = msg.sender; }

    function deposit() external payable {
        require(msg.value > 0, "zero deposit");
        deposits[msg.sender] += msg.value;
        totalDeposits        += msg.value;
        emit Deposited(msg.sender, msg.value);
    }

    /// FIX: only pays back what was deposited — no fictional gains
    function withdraw() external {
        uint256 amount = deposits[msg.sender];
        require(amount > 0, "nothing to withdraw");
        deposits[msg.sender] = 0;
        totalDeposits        -= amount;
        payable(msg.sender).transfer(amount);
        emit Withdrawn(msg.sender, amount);
    }

    /// FIX: invariant is checkable and always holds
    function solvencyCheck() external view returns (bool) {
        return address(this).balance >= totalDeposits;
    }

    receive() external payable {}
}
