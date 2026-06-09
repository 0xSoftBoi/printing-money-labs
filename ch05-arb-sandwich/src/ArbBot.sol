// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  ArbBot — flash-loan arbitrage with no slippage protection
/// @notice VULNERABLE VERSION — Chapter 5 lab exercise
/// @dev    BUG: the bot executes the trade without a minimum output check.
///         Any MEV searcher can sandwich it: front-run to move the price,
///         let the bot execute at worse rate, back-run to capture the spread.
///         The bot "gets the hard security right" (Aave callback auth)
///         but leaves the economic door open.
contract ArbBot {
    address public owner;
    address public aavePool;

    error Unauthorized();
    error ProfitTooLow();
    error CallbackNotFromPool();

    struct ArbParams {
        address tokenBorrow;
        uint256 amount;
        address dexA;
        address dexB;
        address tokenOut;
        uint256 minProfit;  // BUG: declared but never enforced in execution
    }

    event ArbExecuted(uint256 profit, address token);
    event FlashLoanReceived(address token, uint256 amount);

    constructor(address _aavePool) {
        owner    = msg.sender;
        aavePool = _aavePool;
    }

    /// @notice Initiate flash loan arb
    function executeArb(ArbParams calldata params) external {
        if (msg.sender != owner) revert Unauthorized();

        bytes memory data = abi.encode(params);
        IAavePool(aavePool).flashLoanSimple(
            address(this),
            params.tokenBorrow,
            params.amount,
            data,
            0
        );
    }

    /// @notice Aave V3 flash loan callback
    /// @dev    Gets the auth check RIGHT — only Aave pool can call this.
    ///         Gets the slippage check WRONG — minProfit never enforced.
    function executeOperation(
        address asset,
        uint256 amount,
        uint256 premium,
        address initiator,
        bytes calldata params
    ) external returns (bool) {
        // CORRECT: verify callback is from Aave pool
        if (msg.sender != aavePool)      revert CallbackNotFromPool();
        if (initiator != address(this))  revert Unauthorized();

        emit FlashLoanReceived(asset, amount);

        ArbParams memory p = abi.decode(params, (ArbParams));

        // Execute leg A: sell borrowed token on dexA
        uint256 received = _swap(p.dexA, asset, p.tokenOut, amount);

        // Execute leg B: sell tokenOut back to asset on dexB
        uint256 returned = _swap(p.dexB, p.tokenOut, asset, received);

        // BUG: minProfit is NEVER checked — a sandwiched arb proceeds
        // even if it's unprofitable or extracts nothing
        // MISSING: if (returned < amount + premium + p.minProfit) revert ProfitTooLow();

        uint256 repayAmount = amount + premium;
        IToken(asset).approve(aavePool, repayAmount);

        if (returned > repayAmount) {
            uint256 profit = returned - repayAmount;
            emit ArbExecuted(profit, asset);
        }

        return true;
    }

    function _swap(address dex, address tokenIn, address tokenOut, uint256 amountIn)
        internal returns (uint256)
    {
        IToken(tokenIn).approve(dex, amountIn);
        return IDex(dex).swap(tokenIn, tokenOut, amountIn, 0); // 0 = no min output
    }

    function withdraw(address token) external {
        if (msg.sender != owner) revert Unauthorized();
        uint256 bal = IToken(token).balanceOf(address(this));
        IToken(token).transfer(owner, bal);
    }
}

/// @title  ArbBotFixed — with enforced minimum profit
contract ArbBotFixed {
    address public owner;
    address public aavePool;

    error Unauthorized();
    error ProfitTooLow();
    error CallbackNotFromPool();

    struct ArbParams {
        address tokenBorrow;
        uint256 amount;
        address dexA;
        address dexB;
        address tokenOut;
        uint256 minProfit;
    }

    event ArbExecuted(uint256 profit, address token);

    constructor(address _aavePool) {
        owner = msg.sender; aavePool = _aavePool;
    }

    function executeArb(ArbParams calldata params) external {
        if (msg.sender != owner) revert Unauthorized();
        IAavePool(aavePool).flashLoanSimple(
            address(this), params.tokenBorrow, params.amount,
            abi.encode(params), 0
        );
    }

    function executeOperation(
        address asset, uint256 amount, uint256 premium,
        address initiator, bytes calldata params
    ) external returns (bool) {
        if (msg.sender != aavePool)     revert CallbackNotFromPool();
        if (initiator != address(this)) revert Unauthorized();

        ArbParams memory p = abi.decode(params, (ArbParams));
        uint256 received = _swap(p.dexA, asset, p.tokenOut, amount);
        uint256 returned = _swap(p.dexB, p.tokenOut, asset, received);

        // FIX: enforce minimum profit — revert if sandwiched into a loss
        uint256 repayAmount = amount + premium;
        if (returned < repayAmount + p.minProfit) revert ProfitTooLow();

        IToken(asset).approve(aavePool, repayAmount);
        emit ArbExecuted(returned - repayAmount, asset);
        return true;
    }

    function _swap(address dex, address tokenIn, address tokenOut, uint256 amountIn)
        internal returns (uint256)
    {
        IToken(tokenIn).approve(dex, amountIn);
        return IDex(dex).swap(tokenIn, tokenOut, amountIn, 0);
    }

    function withdraw(address token) external {
        if (msg.sender != owner) revert Unauthorized();
        IToken(token).transfer(owner, IToken(token).balanceOf(address(this)));
    }
}

interface IToken {
    function transfer(address, uint256) external returns (bool);
    function transferFrom(address, address, uint256) external returns (bool);
    function approve(address, uint256) external returns (bool);
    function balanceOf(address) external view returns (uint256);
}

interface IDex {
    function swap(address tokenIn, address tokenOut, uint256 amountIn, uint256 minOut)
        external returns (uint256);
}

interface IAavePool {
    function flashLoanSimple(
        address receiver, address asset, uint256 amount,
        bytes calldata params, uint16 referral
    ) external;
}
