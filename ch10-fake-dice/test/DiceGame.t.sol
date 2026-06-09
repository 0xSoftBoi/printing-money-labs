// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/DiceGame.sol";
import "../src/DiceGameFixed.sol";

// ─────────────────────────────────────────────────────────────────────────────
//  EXERCISE 2 — Exploit reproductions
// ─────────────────────────────────────────────────────────────────────────────

contract ExploitReproductionTest is Test {
    DiceGame game;
    address  player  = address(0xA11CE);
    address  attacker = address(0xBAD);

    function setUp() public {
        game = new DiceGame{value: 10 ether}();
        vm.deal(player,   5 ether);
        vm.deal(attacker, 5 ether);
    }

    /// Exercise 2a: blockhash(block.number) is always zero
    /// The "random" seed is predictable — prove it by computing
    /// the result off-chain before the transaction lands.
    function test_exploit_blockhash_always_zero() public {
        // blockhash(block.number) == bytes32(0) in the EVM
        // We can compute the exact result before calling roll()
        bytes32 seed = blockhash(block.number); // == 0
        assertEq(seed, bytes32(0), "blockhash of current block is zero");

        uint256 totalBetsBefore = game.totalBets();
        uint8 predictedResult = uint8(
            uint256(keccak256(abi.encodePacked(seed, attacker, totalBetsBefore))) % 6
        ) + 1;

        // Attacker knows the result before rolling — can always "guess" correctly
        vm.prank(attacker);
        game.roll{value: 1 ether}(predictedResult);

        // But wait — even a correct guess only returns 0.5 ether (Bug 2)
        // The attacker loses money even when they "win"
        assertLt(attacker.balance, 5 ether, "attacker still lost money despite correct guess");
    }

    /// Exercise 2b: every bet loses exactly half — always
    /// Guess correctly, guess wrong — makes no difference
    function test_exploit_always_loses_half() public {
        uint256 balanceBefore = player.balance;

        // Try every possible guess — all lose exactly 50%
        for (uint8 guess = 1; guess <= 6; guess++) {
            uint256 before = player.balance;
            vm.prank(player);
            game.roll{value: 1 ether}(guess);
            uint256 returned = player.balance - (before - 1 ether);
            assertEq(returned, 0.5 ether,
                "every guess returns exactly 0.5 ether regardless of result");
        }

        // After 6 bets of 1 ETH: player paid 6 ETH, received 3 ETH
        assertEq(player.balance, balanceBefore - 3 ether,
            "house extracted exactly 50% of every bet");
    }

    /// Exercise 2c: house drains players mechanically — no skill, no luck
    function test_exploit_house_always_profits() public {
        uint256 houseBefore = address(game).balance;
        uint256 bets = 10;

        for (uint256 i = 0; i < bets; i++) {
            vm.prank(player);
            game.roll{value: 0.1 ether}(3); // guess doesn't matter
        }

        uint256 houseAfter = address(game).balance;
        assertGt(houseAfter, houseBefore,
            "house always profits regardless of player guesses");

        // House extracted exactly 50% of all bets
        assertEq(houseAfter - houseBefore, bets * 0.05 ether,
            "house takes exactly 5% of each 0.1 ETH bet (50%)");
    }
}

// ─────────────────────────────────────────────────────────────────────────────
//  INVARIANT TEST — Exercise 4
//  Invariant: if a player wins (guess == result), they should receive 2x.
//  On the vulnerable contract this never happens — they always receive 0.5x.
// ─────────────────────────────────────────────────────────────────────────────

