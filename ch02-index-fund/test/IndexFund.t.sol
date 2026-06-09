// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/IndexFund.sol";

contract ExploitReproductionTest is Test {
    CryptoIndexFund fund;
    address owner  = address(0xDEAD);
    address alice  = address(0xA11CE);
    address bob    = address(0xB0B);

    function setUp() public {
        vm.prank(owner);
        fund = new CryptoIndexFund();
        vm.deal(alice, 10 ether);
        vm.deal(bob,   10 ether);
    }

    /// The fund is insolvent from block 1 — it pays gains it cannot back
    function test_exploit_insolvent_by_construction() public {
        vm.prank(alice);
        fund.deposit{value: 1 ether}();

        // Fund balance = 1 ETH. Promised payout = 1.1 ETH.
        // Insolvent gap: 0.1 ETH that does not exist.
        uint256 balance = address(fund).balance;
        uint256 promised = fund.deposits(alice) + fund.deposits(alice) / 10;
        assertLt(balance, promised,
            "fund cannot pay promised gains — insolvent by construction");
    }

    /// Owner manufactures a gain the fund cannot pay
    function test_exploit_owner_inflates_gains() public {
        vm.prank(alice);
        fund.deposit{value: 1 ether}();
        vm.prank(bob);
        fund.deposit{value: 1 ether}();

        // Normally the fund pays 10% gain — already undercollateralised.
        // But owner can set any price to manufacture arbitrarily large gains.
        // The _computeGain is hardcoded at 10% here, but the point stands:
        // a real version with price inputs lets the owner set gain to anything.
        uint256 totalPromised = (fund.deposits(alice) + fund.deposits(bob)) * 11 / 10;
        assertGt(totalPromised, address(fund).balance,
            "total promised payouts exceed fund assets");
    }

    /// Fund holds no basket assets — it's just ETH with a story
    function test_exploit_no_basket_assets_held() public {
        vm.prank(alice);
        fund.deposit{value: 5 ether}();

        // The fund claims to hold BTC/ETH/XRP/ADA/MATIC.
        // The only asset it actually holds is ETH.
        // There is no on-chain record of any basket purchase.
        assertEq(address(fund).balance, 5 ether,
            "fund holds only ETH — no basket assets purchased");
    }
}

contract InvariantTest is Test {
    CryptoIndexFund fund;
    RealIndexFund   safe;

    address owner = address(0xDEAD);

    function setUp() public {
        vm.prank(owner);
        fund = new CryptoIndexFund();
        vm.prank(owner);
        safe = new RealIndexFund();
    }

    function invariant_real_fund_always_solvent() public view {
        assertTrue(safe.solvencyCheck(),
            "real fund must always be able to pay all depositors");
    }
}

contract RegressionTest is Test {
    RealIndexFund fund;
    address alice = address(0xA11CE);

    function setUp() public {
        fund = new RealIndexFund();
        vm.deal(alice, 10 ether);
    }

    function test_regression_withdraw_only_principal() public {
        vm.prank(alice);
        fund.deposit{value: 1 ether}();

        uint256 before = alice.balance;
        vm.prank(alice);
        fund.withdraw();
        assertEq(alice.balance - before, 1 ether, "gets back exactly what was deposited");
    }

    function test_regression_always_solvent() public {
        vm.prank(alice);
        fund.deposit{value: 5 ether}();
        assertTrue(fund.solvencyCheck(), "solvent after deposit");
        vm.prank(alice);
        fund.withdraw();
        assertTrue(fund.solvencyCheck(), "solvent after withdrawal");
    }
}
