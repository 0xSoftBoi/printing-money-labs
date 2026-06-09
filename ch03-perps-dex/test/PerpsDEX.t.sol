// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/PerpsDEX.sol";

contract ExploitReproductionTest is Test {
    PerpsDEX dex;
    address  owner   = address(0xDEAD);
    address  alice   = address(0xA11CE);
    address  attacker = address(0xBAD);

    function setUp() public {
        vm.prank(owner);
        dex = new PerpsDEX{value: 10 ether}();
        vm.deal(alice,    5 ether);
        vm.deal(attacker, 5 ether);
    }

    /// Funding is settled but never deducted from positions
    function test_exploit_funding_never_collected() public {
        vm.prank(alice);
        dex.openPosition{value: 1 ether}(true, 10); // 10x long

        uint256 protocolBefore = dex.protocolCollateral();

        vm.warp(block.timestamp + 24 hours);
        dex.settleFunding();

        // Protocol collateral unchanged — funding was only an event, not a transfer
        assertEq(dex.protocolCollateral(), protocolBefore,
            "funding settled but protocol collateral unchanged — event only");
    }

    /// Bad debt: price crashes past liquidation, protocol absorbs loss
    function test_exploit_bad_debt_accumulation() public {
        vm.prank(alice);
        dex.openPosition{value: 1 ether}(true, 10); // 10x long, size = 10 ETH

        uint256 protocolBefore = dex.protocolCollateral();

        // Price crashes 20% — position is underwater
        vm.prank(owner);
        dex.setPrice(1600e18); // was 2000, now 1600 (-20%)

        // Liquidation only triggers when loss >= collateral (bad threshold)
        // At -20% on 10x leverage: loss = 10 ETH * 20% = 2 ETH > 1 ETH collateral
        dex.liquidate(0);

        // Protocol absorbed the bad debt silently
        assertLe(dex.protocolCollateral(), protocolBefore,
            "protocol absorbed bad debt from under-collateralised liquidation");
    }

    /// Winner gets paid even when protocol has insufficient collateral
    function test_exploit_insolvency_on_winner_payout() public {
        // Open large winning position
        vm.prank(attacker);
        dex.openPosition{value: 2 ether}(true, 5); // 5x long, size = 10 ETH

        // Price rises 50%
        vm.prank(owner);
        dex.setPrice(3000e18);

        // PnL = 10 ETH * 50% = 5 ETH. Protocol only has 10 ETH collateral.
        // After paying attacker: 2 ETH principal + 5 ETH gain = 7 ETH.
        // Protocol collateral drops to 5 ETH. If more winners exist, insolvency.
        vm.prank(attacker);
        dex.closePosition(0);
        assertEq(attacker.balance, 5 ether - 2 ether + 7 ether,
            "attacker received full payout including protocol gains");
    }
}

contract RegressionTest is Test {
    PerpsDEX dex;
    address owner = address(0xDEAD);
    address alice = address(0xA11CE);

    function setUp() public {
        vm.prank(owner);
        dex = new PerpsDEX{value: 100 ether}();
        vm.deal(alice, 10 ether);
    }

    /// Basic open/close roundtrip at same price returns collateral
    function test_regression_breakeven_returns_collateral() public {
        vm.prank(alice);
        dex.openPosition{value: 1 ether}(true, 2);
        uint256 before = alice.balance;
        vm.prank(alice);
        dex.closePosition(0);
        // At same price, pnl = 0, should get collateral back
        assertEq(alice.balance - before, 1 ether, "breakeven returns collateral");
    }
}