contract DiceGameHandler is Test {
    DiceGame public game;
    address  public player = address(0xA11CE);

    uint256 public totalBetAmount;
    uint256 public totalReturned;
    uint256 public correctGuesses;

    constructor() {
        game = new DiceGame{value: 100 ether}();
        vm.deal(player, 100 ether);
    }

    function placeBet(uint96 amount, uint8 guess) public {
        amount = uint96(bound(amount, 0.01 ether, 1 ether));
        guess  = uint8(bound(guess, 1, 6));

        uint256 before = player.balance;
        vm.prank(player);
        game.roll{value: amount}(guess);
        uint256 returned = player.balance - (before - amount);

        totalBetAmount += amount;
        totalReturned  += returned;

        // Compute what the result "should" have been
        bytes32 seed = blockhash(block.number);
        uint8 result = uint8(uint256(keccak256(
            abi.encodePacked(seed, player, game.totalBets() - 1)
        )) % 6) + 1;
        if (guess == result) correctGuesses++;
    }
}

contract DiceGameInvariantTest is Test {
    DiceGameHandler handler;

    function setUp() public {
        handler = new DiceGameHandler();
        targetContract(address(handler));
    }

    /// A correct guess should return 2x. On the vulnerable contract
    /// it returns 0.5x — the invariant fails on any correct guess.
    function invariant_correct_guess_returns_double() public view {
        if (handler.correctGuesses() == 0) return;
        // If any correct guesses occurred, total returned should reflect 2x payouts.
        // Vulnerable contract always returns 0.5x so this breaks immediately.
        uint256 minExpected = handler.correctGuesses() * 0.01 ether * 2;
        assertGe(handler.totalReturned(), minExpected,
            "BROKEN: correct guesses did not receive 2x payout");
    }
}

// ─────────────────────────────────────────────────────────────────────────────
//  REGRESSION TESTS — Exercise 4
// ─────────────────────────────────────────────────────────────────────────────

contract RegressionTest is Test {
    DiceGameFixed game;
    address player   = address(0xA11CE);
    address attacker = address(0xBAD);

    function setUp() public {
        game = new DiceGameFixed{value: 100 ether}();
        vm.deal(player,   10 ether);
        vm.deal(attacker, 10 ether);
    }

    /// FIX 1: blockhash uses previous block — not zero
    function test_regression_blockhash_not_zero() public {
        // Roll forward one block so block.number - 1 has a hash
        vm.roll(block.number + 1);
        bytes32 seed = blockhash(block.number - 1);
        assertTrue(seed != bytes32(0), "blockhash(block.number-1) is not zero");
    }

    /// FIX 2: winning pays 2x not 0.5x
    /// We force a known result by controlling the block seed
    function test_regression_win_pays_double() public {
        vm.roll(100);
        // Compute what result will be for player with nonce=1
        bytes32 seed = blockhash(99);
        uint8 result = uint8(uint256(keccak256(
            abi.encodePacked(seed, player, uint256(0), uint256(1))
        )) % 6) + 1;

        uint256 before = player.balance;
        vm.prank(player);
        game.roll{value: 1 ether}(result);

        uint256 received = player.balance - (before - 1 ether);
        assertEq(received, 2 ether, "correct guess returns exactly 2x");
    }

    /// A loss pays 0 (house keeps the bet)
    function test_regression_loss_pays_zero() public {
        vm.roll(100);
        bytes32 seed = blockhash(99);
        uint8 result = uint8(uint256(keccak256(
            abi.encodePacked(seed, player, uint256(0), uint256(1))
        )) % 6) + 1;
        uint8 wrongGuess = result == 6 ? 1 : result + 1;

        uint256 before = player.balance;
        vm.prank(player);
        game.roll{value: 1 ether}(wrongGuess);

        assertEq(player.balance, before - 1 ether, "loss pays nothing back");
    }

    /// Invalid guesses (0 or 7+) revert
    function test_regression_invalid_guess_reverts() public {
        vm.startPrank(player);
        vm.expectRevert(DiceGameFixed.InvalidGuess.selector);
        game.roll{value: 1 ether}(0);
        vm.expectRevert(DiceGameFixed.InvalidGuess.selector);
        game.roll{value: 1 ether}(7);
        vm.stopPrank();
    }
}
