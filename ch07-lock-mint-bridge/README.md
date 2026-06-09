# Chapter 7 Lab — Auditing a Lock-and-Mint Bridge

**From:** *Printing Money* — Chapter 7, "Auditing My Own Bridge"

A lock-and-mint bridge is one accounting invariant:

> wrapped tokens minted on the destination chain must never exceed
> collateral locked on the source chain.

This lab breaks that invariant three ways, then fixes it.

---

## Prerequisites

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

## Setup

```bash
git clone <repo>
cd ch07-lock-mint-bridge
forge install foundry-rs/forge-std
forge build
```

## Exercises

### Exercise 1 — Find the bug (read first, run second)

Open `src/SourceVault.sol` and `src/DestinationMint.sol`.

Answer these before running any tests:

1. `SourceVault.finalize()` is missing one line. What should it check?
2. `DestinationMint.mint()` takes a `commitId` parameter it never uses.
   What should happen the second time the same `commitId` is passed?
3. `SourceVault.refund()` can be called after `finalize()` for the same
   commit. Why is that a problem?

Write your answers down. Then run Exercise 2.

---

### Exercise 2 — Watch the exploits execute

```bash
forge test --match-contract ExploitReproductionTest -vvv
```

Three tests, all passing (green = bug confirmed):

- `test_exploit_fabricated_mint` — attacker mints 1000 ETH of wrapped
  tokens with no collateral
- `test_exploit_double_spend` — one deposit yields tokens AND the ETH back
- `test_exploit_replay_mint` — same commitId minted twice

Compare the output to your answers from Exercise 1.

---

### Exercise 3 — Implement the fix

The fixed contracts are in `src/SourceVaultFixed.sol` and
`src/DestinationMintFixed.sol`. Three changes close all three exploits:

| Location | Fix |
|---|---|
| `DestinationMintFixed.mint()` | consume `commitId` on first call; revert on replay |
| `SourceVaultFixed.finalize()` | verify `commitId` was committed; mark finalized |
| `SourceVaultFixed.refund()` | revert if `commitId` is already finalized |

Read the fixed contracts. Understand why each change closes the
corresponding exploit. Then run the regression tests:

```bash
forge test --match-contract RegressionTest -vvv
```

All three should revert exactly where expected.

---

### Exercise 4 — Run the invariant fuzzer

```bash
# Vulnerable version — goes RED immediately
forge test --match-contract VulnerableBridgeInvariantTest

# Fixed version — stays GREEN through 512 runs × 100 depth
forge test --match-contract FixedBridgeInvariantTest
```

The invariant under test:

```solidity
function invariant_supply_le_collateral() public view {
    assertLe(
        dest.totalSupply(),
        vault.totalLocked(),
        "BROKEN: wrapped supply exceeds locked collateral"
    );
}
```

The fuzzer finds a one-call counterexample on the vulnerable version in
under a second. On the fixed version it runs to completion without a
failure.

---

## The Fix Pattern

The root cause of all three exploits is the same: **no on-chain binding
between source-lock state and destination-mint state**. Each component
trusted the relayer's assertion rather than verifying a cryptographic
proof that the corresponding event occurred.

The fix binds the two sides through the `commitId`:

1. `commitId` is created at deposit (source)
2. `commitId` is consumed at mint (destination) — first call wins
3. `commitId` is marked finalized at finalize (source) — blocks refund

This is the commit-reveal-consume pattern. One lock, one mint, one
finalization. The invariant holds.

---

## Exploit Classes Covered

| Test | Class | Real-world analogue |
|---|---|---|
| Fabricated mint | CSIV | Wormhole ($320M) |
| Double-spend | CSIV | Poly Network ($611M) |
| Replay mint | EDNI | Meter.io ($4M) |

CSIV = Cross-Domain Supply Invariant Violation  
EDNI = Event Delivery Non-Idempotency

See Chapter 7 for the full audit write-up and Chapter 10 for the
complete BRIDGE-bench taxonomy.
