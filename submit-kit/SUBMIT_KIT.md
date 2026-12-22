# BlindCurve — Submit Kit (DRAFT ONLY — nothing submitted, registered, or posted)

Hackathon: BNB Chain Privacy Hackathon (HackQuest)
Track: Four.meme — "Private Moves, Public Memes" ($5,000 pool)
Deadline: 15 January 2027, 23:59 UTC
Required submission links: codebase, app website, X post, video pitch.

## ⚠️ Verify before submitting
1. **Multiple entries:** a different project (QuietCart, AnomaPay track) was already
   prepared/submitted for this same hackathon. Confirm on HackQuest / with organizers
   that a second, distinct project in a different track is allowed for the same team
   before submitting BlindCurve. If only one entry per team is allowed, do not submit
   this as a second entry.
2. Track-specific requirements on the HackQuest track page (prize split, any required
   Four.meme integration evidence) — re-check at submission time.
3. Payout/KYC terms for the track.

## HackQuest fields (English, ready to paste)

**Title:** BlindCurve — Blind Batch-Auction Launch Window for Memecoins

**Tagline:** Stop launch sniping: hidden bids, one uniform clearing price, then the
public curve opens.

**Description:**
Memecoin launches are sniped in the first blocks: bots see every buy, front-run the
bonding curve, and dump on retail. BlindCurve replaces the first-come-first-served
opening with a short commit–reveal batch auction on BNB Chain. During the commit
window, observers see only a wallet, a commitment hash, and an escrow deposit rounded
up to a fixed bucket — bid price, quantity, and exact spend stay hidden, so there is
nothing to snipe or copy. At reveal, every bid must match its hash, the per-wallet
cap, and the reserve price. Settlement is a uniform-price auction computed on-chain:
bids above the clearing price fill in full, bids at the clearing price share the
remainder pro-rata, and every winner pays the same clearing price. Non-revealers lose
10% of escrow, so withholding is not a free option. Privacy is temporal — price
discovery happens blind, then bids become public and anyone can recompute the result.
The contract is dependency-free Solidity with 6 Foundry tests; the demo page runs the
same settlement algorithm in the browser (5 unit tests) with no wallet and no real
funds. Built with AI assistance, then compiled and tested locally.

**Links:** [codebase URL — TBD] · [app website URL — TBD after deploy]

## X post draft (post only after approval)

Memecoin launches get sniped in block one. 🦇 BlindCurve makes the opening blind:
hidden commit–reveal bids, one uniform clearing price for every winner, per-wallet
caps — then the public curve opens. Built for the @BNBCHAIN Privacy Hackathon,
Four.meme track. Demo: [URL]

## Video pitch script (~90 seconds, English)

- 0:00–0:15 — "Every memecoin launch leaks its order flow. Bots see the first buys,
  front-run the curve, and retail pays the sniper tax."
- 0:15–0:35 — Show commit phase. "BlindCurve opens with a blind window. You see a
  wallet, a hash, and a bucketed escrow. Price and quantity are hidden — nothing to
  snipe, nothing to copy."
- 0:35–0:55 — Reveal. "Bids open and must match their hashes and the per-wallet cap.
  Dave withholds his reveal — that costs ten percent of his escrow."
- 0:55–1:15 — Settle. "One uniform clearing price. Alice bid highest, fills in full,
  but pays the clearing price like everyone else. Bob and Carol share the remainder
  pro-rata."
- 1:15–1:30 — "Then the public curve opens, with the sniper window already closed.
  BlindCurve: private moves, public memes. Code and demo are linked below."

## Remaining human/external steps (not done)
1. Confirm multi-entry rule (above).
2. Deploy demo page to a public URL; publish codebase repo.
3. Optional: deploy contract to BSC testnet (chain 97) with a testnet-only wallet
   and add the address/tx evidence — needs approval; no mainnet.
4. Record/upload video pitch; post X draft; submit on HackQuest before deadline.
