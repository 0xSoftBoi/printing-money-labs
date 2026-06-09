// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/SourceVault.sol";
import "../src/DestinationMint.sol";
import "../src/SourceVaultFixed.sol";
import "../src/DestinationMintFixed.sol";

// ─────────────────────────────────────────────────────────────────────────────
//  VULNERABLE BRIDGE — invariant tests (these go RED)
// ─────────────────────────────────────────────────────────────────────────────

contract VulnerableRelayer {
    SourceVault     public vault;
    DestinationMint public mint;

    constructor(address _vault, address _mint) {
        vault = SourceVault(payable(_vault));
        mint  = DestinationMint(_mint);
    }

    // Legitimate relay: forward a real deposit to the destination
    function relay(bytes32 commitId, address user, uint256 amount) external {
        mint.mint(commitId, user, amount);
    }

    // EXPLOIT PATH 1 — arbitrary mint with a fabricated commitId
    function exploitFabricatedMint(address victim, uint256 amount) external {
        bytes32 fakeId = keccak256("fake");
        mint.mint(fakeId, victim, amount);
        // No collateral was ever locked — supply just grew from nothing
    }

    // EXPLOIT PATH 2 — double-spend: mint AND refund the same deposit
    function exploitDoubleSpend(
        bytes32 commitId,
        address user,
        uint256 amount
    ) external {
        mint.mint(commitId, user, amount);   // destination gets wrapped tokens
        vault.refund(commitId, user, amount); // source returns the ETH too
        // User has both the wrapped tokens AND their ETH back
    }

    // EXPLOIT PATH 3 — replay: mint the same commitId twice
    function exploitReplay(
        bytes32 commitId,
        address user,
        uint256 amount
    ) external {
        mint.mint(commitId, user, amount);
        mint.mint(commitId, user, amount); // second call succeeds
    }
}

contract VulnerableBridgeHandler is Test {
    SourceVault        vault;
    DestinationMint    dest;
    VulnerableRelayer  relayer;

    address alice = address(0xA11CE);
    address bob   = address(0xB0B);

    constructor() {
        relayer = new VulnerableRelayer(address(0), address(0)); // placeholder
        vault   = new SourceVault(address(relayer));
        dest    = new DestinationMint(address(relayer));

        // wire relayer to real contracts
        relayer = new VulnerableRelayer(address(vault), address(dest));
        vault   = new SourceVault(address(relayer));
        dest    = new DestinationMint(address(relayer));

        // re-wire (cleaner):
        relayer = new VulnerableRelayer(address(vault), address(dest));

        vm.deal(alice, 100 ether);
        vm.deal(bob,   100 ether);
    }

    function deposit(uint96 amount) public {
        amount = uint96(bound(amount, 0.001 ether, 10 ether));
        vm.prank(alice);
        vault.deposit{value: amount}();
    }

    function relayLegit(bytes32 commitId, uint96 amount) public {
        amount = uint96(bound(amount, 0.001 ether, 10 ether));
        relayer.relay(commitId, alice, amount);
    }

    function triggerExploit1(uint96 amount) public {
        amount = uint96(bound(amount, 0.001 ether, 10 ether));
        relayer.exploitFabricatedMint(bob, amount);
    }
}

contract VulnerableBridgeInvariantTest is Test {
    SourceVault       vault;
    DestinationMint   dest;
    VulnerableBridgeHandler handler;

    function setUp() public {
        vault   = new SourceVault(address(this));
        dest    = new DestinationMint(address(this));
        handler = new VulnerableBridgeHandler();

        targetContract(address(handler));
    }

    /// @notice THE CORE INVARIANT: wrapped supply must never exceed locked collateral
    /// This will go RED — the fuzzer finds a counterexample immediately
    function invariant_supply_le_collateral() public view {
        assertLe(
            dest.totalSupply(),
            vault.totalLocked(),
            "BROKEN: wrapped supply exceeds locked collateral — bridge prints money"
        );
    }
}


// ─────────────────────────────────────────────────────────────────────────────
//  FIXED BRIDGE — invariant tests (these stay GREEN)
// ─────────────────────────────────────────────────────────────────────────────

contract FixedRelayer {
    SourceVaultFixed     public vault;
    DestinationMintFixed public mint;

    constructor(address _vault, address _mint) {
        vault = SourceVaultFixed(payable(_vault));
        mint  = DestinationMintFixed(_mint);
    }

    function relay(bytes32 commitId, address user, uint256 amount) external {
        mint.mint(commitId, user, amount);
        vault.finalize(commitId);
    }
}

contract FixedBridgeHandler is Test {
    SourceVaultFixed     vault;
    DestinationMintFixed dest;
    FixedRelayer         relayer;

    address alice = address(0xA11CE);

    bytes32[] pendingCommits;

    constructor() {
        vault   = new SourceVaultFixed(address(this));
        dest    = new DestinationMintFixed(address(this));
        relayer = new FixedRelayer(address(vault), address(dest));

        vault   = new SourceVaultFixed(address(relayer));
        dest    = new DestinationMintFixed(address(relayer));
        relayer = new FixedRelayer(address(vault), address(dest));

        vm.deal(alice, 100 ether);
    }

    function deposit(uint96 amount) public {
        amount = uint96(bound(amount, 0.001 ether, 10 ether));
        vm.prank(alice);
        bytes32 cid = vault.deposit{value: amount}();
        pendingCommits.push(cid);
    }

    function relayPending(uint8 idx) public {
        if (pendingCommits.length == 0) return;
        idx = uint8(idx % pendingCommits.length);
        bytes32 cid = pendingCommits[idx];
        uint256 amount = vault.locked(alice);
        if (amount == 0) return;
        try relayer.relay(cid, alice, amount) {} catch {}
    }
}

