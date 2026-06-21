# Printing Money — Labs 🪙

Hands-on [Foundry](https://book.getfoundry.sh/) labs that accompany the book
**[*Printing Money*](https://tsoma2.gumroad.com/l/printingmoney)** — a practical tour of how
value is created, exploited, and secured across DeFi, bridges, ZK, and post-quantum systems.
Each chapter ships a self-contained, runnable lab: the mechanism (or vulnerability), a working
exploit or proof, and the fix.

> 📕 **Get the book:** https://tsoma2.gumroad.com/l/printingmoney

## Chapters & labs
| Ch | Lab | Theme |
|----|-----|-------|
| 01 | `ch01-memecoin-honeypot` | Honeypot token mechanics & detection |
| 02 | `ch02-index-fund` | On-chain index / basket construction |
| 03 | `ch03-perps-dex` | Perpetuals DEX mechanics |
| 04 | `ch04-amm-attacks` | AMM manipulation & invariant breaks |
| 05 | `ch05-arb-sandwich` | MEV: arbitrage & sandwich attacks |
| 06 | `ch06-bridge-paid-twice` | Bridge double-spend / replay |
| 07 | `ch07-lock-mint-bridge` | Lock-and-mint bridge solvency |
| 10 | `ch10-fake-dice` | On-chain randomness / fake-RNG games |
| 14 | `ch14-zk-proof-wrong-statement` | ZK: proving the wrong statement |
| 17 | `ch17-post-quantum` | Post-quantum signatures (ML-DSA / ML-KEM) |
| 21 | `ch21-greedy-active-learning` | ML: active-learning labeling strategies |
| 23 | `ch23-model-reads-not` | ML / LLM failure modes |

## Run a lab
```bash
cd ch07-lock-mint-bridge
forge install
forge test -vvv
```

## Why this exists
Most security writing is abstract. These labs are executable: clone, run the test suite, watch
the exploit land, then read the mitigation.

## License
MIT — use the labs freely for learning and teaching.
