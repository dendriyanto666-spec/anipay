// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {anipay} from "../src/anipay.sol";
import {MockUSD8} from "../src/mocks/MockUSD8.sol";
import {Trail} from "../src/Trail.sol";
import {Nest} from "../src/Nest.sol";
import {Escrow, INestView} from "../src/Escrow.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {ApprovalQueue} from "../src/ApprovalQueue.sol";
import {PauseGuard} from "../src/PauseGuard.sol";
import {Subscription} from "../src/Subscription.sol";

/// @notice Unit tests for the supporter features (6, 1, 2, 3, 4, 5, 8 —
//         8 is dashboard-only, so no contract tests) against MockUSD8.
contract FeaturesTest is Test {
    MockUSD8 internal token;
    anipay internal pay;
    Trail internal trail;
    Nest internal nest;
    Escrow internal escrow;
    PayeeRegistry internal registry;
    ApprovalQueue internal queue;
    PauseGuard internal guard;
    Subscription internal subs;

    address internal owner = address(this);
    uint256 internal agentKey = 0xA11CE;
    address internal agent;
    uint256 internal workerKey = 0xB0B;
    address internal worker;
    address internal merchant = address(0xD474A); // DataHub mock merchant
    address internal relayer = address(0xE14E4);

    bytes32 internal constant TASK = keccak256("price-data");
    bytes32 internal constant ORDER_1 = keccak256("order-f1");

    uint256 internal constant PRICE = 500_000; // 0.50 tUSD8

    function setUp() public {
        agent = vm.addr(agentKey);
        worker = vm.addr(workerKey);
        token = new MockUSD8();
        pay = new anipay(token);
        token.mint(agent, 5_000_000);
        pay.setPolicy(agent, 1_000_000, 5_000_000, 0);
        pay.setMerchantAllowed(agent, merchant, true);

        trail = new Trail(address(pay));
        nest = new Nest(address(trail));
        trail.setNest(address(nest));
        escrow = new Escrow(token, trail, INestView(address(nest)));
        trail.setEscrow(address(escrow));
        registry = new PayeeRegistry();
        queue = new ApprovalQueue(500_000); // 0.50 tUSD8 threshold
        guard = new PauseGuard();
        subs = new Subscription();
        queue.setRelayer(relayer);
        guard.setRelayer(relayer);
        subs.setRelayer(relayer);
        queue.seedSeen(agent, merchant); // DataHub has payment history
    }

    // ---- helpers ----

    function _payViaAnipay(bytes32 orderId, uint256 amount) internal {
        vm.prank(agent);
        token.approve(address(pay), amount);
        vm.prank(agent);
        pay.pay(orderId, merchant, amount);
    }

    function _makeTrail() internal {
        _payViaAnipay(ORDER_1, PRICE);
        trail.noteSettlement(TASK, merchant, agent, PRICE, ORDER_1);
    }

    function _createEscrow() internal returns (uint256 id) {
        uint256[] memory milestones = new uint256[](2);
        milestones[0] = 100_000;
        milestones[1] = 100_000;
        vm.prank(agent);
        token.approve(address(escrow), 200_000);
        vm.prank(agent);
        // The worker IS the merchant here (DataHub does the job) — that is
        // what ties the escrow completion to the (taskType -> merchant) trail.
        id = escrow.create(merchant, TASK, milestones, uint64(block.timestamp + 7 days));
    }

    // ---- 1. Escrow ----

    function testEscrowCreateLocksFunds() public {
        uint256 id = _createEscrow();
        assertEq(token.balanceOf(address(escrow)), 200_000);
        assertEq(token.balanceOf(agent), 5_000_000 - 200_000);
        Escrow.Job memory j = escrow.escrowOf(id);
        assertEq(uint256(j.state), 0); // Funded
        assertEq(j.totalLocked, 200_000);
    }

    function testEscrowApproveMilestoneReleases() public {
        uint256 id = _createEscrow();
        vm.prank(merchant);
        escrow.submitDeliverable(id, keccak256("output-1"));
        vm.prank(agent);
        escrow.approveMilestone(id, 0);
        assertEq(token.balanceOf(merchant), 100_000);
        assertEq(escrow.remainingLocked(id), 100_000);
        Escrow.Job memory j = escrow.escrowOf(id);
        assertEq(uint256(j.state), 1); // Delivered (not yet completed)
    }

    function testEscrowFullCompletionAddsTrailPoints() public {
        _makeTrail();
        uint256 id = _createEscrow();
        vm.prank(merchant);
        escrow.submitDeliverable(id, keccak256("output-1"));
        vm.prank(agent);
        escrow.approveMilestone(id, 0);
        vm.prank(agent);
        escrow.approveMilestone(id, 1);
        assertEq(token.balanceOf(merchant), PRICE + 200_000);
        assertEq(uint256(escrow.escrowOf(id).state), 2); // Completed
        assertEq(trail.effectiveStrength(TASK, merchant), 3); // +3 dig points
    }

    function testEscrowRejectAndResolveToPayer() public {
        uint256 id = _createEscrow();
        vm.prank(merchant);
        escrow.submitDeliverable(id, keccak256("bad-output"));
        vm.prank(agent);
        escrow.rejectDeliverable(id, "output does not match the spec");
        assertEq(uint256(escrow.escrowOf(id).state), 4); // Disputed
        escrow.resolveDispute(id, false);
        assertEq(token.balanceOf(agent), 5_000_000);
        assertEq(uint256(escrow.escrowOf(id).state), 3); // Refunded
    }

    function testEscrowRejectAndResolveToWorker() public {
        _makeTrail();
        uint256 id = _createEscrow();
        vm.prank(merchant);
        escrow.submitDeliverable(id, keccak256("output-1"));
        vm.prank(agent);
        escrow.rejectDeliverable(id, "late");
        escrow.resolveDispute(id, true);
        assertEq(token.balanceOf(merchant), PRICE + 200_000);
        assertEq(trail.effectiveStrength(TASK, merchant), 3);
    }

    function testEscrowRefundAfterTimeout() public {
        uint256 id = _createEscrow();
        vm.warp(block.timestamp + 8 days);
        vm.prank(agent);
        escrow.refundAfterTimeout(id);
        assertEq(token.balanceOf(agent), 5_000_000);
        assertEq(uint256(escrow.escrowOf(id).state), 3); // Refunded
    }

    function testEscrowClaimAfterTimeout() public {
        _makeTrail();
        uint256 id = _createEscrow();
        vm.prank(merchant);
        escrow.submitDeliverable(id, keccak256("output-1"));
        vm.warp(block.timestamp + 8 days + 1 days + 1);
        vm.prank(merchant);
        escrow.claimAfterTimeout(id);
        assertEq(token.balanceOf(merchant), PRICE + 200_000);
        assertEq(trail.effectiveStrength(TASK, merchant), 3);
    }

    function testEscrowOnlyWorkerDelivers() public {
        uint256 id = _createEscrow();
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(Escrow.NotWorker.selector, agent));
        escrow.submitDeliverable(id, keccak256("x"));
    }

    function testEscrowCollapseSweep() public {
        _makeTrail();
        // Dig the room: two escrow completions via the queen = 6 points.
        // The second completion already digs it (checkDig runs inside).
        trail.recordEscrowCompletion(TASK, merchant);
        trail.recordEscrowCompletion(TASK, merchant);
        (Nest.Chamber memory c0,) = nest.chamberOf(TASK);
        assertEq(uint256(c0.state), 1); // Dug
        // Lock an escrow, then let the trail evaporate 14 days (6 >> 2 = 1 < 2).
        uint256 id = _createEscrow();
        vm.warp(block.timestamp + 14 days);
        assertTrue(nest.collapseIfWeak(TASK));
        (Nest.Chamber memory c1,) = nest.chamberOf(TASK);
        assertEq(uint256(c1.state), 2); // Collapsed
        escrow.collapseSweep(id);
        assertEq(token.balanceOf(agent), 5_000_000 - PRICE); // only the trail payment is gone
        assertEq(uint256(escrow.escrowOf(id).state), 5); // Swept
    }

    function testEscrowCollapseSweepRevertsWhenDug() public {
        _makeTrail();
        uint256 id = _createEscrow();
        vm.expectRevert(abi.encodeWithSelector(Escrow.NotCollapsed.selector, TASK));
        escrow.collapseSweep(id);
    }

    // ---- 2. Payee Registry ----

    function testPayeeRegisterResolveVerify() public {
        vm.prank(merchant);
        registry.register("DataHub", "data-api", "https://datahub.example");
        assertEq(registry.resolve("DataHub"), merchant);
        assertTrue(registry.isKnown(merchant));
        assertFalse(registry.isVerified(merchant));
        registry.verify(merchant, true);
        assertTrue(registry.isVerified(merchant));
        PayeeRegistry.Payee memory p = registry.lookup(merchant);
        assertEq(p.name, "DataHub");
        assertEq(p.businessType, "data-api");
    }

    function testPayeeRegisterForAndFlag() public {
        registry.registerFor(merchant, "DataHub", "data-api", "https://datahub.example");
        registry.verify(merchant, true);
        registry.flag(merchant, true, "impersonation report");
        assertFalse(registry.isVerified(merchant)); // flagged overrides verified
        PayeeRegistry.Payee memory p = registry.lookup(merchant);
        assertTrue(p.flagged);
    }

    function testPayeeNameTaken() public {
        vm.prank(merchant);
        registry.register("DataHub", "data-api", "https://datahub.example");
        address other = address(0xCAFE);
        vm.prank(other);
        vm.expectRevert(abi.encodeWithSelector(PayeeRegistry.NameTaken.selector, "DataHub"));
        registry.register("DataHub", "data-api", "https://evil.example");
    }

    // ---- 3. Approval Queue ----

    function testApprovalNeedsApprovalThreshold() public {
        assertTrue(queue.needsApproval(agent, merchant, 600_000)); // over 0.50
        assertFalse(queue.needsApproval(agent, merchant, 500_000)); // at threshold, seen merchant
    }

    function testApprovalNeedsApprovalNewMerchant() public {
        address fresh = address(0xF00D);
        assertTrue(queue.needsApproval(agent, fresh, 100_000)); // never paid before
    }

    function testApprovalRequestApproveFlow() public {
        bytes32 authHash = keccak256("auth-1");
        uint256 id = queue.requestApproval(ORDER_1, agent, merchant, 600_000, 0, 3600, authHash);
        assertFalse(queue.approvalOf(authHash));
        // Idempotent: requesting the same auth again returns the same id.
        assertEq(queue.requestApproval(ORDER_1, agent, merchant, 600_000, 0, 3600, authHash), id);
        queue.approve(id);
        assertTrue(queue.approvalOf(authHash));
        uint256[] memory pending = queue.pendingIds();
        assertEq(pending.length, 0);
    }

    function testApprovalRejectFlow() public {
        bytes32 authHash = keccak256("auth-2");
        uint256 id = queue.requestApproval(ORDER_1, agent, merchant, 600_000, 0, 3600, authHash);
        queue.reject(id);
        assertFalse(queue.approvalOf(authHash));
        assertEq(uint256(queue.requestOf(id).state), 2); // Rejected
    }

    function testApprovalNoteSettledMarksSeen() public {
        address fresh = address(0xF00D);
        assertTrue(queue.needsApproval(agent, fresh, 100_000));
        vm.prank(relayer);
        queue.noteSettled(agent, fresh);
        assertFalse(queue.needsApproval(agent, fresh, 100_000));
    }

    function testApprovalNoteSettledNonRelayerReverts() public {
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(ApprovalQueue.NotRelayer.selector, agent));
        queue.noteSettled(agent, merchant);
    }

    // ---- 4. PauseGuard ----

    function testPauseUnpause() public {
        assertFalse(guard.paused(agent));
        guard.pause(agent, "manual review");
        assertTrue(guard.paused(agent));
        (bool isPaused, string memory reason,,) = guard.pauseInfo(agent);
        assertTrue(isPaused);
        assertEq(reason, "manual review");
        guard.unpause(agent);
        assertFalse(guard.paused(agent));
    }

    function testAutoPauseByRelayer() public {
        vm.prank(relayer);
        guard.autoPause(agent, "amount 3x the median");
        assertTrue(guard.paused(agent));
        // Auto-pause is idempotent and the relayer can never unpause.
        vm.prank(relayer);
        guard.autoPause(agent, "again");
        vm.prank(relayer);
        vm.expectRevert(abi.encodeWithSelector(PauseGuard.NotOwner.selector, relayer));
        guard.unpause(agent);
    }

    function testAutoPauseNonRelayerReverts() public {
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(PauseGuard.NotRelayer.selector, agent));
        guard.autoPause(agent, "spoof");
    }

    // ---- 5. Subscription ----

    function _makePlan() internal returns (uint256 planId) {
        planId = subs.createPlan(merchant, 100_000, 5, 30, TASK);
    }

    function testSubscriptionCreateSubscribe() public {
        uint256 planId = _makePlan();
        vm.prank(agent);
        uint256 subId = subs.subscribe(planId);
        Subscription.Sub memory s = subs.subOf(subId);
        assertTrue(s.active);
        assertEq(subs.remainingCalls(subId), 5);
    }

    function testSubscriptionRecordCallQuota() public {
        uint256 planId = _makePlan();
        vm.prank(agent);
        uint256 subId = subs.subscribe(planId);
        for (uint256 i = 0; i < 5; i++) {
            vm.prank(relayer);
            subs.recordCall(subId, keccak256(abi.encode("order", i)));
        }
        assertEq(subs.remainingCalls(subId), 0);
        vm.prank(relayer);
        vm.expectRevert(abi.encodeWithSelector(Subscription.QuotaExceeded.selector, subId, 5));
        subs.recordCall(subId, keccak256("order-6"));
    }

    function testSubscriptionPeriodRollover() public {
        uint256 planId = _makePlan();
        vm.prank(agent);
        uint256 subId = subs.subscribe(planId);
        vm.prank(relayer);
        subs.recordCall(subId, keccak256("order-1"));
        assertEq(subs.remainingCalls(subId), 4);
        vm.warp(block.timestamp + 31 days);
        assertEq(subs.remainingCalls(subId), 5); // new period, quota back
    }

    function testSubscriptionCancelStopsMetering() public {
        uint256 planId = _makePlan();
        vm.prank(agent);
        uint256 subId = subs.subscribe(planId);
        vm.prank(agent);
        subs.cancel(subId);
        assertEq(subs.remainingCalls(subId), 0);
        vm.prank(relayer);
        vm.expectRevert(abi.encodeWithSelector(Subscription.InactiveSub.selector, subId));
        subs.recordCall(subId, keccak256("order-1"));
    }

    function testSubscriptionRecordCallOnlyRelayer() public {
        uint256 planId = _makePlan();
        vm.prank(agent);
        uint256 subId = subs.subscribe(planId);
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(Subscription.NotRelayer.selector, agent));
        subs.recordCall(subId, keccak256("order-1"));
    }

    function testSubscriptionDoubleRecordReverts() public {
        uint256 planId = _makePlan();
        vm.prank(agent);
        uint256 subId = subs.subscribe(planId);
        vm.prank(relayer);
        subs.recordCall(subId, ORDER_1);
        vm.prank(relayer);
        vm.expectRevert(abi.encodeWithSelector(Subscription.AlreadyRecorded.selector, ORDER_1));
        subs.recordCall(subId, ORDER_1);
    }
}