contract FixedBridgeInvariantTest is Test {
    SourceVaultFixed     vault;
    DestinationMintFixed dest;
    FixedBridgeHandler   handler;

    function setUp() public {
        vault   = new SourceVaultFixed(address(this));
        dest    = new DestinationMintFixed(address(this));
        handler = new FixedBridgeHandler();
        targetContract(address(handler));
    }

    /// @notice Same invariant — now holds after the fix
    function invariant_supply_le_collateral() public view {
        assertLe(
            dest.totalSupply(),
            vault.totalLocked(),
            "supply invariant broken"
        );
    }
}


// ─────────────────────────────────────────────────────────────────────────────
//  UNIT TESTS — concrete exploit reproductions (Exercise 2 reading material)
// ─────────────────────────────────────────────────────────────────────────────

contract ExploitReproductionTest is Test {
    SourceVault     vault;
    DestinationMint dest;
    address         relayer = address(0xDEAD);
    address         attacker = address(0xBAD);

    function setUp() public {
        vault = new SourceVault(relayer);
        dest  = new DestinationMint(relayer);
        vm.deal(address(vault), 100 ether);
        vm.deal(attacker, 1 ether);
    }

    /// Exercise 2a: Fabricated commitId mints unbacked supply
    function test_exploit_fabricated_mint() public {
        uint256 supplyBefore = dest.totalSupply();
        uint256 vaultBefore  = vault.totalLocked();

        bytes32 fakeId = keccak256("i made this up");
        vm.prank(relayer);
        dest.mint(fakeId, attacker, 1000 ether);

        assertGt(dest.totalSupply(), vaultBefore,
            "supply grew without any collateral locked");
        assertEq(vault.totalLocked(), vaultBefore,
            "vault unchanged — money printed from nothing");
    }

    /// Exercise 2b: Double-spend — same deposit yields tokens AND refund
    function test_exploit_double_spend() public {
        vm.prank(attacker);
        bytes32 cid = vault.deposit{value: 1 ether}();

        uint256 attackerBefore = attacker.balance;

        // Relayer mints on destination
        vm.startPrank(relayer);
        dest.mint(cid, attacker, 1 ether);
        // Relayer also refunds on source — contract allows it
        vault.refund(cid, attacker, 1 ether);
        vm.stopPrank();

        // Attacker has wrapped tokens AND got their ETH back
        assertEq(dest.minted(attacker), 1 ether, "has wrapped tokens");
        assertGt(attacker.balance, attackerBefore, "also got ETH refund");
    }

    /// Exercise 2c: Replay — same commitId minted twice
    function test_exploit_replay_mint() public {
        vm.prank(attacker);
        bytes32 cid = vault.deposit{value: 1 ether}();

        vm.startPrank(relayer);
        dest.mint(cid, attacker, 1 ether);
        dest.mint(cid, attacker, 1 ether); // second call succeeds
        vm.stopPrank();

        assertEq(dest.minted(attacker), 2 ether, "minted twice from one deposit");
        assertEq(vault.totalLocked(), 1 ether,   "only 1 ETH locked");
    }
}


// ─────────────────────────────────────────────────────────────────────────────
//  REVERT-FAILS REGRESSIONS — Exercise 4
//  Delete the fix and these go red. Keep the fix and they stay green.
// ─────────────────────────────────────────────────────────────────────────────

contract RegressionTest is Test {
    SourceVaultFixed     vault;
    DestinationMintFixed dest;
    address relayer  = address(0xDEAD);
    address attacker = address(0xBAD);

    function setUp() public {
        vault = new SourceVaultFixed(relayer);
        dest  = new DestinationMintFixed(relayer);
        vm.deal(address(vault), 100 ether);
        vm.deal(attacker, 1 ether);
    }

    function test_regression_fabricated_commitId_reverts() public {
        bytes32 fakeId = keccak256("fake");
        vm.prank(relayer);
        vm.expectRevert(); // CommitIdMismatch
        vault.finalize(fakeId);
    }

    function test_regression_replay_mint_reverts() public {
        vm.prank(attacker);
        vault.deposit{value: 1 ether}();
        bytes32 cid = keccak256(abi.encodePacked(attacker, uint256(1 ether), block.timestamp, uint256(0)));

        vm.startPrank(relayer);
        dest.mint(cid, attacker, 1 ether);
        vm.expectRevert(); // AlreadyMinted
        dest.mint(cid, attacker, 1 ether);
        vm.stopPrank();
    }

    function test_regression_double_spend_reverts() public {
        vm.prank(attacker);
        bytes32 cid = vault.deposit{value: 1 ether}();

        vm.startPrank(relayer);
        dest.mint(cid, attacker, 1 ether);
        vault.finalize(cid); // marks finalized on source
        vm.expectRevert(); // AlreadyFinalized
        vault.refund(cid, attacker, 1 ether);
        vm.stopPrank();
    }
}
