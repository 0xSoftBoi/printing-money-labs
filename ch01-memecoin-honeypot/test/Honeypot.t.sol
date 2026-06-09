// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/DarkPepe.sol";
import "../src/SafeToken.sol";

// ─────────────────────────────────────────────────────────────────────────────
//  EXERCISE 2 — Exploit reproductions
// ─────────────────────────────────────────────────────────────────────────────

contract ExploitReproductionTest is Test {
    DarkPepe token;
    address  deployer = address(0xDEAD);
    address  alice    = address(0xA11CE);
    address  bob      = address(0xB0B);

    function setUp() public {
        vm.prank(deployer);
        token = new DarkPepe(1_000_000);

        // Deployer sends tokens to buyers to simulate post-launch distribution
        vm.startPrank(deployer);
        token.setRule(true, address(0), type(uint256).max, 0);
        token.transfer(alice, 10_000 * 1e18);
        token.transfer(bob,   10_000 * 1e18);
        vm.stopPrank();
    }

    /// Exercise 2a: deployer freezes alice after she buys
    /// Alice cannot transfer, sell, or move her tokens in any way
    function test_exploit_freeze_holder() public {
        // Alice tries to send tokens to bob — succeeds before blacklist
        vm.prank(alice);
        token.transfer(bob, 100 * 1e18);

        // Deployer blacklists alice after she has accumulated tokens
        vm.prank(deployer);
        token.blacklist(alice, true);

        // Alice can no longer transfer in any direction
        vm.prank(alice);
        vm.expectRevert("Blacklisted");
        token.transfer(bob, 100 * 1e18);

        // Alice cannot receive tokens either
        vm.prank(bob);
        vm.expectRevert("Blacklisted");
        token.transfer(alice, 100 * 1e18);
    }

    /// Exercise 2b: deployer gates all trading, then dumps on buyers
    function test_exploit_trading_gate() public {
        // Deployer stops all trading
        vm.prank(deployer);
        token.setRule(false, address(0xPAIR), type(uint256).max, 0);

        // Alice cannot sell
        vm.prank(alice);
        vm.expectRevert("trading not started");
        token.transfer(bob, 100 * 1e18);

        // But deployer can still move tokens freely
        vm.prank(deployer);
        token.transfer(address(0xBAG), 500_000 * 1e18); // deployer dumps

        // Victims are locked in while deployer exits
        assertGt(token.balanceOf(alice), 0, "alice holds tokens she cannot sell");
    }

    /// Exercise 2c: blacklisting both sender and receiver
    function test_exploit_blacklist_both_directions() public {
        vm.prank(deployer);
        token.blacklist(alice, true);

        // alice cannot send
        vm.prank(alice);
        vm.expectRevert("Blacklisted");
        token.transfer(bob, 1);

        // nobody can send to alice
        vm.prank(bob);
        vm.expectRevert("Blacklisted");
        token.transfer(alice, 1);

        // alice cannot use transferFrom
        vm.prank(alice);
        token.approve(bob, type(uint256).max);
        vm.prank(bob);
        vm.expectRevert("Blacklisted");
        token.transferFrom(alice, bob, 1);
    }
}

// ─────────────────────────────────────────────────────────────────────────────
//  INVARIANT TEST — Exercise 4
//  Invariant: if a holder has tokens, they can always transfer them.
//  Honeypot breaks this — deployer can freeze any holder at will.
// ─────────────────────────────────────────────────────────────────────────────

contract HoneypotHandler is Test {
    DarkPepe public token;
    address  deployer = address(0xDEAD);
    address  alice    = address(0xA11CE);

    constructor() {
        vm.prank(deployer);
        token = new DarkPepe(1_000_000);
        vm.prank(deployer);
        token.setRule(true, address(0), type(uint256).max, 0);
        vm.prank(deployer);
        token.transfer(alice, 100_000 * 1e18);
    }

    function deployerBlacklists(bool status) public {
        vm.prank(deployer);
        token.blacklist(alice, status);
    }

    function aliceTransfers(uint96 amount) public {
        amount = uint96(bound(amount, 1, token.balanceOf(alice)));
        vm.prank(alice);
        try token.transfer(deployer, amount) {} catch {}
    }
}

contract HoneypotInvariantTest is Test {
    HoneypotHandler handler;

    function setUp() public {
        handler = new HoneypotHandler();
        targetContract(address(handler));
    }

    /// A holder with a positive balance should always be able to transfer.
    /// Goes RED because deployerBlacklists() can freeze alice.
    function invariant_holder_can_always_transfer() public {
        DarkPepe token = handler.token();
        address alice  = address(0xA11CE);

        if (token.balanceOf(alice) == 0) return;
        if (token.blacklists(alice)) {
            // Invariant broken: alice has tokens but cannot transfer
            assertFalse(token.blacklists(alice),
                "BROKEN: holder has tokens but is blacklisted — honeypot");
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
//  REGRESSION TESTS — Exercise 4
// ─────────────────────────────────────────────────────────────────────────────

contract RegressionTest is Test {
    SafeToken token;
    address   deployer = address(0xDEAD);
    address   alice    = address(0xA11CE);
    address   bob      = address(0xB0B);

    function setUp() public {
        vm.prank(deployer);
        token = new SafeToken(1_000_000);
        vm.prank(deployer);
        token.transfer(alice, 10_000 * 1e18);
        vm.prank(deployer);
        token.transfer(bob,   10_000 * 1e18);
    }

    /// No blacklist function exists — deployer cannot freeze anyone
    function test_regression_no_blacklist_function() public {
        // SafeToken has no blacklist() — this verifies at the ABI level
        // that the function simply doesn't exist
        bytes4 blacklistSig = bytes4(keccak256("blacklist(address,bool)"));
        (bool success,) = address(token).call(
            abi.encodeWithSelector(blacklistSig, alice, true)
        );
        assertFalse(success, "blacklist function should not exist on SafeToken");
    }

    /// Alice can always transfer regardless of deployer's wishes
    function test_regression_holder_always_transferable() public {
        // Deployer has no way to freeze alice — she can always sell
        vm.prank(alice);
        bool ok = token.transfer(bob, 1_000 * 1e18);
        assertTrue(ok, "alice can always transfer");
    }

    /// No trading gate — transfers work from block 1
    function test_regression_no_trading_gate() public {
        vm.prank(alice);
        bool ok = token.transfer(bob, 100 * 1e18);
        assertTrue(ok, "trading works immediately, no gate");
    }
}
