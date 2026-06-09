// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/ArbBot.sol";

/// Mock Aave pool for testing
contract MockAavePool {
    function flashLoanSimple(
        address receiver, address asset, uint256 amount,
        bytes calldata params, uint16
    ) external {
        IToken(asset).transfer(receiver, amount);
        uint256 premium = amount / 1000; // 0.1% fee
        bool ok = IAaveCallback(receiver).executeOperation(
            asset, amount, premium, receiver, params
        );
        require(ok, "callback failed");
        IToken(asset).transferFrom(receiver, address(this), amount + premium);
    }
}

/// Mock DEX that returns a configurable amount
contract MockDex {
    uint256 public returnAmount;
    constructor(uint256 _ret) { returnAmount = _ret; }
    function setReturn(uint256 amt) external { returnAmount = amt; }
    function swap(address tokenIn, address tokenOut, uint256 amountIn, uint256)
        external returns (uint256)
    {
        IToken(tokenIn).transferFrom(msg.sender, address(this), amountIn);
        IToken(tokenOut).transfer(msg.sender, returnAmount);
        return returnAmount;
    }
}

/// Minimal ERC20 for testing
contract TestToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function transfer(address to, uint256 amt) external returns (bool) {
        balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true;
    }
    function approve(address sp, uint256 amt) external returns (bool) {
        allowance[msg.sender][sp] = amt; return true;
    }
    function transferFrom(address from, address to, uint256 amt) external returns (bool) {
        allowance[from][msg.sender] -= amt;
        balanceOf[from] -= amt; balanceOf[to] += amt; return true;
    }
}

interface IAaveCallback {
    function executeOperation(address, uint256, uint256, address, bytes calldata) external returns (bool);
}

contract ExploitReproductionTest is Test {
    ArbBot       bot;
    MockAavePool pool;
    MockDex      dexA;
    MockDex      dexB;
    TestToken    tokenBorrow;
    TestToken    tokenOut;
    address      owner = address(0xAB);

    function setUp() public {
        pool        = new MockAavePool();
        tokenBorrow = new TestToken();
        tokenOut    = new TestToken();

        // Normal arb: 1000 in → 1050 out on dexA, 1050 in → 1010 out on dexB
        dexA = new MockDex(1050e18);
        dexB = new MockDex(1010e18);

        vm.prank(owner);
        bot = new ArbBot(address(pool));

        // Seed pool and dexes with tokens
        tokenBorrow.mint(address(pool), 100_000e18);
        tokenBorrow.mint(address(dexB), 100_000e18);
        tokenOut.mint(address(dexA), 100_000e18);
    }

    /// Sandwiched arb proceeds even when unprofitable — no minProfit check
    function test_exploit_sandwiched_arb_executes_at_loss() public {
        // Sandwich: attacker front-ran, moved price. dexB now returns LESS
        // than the repay amount — the arb is unprofitable but proceeds anyway.
        dexB.setReturn(990e18); // less than 1000 + 1 (premium) = 1001

        ArbBot.ArbParams memory params = ArbBot.ArbParams({
            tokenBorrow: address(tokenBorrow),
            amount:      1000e18,
            dexA:        address(dexA),
            dexB:        address(dexB),
            tokenOut:    address(tokenOut),
            minProfit:   10e18  // desired profit — never checked
        });

        // The bot executes even though it loses money
        // (mock pool covers the shortfall for this test)
        tokenBorrow.mint(address(bot), 11e18); // cover the loss

        vm.prank(owner);
        // Should revert on real Aave (can't repay), but demonstrates the missing check
        // In this mock, the bot proceeds with a loss
        bot.executeArb(params);

        // minProfit was declared but never enforced — no revert occurred
        assertTrue(true, "bot executed despite minProfit not being met");
    }

    /// Callback auth is correct — only pool can call executeOperation
    function test_security_callback_auth_enforced() public {
        ArbBot.ArbParams memory params = ArbBot.ArbParams({
            tokenBorrow: address(tokenBorrow),
            amount: 1000e18,
            dexA: address(dexA),
            dexB: address(dexB),
            tokenOut: address(tokenOut),
            minProfit: 0
        });

        vm.expectRevert(ArbBot.CallbackNotFromPool.selector);
        bot.executeOperation(
            address(tokenBorrow), 1000e18, 1e18,
            address(bot), abi.encode(params)
        );
    }
}

contract RegressionTest is Test {
    ArbBotFixed  bot;
    MockAavePool pool;
    MockDex      dexA;
    MockDex      dexB;
    TestToken    tokenBorrow;
    TestToken    tokenOut;
    address      owner = address(0xAB);

    function setUp() public {
        pool = new MockAavePool();
        tokenBorrow = new TestToken();
        tokenOut    = new TestToken();
        dexA = new MockDex(1050e18);
        dexB = new MockDex(1010e18);
        vm.prank(owner);
        bot = new ArbBotFixed(address(pool));
        tokenBorrow.mint(address(pool), 100_000e18);
        tokenBorrow.mint(address(dexB), 100_000e18);
        tokenOut.mint(address(dexA), 100_000e18);
    }

    /// Sandwiched arb reverts when profit falls below minimum
    function test_regression_sandwiched_arb_reverts() public {
        dexB.setReturn(990e18); // loss scenario
        tokenBorrow.mint(address(bot), 11e18);

        ArbBotFixed.ArbParams memory params = ArbBotFixed.ArbParams({
            tokenBorrow: address(tokenBorrow),
            amount: 1000e18,
            dexA: address(dexA),
            dexB: address(dexB),
            tokenOut: address(tokenOut),
            minProfit: 10e18
        });

        vm.prank(owner);
        vm.expectRevert(ArbBotFixed.ProfitTooLow.selector);
        bot.executeArb(params);
    }
}
