# BlindCurve — blind batch-auction launch window for memecoins

**BNB Chain Privacy Hackathon · Four.meme track ("Private Moves, Public Memes")**

Memecoin launches are sniped in the first blocks: bots see every buy, front-run the
bonding curve, and dump on retail. BlindCurve replaces the first-come-first-served
opening with a short **commit–reveal batch auction** on BNB Chain:

1. **Commit** — bidders submit `keccak256(contract, bidder, qty, price, salt)` plus an
   escrow deposit rounded up to a fixed bucket. Observers see a wallet, a hash and a
   bucket amount — not the price, quantity, or exact spend. Nothing to snipe or copy.
2. **Reveal** — bids open; each reveal must match its commitment, the per-wallet cap
   and the reserve price, and escrow must cover the bid value.
3. **Settle** — uniform-price clearing computed on-chain: bids above the clearing
   price fill in full, bids at the clearing price share the remainder pro-rata
   (largest-remainder dust), everyone pays the same clearing price. Undersubscribed
   launches clear at the reserve price. Non-revealers lose 10% of escrow, so
   withholding is not a free option.
4. **Claim** — winners pull tokens + refund; the creator pulls proceeds (including
   penalties) + unsold tokens. Then the public bonding curve can open.

## What stays private / who can see what / how rules are verified

| Information | Commit window | After reveal |
|---|---|---|
| Bid price, quantity | hidden (hash only) | public |
| Exact spend | hidden inside escrow bucket | derivable |
| Wallet participation | public | public |
| Supply, reserve, cap, deadlines | public | public |
| Clearing price & allocations | n/a | computed on-chain, anyone can recompute |

Privacy is **temporal** (no sniping/copy-trading during price discovery), not
permanent anonymity — stated plainly, not oversold. Per-wallet caps bound
single-wallet share but do not stop Sybil wallets.

## Run it

```bash
# Contracts (Foundry, no external dependencies)
forge test -vv            # 6 tests

# Frontend settlement logic (same algorithm as the contract)
node --test frontend/auction.test.js   # 5 tests

# Demo page (static, no wallet, no real funds)
python3 -m http.server 8080 --directory frontend
# open http://127.0.0.1:8080
```

Demo scenario: supply 1,000 units, reserve 0.001 BNB/unit, cap 600/wallet.
Alice bids 600 @ 0.003, Bob and Carol 600 @ 0.002, Dave never reveals.
Clearing price 0.002 → Alice fills 600 (pays clearing, not her bid, refund 0.6 BNB),
Bob and Carol get 200 each pro-rata, Dave refunds 90% of escrow.

## Layout

- `contracts/BlindCurve.sol` — auction contract + minimal demo ERC20
- `test/BlindCurve.t.sol` — self-contained Foundry tests (no forge-std)
- `frontend/index.html` — interactive 3-phase demo
- `frontend/auction.js` — settlement algorithm mirroring the contract, unit-tested
- `submit-kit/SUBMIT_KIT.md` — HackQuest fields, X post draft, video script (drafts only)

Built with AI assistance, then compiled and unit-tested locally. No mainnet
deployment, no real funds, no fake transaction hashes.
