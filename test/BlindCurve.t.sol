// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BlindCurve, DemoMemeToken} from "../contracts/BlindCurve.sol";

interface Vm {
    function warp(uint256) external;
    function prank(address) external;
    function deal(address, uint256) external;
    function expectRevert() external;
}

/// Self-contained tests (no forge-std dependency): forge test -vv
contract BlindCurveTest {
    Vm constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address creator = address(0xC0FFEE);
    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address carol = address(0xCA401);
    address dave = address(0xDA9E);

    DemoMemeToken token;
    BlindCurve curve;

    // supply 1000, reserve 0.001 BNB/unit, cap 600/wallet, bucket 0.01 BNB
    function setUp() public {
        vm.deal(creator, 10 ether);
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
        vm.deal(carol, 10 ether);
        vm.deal(dave, 10 ether);
    }

    function _deploy() internal returns (BlindCurve c, DemoMemeToken t) {
        vm.prank(creator);
        t = new DemoMemeToken(10_000);
        c = new BlindCurve(creator, address(t), 1_000, 0.001 ether, 600, 0.01 ether, 1 hours, 1 hours);
        vm.prank(creator);
        t.approve(address(c), 1_000);
        vm.prank(creator);
        c.fund();
    }

    function _commit(BlindCurve c, address who, uint256 qty, uint256 price, bytes32 salt, uint256 escrow) internal {
        bytes32 commitment = c.commitmentFor(who, qty, price, salt);
        vm.prank(who);
        c.commit{value: escrow}(commitment);
    }

    function testOversubscribedUniformPriceProRata() public {
        (BlindCurve c, DemoMemeToken t) = _deploy();
        // Alice 600 @ 0.003, Bob 600 @ 0.002, Carol 600 @ 0.002. Supply 1000.
        // Clearing = 0.002, Alice fills 600, Bob+Carol share 400 pro-rata = 200 each.
        _commit(c, alice, 600, 0.003 ether, bytes32("a"), 1.8 ether);
        _commit(c, bob, 600, 0.002 ether, bytes32("b"), 1.2 ether);
        _commit(c, carol, 600, 0.002 ether, bytes32("c"), 1.2 ether);
        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(alice); c.reveal(600, 0.003 ether, bytes32("a"));
        vm.prank(bob); c.reveal(600, 0.002 ether, bytes32("b"));
        vm.prank(carol); c.reveal(600, 0.002 ether, bytes32("c"));
        vm.warp(block.timestamp + 1 hours + 1);
        c.settle();
        require(c.clearingPrice() == 0.002 ether, "clearing");
        require(c.totalAllocated() == 1_000, "allocated");
        (, , , , uint256 allocA, ,) = c.bids(alice);
        (, , , , uint256 allocB, ,) = c.bids(bob);
        (, , , , uint256 allocC, ,) = c.bids(carol);
        require(allocA == 600 && allocB == 200 && allocC == 200, "allocations");
        uint256 balBefore = alice.balance;
        vm.prank(alice); c.claim();
        require(t.balanceOf(alice) == 600, "alice tokens");
        require(alice.balance - balBefore == 1.8 ether - 600 * 0.002 ether, "alice refund 0.6");
        vm.prank(bob); c.claim();
        require(t.balanceOf(bob) == 200, "bob tokens");
    }

    function testUndersubscribedReservePriceAndUnsold() public {
        (BlindCurve c, DemoMemeToken t) = _deploy();
        _commit(c, alice, 100, 0.005 ether, bytes32("a"), 0.5 ether);
        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(alice); c.reveal(100, 0.005 ether, bytes32("a"));
        vm.warp(block.timestamp + 1 hours + 1);
        c.settle();
        require(c.clearingPrice() == 0.001 ether, "reserve clearing");
        vm.prank(alice); c.claim();
        require(t.balanceOf(alice) == 100, "tokens");
        address cr = c.creator();
        uint256 before = cr.balance;
        vm.prank(cr); c.creatorClaim();
        require(t.balanceOf(cr) == 9_900, "unsold back (10000-1000 funded+900)");
        require(cr.balance - before == 100 * 0.001 ether, "proceeds");
    }

    function testNonRevealPenaltyAndRefund() public {
        (BlindCurve c,) = _deploy();
        _commit(c, alice, 100, 0.002 ether, bytes32("a"), 0.2 ether);
        _commit(c, dave, 100, 0.002 ether, bytes32("d"), 0.2 ether); // never reveals
        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(alice); c.reveal(100, 0.002 ether, bytes32("a"));
        vm.warp(block.timestamp + 1 hours + 1);
        c.settle();
        uint256 before = dave.balance;
        vm.prank(dave); c.claim();
        require(dave.balance - before == 0.18 ether, "90% refund, 10% penalty");
        require(c.creatorProceeds() == 100 * 0.001 ether + 0.02 ether, "proceeds+penalty");
    }

    function testCommitRules() public {
        (BlindCurve c,) = _deploy();
        // escrow not bucket multiple
        bytes32 commitment = c.commitmentFor(alice, 10, 0.002 ether, bytes32("a"));
        vm.prank(alice);
        vm.expectRevert();
        c.commit{value: 0.015 ether}(commitment);
        // double commit
        _commit(c, alice, 10, 0.002 ether, bytes32("a"), 0.02 ether);
        vm.prank(alice);
        vm.expectRevert();
        c.commit{value: 0.02 ether}(commitment);
        // creator cannot bid
        address cr = c.creator();
        vm.deal(cr, 1 ether);
        bytes32 cc = c.commitmentFor(cr, 10, 0.002 ether, bytes32("x"));
        vm.prank(cr);
        vm.expectRevert();
        c.commit{value: 0.02 ether}(cc);
    }

    function testRevealRules() public {
        (BlindCurve c,) = _deploy();
        _commit(c, alice, 700, 0.002 ether, bytes32("a"), 1.4 ether); // over cap 600
        _commit(c, bob, 100, 0.002 ether, bytes32("b"), 0.2 ether);
        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(alice);
        vm.expectRevert();
        c.reveal(700, 0.002 ether, bytes32("a")); // cap
        vm.prank(bob);
        vm.expectRevert();
        c.reveal(100, 0.002 ether, bytes32("wrong")); // bad salt
        // copied commitment cannot be revealed by another wallet:
        // bob's commitment binds bob; carol has no bid at all.
        vm.prank(carol);
        vm.expectRevert();
        c.reveal(100, 0.002 ether, bytes32("b"));
    }

    function testDoubleClaimReverts() public {
        (BlindCurve c,) = _deploy();
        _commit(c, alice, 100, 0.002 ether, bytes32("a"), 0.2 ether);
        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(alice); c.reveal(100, 0.002 ether, bytes32("a"));
        vm.warp(block.timestamp + 1 hours + 1);
        c.settle();
        vm.prank(alice); c.claim();
        vm.prank(alice);
        vm.expectRevert();
        c.claim();
    }
}

