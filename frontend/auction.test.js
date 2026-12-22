// Run: node --test frontend/auction.test.js
const { test } = require("node:test");
const assert = require("node:assert");
const { settleAuction, bucketEscrow } = require("./auction.js");

test("oversubscribed: uniform clearing price + pro-rata marginal (matches Solidity test)", () => {
  const r = settleAuction({
    supply: 1000, reservePrice: 0.001,
    bids: [
      { name: "alice", qty: 600, price: 0.003, revealed: true },
      { name: "bob", qty: 600, price: 0.002, revealed: true },
      { name: "carol", qty: 600, price: 0.002, revealed: true },
    ],
  });
  assert.strictEqual(r.clearingPrice, 0.002);
  assert.strictEqual(r.allocations.get("alice"), 600);
  assert.strictEqual(r.allocations.get("bob"), 200);
  assert.strictEqual(r.allocations.get("carol"), 200);
  assert.strictEqual(r.totalAllocated, 1000);
});

test("undersubscribed: reserve price, all fill", () => {
  const r = settleAuction({
    supply: 1000, reservePrice: 0.001,
    bids: [{ name: "alice", qty: 100, price: 0.005, revealed: true }],
  });
  assert.strictEqual(r.clearingPrice, 0.001);
  assert.strictEqual(r.allocations.get("alice"), 100);
});

test("unrevealed bids get zero allocation", () => {
  const r = settleAuction({
    supply: 1000, reservePrice: 0.001,
    bids: [
      { name: "alice", qty: 100, price: 0.002, revealed: true },
      { name: "dave", qty: 100, price: 0.002, revealed: false },
    ],
  });
  assert.strictEqual(r.allocations.get("dave"), 0);
  assert.strictEqual(r.totalAllocated, 100);
});

test("largest-remainder dust sums exactly to supply", () => {
  const bids = [1, 2, 3].map((i) => ({ name: "b" + i, qty: 333, price: 0.002, revealed: true }));
  const r = settleAuction({ supply: 500, reservePrice: 0.001, bids });
  assert.strictEqual(r.totalAllocated, 500);
  for (const v of r.allocations.values()) assert.ok(v === 166 || v === 167);
});

test("bucket escrow rounds up to bucket multiple", () => {
  assert.ok(Math.abs(bucketEscrow(100, 0.0015, 0.01) - 0.15) < 1e-9);
  assert.ok(Math.abs(bucketEscrow(100, 0.00151, 0.01) - 0.16) < 1e-9);
});
