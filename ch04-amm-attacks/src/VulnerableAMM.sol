// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  VulnerableAMM — constant-product with exploitable attack surface
/// @notice VULNERABLE VERSION — Chapter 4 lab exercise
/// @dev    Teaching specimen: the exploits are tests. Some attacks are
///         economic (not bugs), others are contract bugs. The lab teaches
///         you to tell them apart.
///
///         BUG 1: Flash loan price manipulation — no TWAP, spot price only.
///                An attacker can borrow X tokens, skew the pool, use the
///                inflated price in a downstream protocol, then repay.
///         BUG 2: Sandwich attack surface — no minimum output parameter.
///                Front-runner can move price before victim's swap,
///                back-run after to extract the difference.
///         BUG 3: Reentrancy in removeLiquidity — state updated after transfer.
contract VulnerableAMM {
    address public tokenA;
    address public tokenB;

    uint256 public reserveA;
    uint256 public reserveB;
    uint256 public totalShares;
    mapping(address => uint256) public shares;

    event Swap(address indexed user, address tokenIn, uint256 amountIn, uint256 amountOut);
    event LiquidityAdded(address indexed user, uint256 amountA, uint256 amountB, uint256 shares);
    event LiquidityRemoved(address indexed user, uint256 amountA, uint256 amountB);

    error InsufficientOutput();
    error InvalidToken();
    error InsufficientShares();

    constructor(address _tokenA, address _tokenB) {
        tokenA = _tokenA;
        tokenB = _tokenB;
    }

    /// @notice Spot price — manipulable in same transaction
    function getSpotPrice() external view returns (uint256 priceAinB) {
        require(reserveA > 0, "no liquidity");
        return (reserveB * 1e18) / reserveA;
    }

    /// @dev BUG 1: no slippage protection — amountOutMin hardcoded to 0
    ///      BUG 2: spot price, not TWAP — manipulable by flash loan
    function swap(address tokenIn, uint256 amountIn) external returns (uint256 amountOut) {
        bool aToB = tokenIn == tokenA;
        if (!aToB && tokenIn != tokenB) revert InvalidToken();

        IToken(tokenIn).transferFrom(msg.sender, address(this), amountIn);

        uint256 rIn  = aToB ? reserveA : reserveB;
        uint256 rOut = aToB ? reserveB : reserveA;

        // Constant product: k = rIn * rOut
        // amountOut = rOut - k/(rIn + amountIn), with 0.3% fee
        uint256 amountInWithFee = amountIn * 997;
        amountOut = (amountInWithFee * rOut) / (rIn * 1000 + amountInWithFee);

        // BUG: no minimum output check — sandwich attackers extract the difference
        // MISSING: require(amountOut >= amountOutMin, "slippage");

        address tokenOut = aToB ? tokenB : tokenA;
        IToken(tokenOut).transfer(msg.sender, amountOut);

        if (aToB) { reserveA += amountIn; reserveB -= amountOut; }
        else       { reserveB += amountIn; reserveA -= amountOut; }

        emit Swap(msg.sender, tokenIn, amountIn, amountOut);
    }

    function addLiquidity(uint256 amountA, uint256 amountB) external returns (uint256 minted) {
        IToken(tokenA).transferFrom(msg.sender, address(this), amountA);
        IToken(tokenB).transferFrom(msg.sender, address(this), amountB);

        if (totalShares == 0) {
            minted = sqrt(amountA * amountB);
        } else {
            minted = min(
                (amountA * totalShares) / reserveA,
                (amountB * totalShares) / reserveB
            );
        }

        reserveA    += amountA;
        reserveB    += amountB;
        totalShares += minted;
        shares[msg.sender] += minted;
        emit LiquidityAdded(msg.sender, amountA, amountB, minted);
    }

    /// BUG 3: reentrancy — state updated after external call
    function removeLiquidity(uint256 shareAmount) external {
        require(shares[msg.sender] >= shareAmount, "insufficient shares");
        uint256 amountA = (shareAmount * reserveA) / totalShares;
        uint256 amountB = (shareAmount * reserveB) / totalShares;

        // BUG: transfer before state update — reentrant call can withdraw twice
        IToken(tokenA).transfer(msg.sender, amountA); // external call first
        IToken(tokenB).transfer(msg.sender, amountB); // external call first

        // State updated AFTER transfers — reentrancy window
        shares[msg.sender] -= shareAmount;
        totalShares        -= shareAmount;
        reserveA           -= amountA;
        reserveB           -= amountB;

        emit LiquidityRemoved(msg.sender, amountA, amountB);
    }

    function sqrt(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        while (z < y) { y = z; z = (x / z + z) / 2; }
        return y;
    }
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}

/// @title  SimpleERC20 — minimal token for lab
contract SimpleERC20 {
    string  public name;
    string  public symbol;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);

    constructor(string memory _name, string memory _sym, uint256 supply) {
        name = _name; symbol = _sym;
        totalSupply = supply;
        balanceOf[msg.sender] = supply;
        emit Transfer(address(0), msg.sender, supply);
    }
    function transfer(address to, uint256 amt) external returns (bool) {
        balanceOf[msg.sender] -= amt; balanceOf[to] += amt;
        emit Transfer(msg.sender, to, amt); return true;
    }
    function approve(address sp, uint256 amt) external returns (bool) {
        allowance[msg.sender][sp] = amt;
        emit Approval(msg.sender, sp, amt); return true;
    }
    function transferFrom(address from, address to, uint256 amt) external returns (bool) {
        allowance[from][msg.sender] -= amt;
        balanceOf[from] -= amt; balanceOf[to] += amt;
        emit Transfer(from, to, amt); return true;
    }
    function mint(address to, uint256 amt) external {
        totalSupply += amt; balanceOf[to] += amt;
        emit Transfer(address(0), to, amt);
    }
}

interface IToken {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
}
