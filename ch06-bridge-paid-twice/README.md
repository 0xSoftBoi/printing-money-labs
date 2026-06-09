# Chapter 6 Lab — The Bridge That Paid Twice

**From:** *Printing Money* — Chapter 6, "The Bridge That Paid Twice"

The bug is one missing mapping and two missing lines. The consequence is
a token bridge that pays every deposit twice — once legitimately, once
whenever the relayer restarts, reconnects, or the source chain reorgs.

---

## Prerequisites

```bash
curl -L https://foundry.paradigm.xyz | bash && foundryup
```

## Setup

```bash
cd ch06-bridge-paid-twice
forge install foundry-rs/forge-std
forge build
```

---

## The Vulnerability

Event delivery is not exactly-once. A relayer that calls `release()` on
every `Deposit` event it observes will re-deliver that event after:

- A chain **reorg** that rolls back the source-chain block
- A relayer **restart** that replays its event log from the last checkpoint
- A **reconnect** after an RPC drop that replayed from the last known block

The destination bridge contract must make `release()` idempotent. The
vulnerable version doesn't. It accepts every call regardless of whether
the same `depositId` was already processed.

---

## Exercises

### Exercise 1 — Find the bug (read before you run)

Open `src/TokenBridge.sol`. Answer before running anything:

1. What single mapping would make `release()` idempotent?
2. The error `AlreadyReleased` is declared but never thrown. Where should
   it be used?
3. Why does the order of operations matter — should you mark the
   `depositId` as released before or after calling `token.transfer()`?

---

### Exercise 2 — Watch the exploits execute

```bash
forge test --match-contract ExploitReproductionTest -vvv
```

Three scenarios, all green:

| Test | Trigger | Effect |
|---|---|---|
| `test_exploit_relayer_restart` | Relayer restarts, replays event log | Alice receives 200 tokens from a 100-token deposit |
| `test_exploit_reorg_double_pay` | Source chain reorgs, event re-delivered | Bob receives 1000 tokens from a 500-token deposit |
| `test_exploit_depositId_reuse` | Weak hash collision, same id used twice | Attacker drains 100 tokens using Alice's depositId |

The real-world analogues are Meter.io ($4.4M, Feb 2022) and pNetwork
($12.7M, Sep 2021) — both EDNI: Event Delivery Non-Idempotency.

---

### Exercise 3 — Implement the fix

Open `src/TokenBridgeFixed.sol`. Three changes, two lines:

```solidity
// Add to state
mapping(bytes32 => bool) public released;

// Add to release(), before transfer
if (released[depositId]) revert AlreadyReleased();
released[depositId] = true;
```

The mark-before-transfer order matters: if `token.transfer()` calls back
into the bridge (reentrancy), the release is already marked and the
reentrant call reverts. This is the check-effects-interactions pattern
applied to the idempotency guard.

Run the regression tests:

```bash
forge test --match-contract RegressionTest -vvv
```

All four should pass. Delete either fix line and the corresponding
regression goes red.

---

### Exercise 4 — Run the invariant fuzzer

```bash
# Vulnerable — goes RED
forge test --match-contract VulnerableBridgeInvariantTest

# (No fixed invariant test — regression suite covers the fixed version)
```

The invariant:

```solidity
function invariant_no_double_release() public view {
    uint256 bridgeBalance = token.balanceOf(address(bridge));
    uint256 expected      = initialBridgeBalance - totalLegitReleased;
    assertEq(bridgeBalance, expected, "EDNI exploit succeeded");
}
```

The fuzzer's `replayRelease()` action re-sends a previously used
`depositId`. On the vulnerable contract it drains extra tokens and breaks
the invariant. On the fixed contract it reverts — the invariant holds.

---

## The Fix Pattern

The pattern is **consume-on-first-call**: a `depositId` transitions from
unprocessed to processed exactly once. Any subsequent call with the same
id reverts. This is the same idempotency key pattern used in payment
APIs, message queues, and distributed systems — the bridge is just a
message queue with money in it.

The one-line diagnosis from Chapter 6 still holds: **event delivery
isn't exactly-once, but your contract must be**.

---

## Exploit Class

| Class | Name | This lab |
|---|---|---|
| EDNI | Event Delivery Non-Idempotency | ✓ |

See Chapter 6 for the relayer architecture diagram and the full
event-delivery failure taxonomy. See Chapter 8 Lab for CSIV — the other
half of the bridge exploit split.
