// BlindCurve uniform-price batch auction — mirrors contracts/BlindCurve.sol settle().
// Works in browser (window.BlindCurveAuction) and Node (module.exports) for tests.
(function (root) {
  "use strict";

  // bids: [{name, qty, price, revealed}] price in BNB per unit (float for demo;
  // on-chain it is wei integers — same algorithm, exact integer math there).
  // Returns {clearingPrice, allocations: Map name->qty, totalAllocated}
  function settleAuction({ supply, reservePrice, bids }) {
    const revealed = bids.filter((b) => b.revealed);
    const allocations = new Map(bids.map((b) => [b.name, 0]));
    if (revealed.length === 0) {
      return { clearingPrice: reservePrice, allocations, totalAllocated: 0 };
    }
    const sorted = [...revealed].sort((a, b) => b.price - a.price);
    const totalDemand = sorted.reduce((s, b) => s + b.qty, 0);
    if (totalDemand <= supply) {
      let total = 0;
      for (const b of sorted) { allocations.set(b.name, b.qty); total += b.qty; }
      return { clearingPrice: reservePrice, allocations, totalAllocated: total };
    }
    let cumulative = 0, clearingPrice = reservePrice;
    for (const b of sorted) {
      cumulative += b.qty;
      if (cumulative >= supply) { clearingPrice = b.price; break; }
    }
    let filledAbove = 0, marginalDemand = 0;
    for (const b of sorted) {
      if (b.price > clearingPrice) { allocations.set(b.name, b.qty); filledAbove += b.qty; }
      else if (b.price === clearingPrice) marginalDemand += b.qty;
    }
    const remaining = supply - filledAbove;
    let distributed = 0;
    for (const b of sorted) {
      if (b.price === clearingPrice) {
        const alloc = Math.floor((remaining * b.qty) / marginalDemand);
        allocations.set(b.name, alloc);
        distributed += alloc;
      }
    }
    let dust = remaining - distributed;
    while (dust > 0) {
      let best = null, bestRemainder = -1;
      for (const b of sorted) {
        if (b.price !== clearingPrice) continue;
        const floorAlloc = Math.floor((remaining * b.qty) / marginalDemand);
        if (allocations.get(b.name) > floorAlloc || allocations.get(b.name) >= b.qty) continue;
        const remainder = (remaining * b.qty) % marginalDemand;
        if (remainder > bestRemainder) { best = b; bestRemainder = remainder; }
      }
      if (!best) break;
      allocations.set(best.name, allocations.get(best.name) + 1);
      dust--;
    }
    const totalAllocated = [...allocations.values()].reduce((s, v) => s + v, 0);
    return { clearingPrice, allocations, totalAllocated };
  }

  // Escrow bucket rounding: deposit is rounded up to a bucket multiple so the
  // exact bid value is hidden inside the bucket during the commit window.
  function bucketEscrow(qty, price, bucket) {
    const value = qty * price;
    return Math.ceil(value / bucket - 1e-12) * bucket;
  }

  const api = { settleAuction, bucketEscrow };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  root.BlindCurveAuction = api;
})(typeof window !== "undefined" ? window : globalThis);
