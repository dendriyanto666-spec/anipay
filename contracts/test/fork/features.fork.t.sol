// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {anipay} from "../../src/anipay.sol";
import {Trail, INest} from "../../src/Trail.sol";
import {Nest} from "../../src/Nest.sol";
import {Escrow, INestView} from "../../src/Escrow.sol";
import {ApprovalQueue} from "../../src/ApprovalQueue.sol";
import {Subscription} from "../../src/Subscription.sol";
import {PauseGuard} from "../../src/PauseGuard.sol";

interface ITUSD8 {
    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function balanceOf(address account) external view returns (uint256);
    function decimals() external view returns (uint8);
}

/// @notice Fork tests for the supporter features against the REAL tUSD8 on a
///         local fork of Aevum testnet (anvil --fork-url https://rpc-test.qday.info,
///         chain 440050). Run: forge test --match-path 'test/fork/*'
///         --fork-url http://127.0.0.1:8555 -vv
contract FeaturesForkTest is Test {
    address internal constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;

    anipay internal pay;
    Trail internal trail;
    Nest internal nest;
    Escrow internal escrow;
    ApprovalQueue internal queue;
    Subscription internal subs;
    PauseGuard internal guard;

    uint256 internal agentKey = 0xA11CE;
    address internal agent;
    address internal merchant = address(0xD474A); // DataHub mock merchant
    address internal relayer = address(0xE14E4);

    bytes32 internal constant TASK = keccak256("price-data");
    uint256 internal constant PRICE = 500_000; // 0.50 tUSD8

    function setUp() public {
        require(block.chainid == 440050, "run on the Aevum fork (chain 440050)");
        agent = vm.addr(agentKey);
        pay = new anipay(IERC20(TUSD8));
        deal(TUSD8, agent, 5_000_000);
        pay.setPolicy(agent, 1_000_000, 5_000_000, 0);
        pay.setMerchantAllowed(agent, merchant, true);

        trail = new Trail(address(pay));
        nest = new Nest(address(trail));
        trail.setNest(address(nest));
        escrow = new Escrow(IERC20(TUSD8), trail, INestView(address(nest)));
        trail.setEscrow(address(escrow));
        queue = new ApprovalQueue(500_000);
        queue.setRelayer(relayer);
        queue.seedSeen(agent, merchant);
        subs = new Subscription();
        subs.setRelayer(relayer);
        guard = new PauseGuard();
        guard.setRelayer(relayer);
    }

    // ---- helpers ----

    function _auth(bytes32 orderId, uint256 amount, uint256 validAfter, uint256 validBefore)
        internal
        view
        returns (uint8 v, bytes32 r, bytes32 s)
    {
        bytes32 nonce = pay.authorizationNonce(orderId);
        bytes32 digest = keccak256(
            abi.encodePacked(
                "\x19\x01",
                ITUSD8(TUSD8).DOMAIN_SEPARATOR(),
                keccak256(
                    abi.encode(
                        keccak256(
                            "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
                        ),
                        agent,
                        address(pay),
                        amount,
                        validAfter,
                        validBefore,
                        nonce
                    )
                )
            )
        );
        (v, r, s) = vm.sign(agentKey, digest);
    }

    function _payReal(bytes32 orderId, uint256 amount) internal {
        uint256 validAfter = block.timestamp - 1;
        uint256 validBefore = validAfter + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _auth(orderId, amount, validAfter, validBefore);
        pay.payWithAuthorization(orderId, agent, merchant, amount, validAfter, validBefore, v, r, s);
    }

    // ---- escrow: full arc with the real token, trail earns +3 ----

    function testForkEscrowFullArcRealToken() public {
        assertEq(ITUSD8(TUSD8).decimals(), 6);
        bytes32 orderId = keccak256("order-fork-escrow-1");
        _payReal(orderId, PRICE);
        trail.noteSettlement(TASK, merchant, agent, PRICE, orderId);
        assertEq(trail.effectiveStrength(TASK, merchant), 0); // settlement alone: no points

        uint256[] memory milestones = new uint256[](2);
        milestones[0] = 100_000;
        milestones[1] = 100_000;
        vm.prank(agent);
        IERC20(TUSD8).approve(address(escrow), 200_000);
        vm.prank(agent);
        uint256 id = escrow.create(merchant, TASK, milestones, uint64(block.timestamp + 7 days));
        assertEq(ITUSD8(TUSD8).balanceOf(address(escrow)), 200_000);

        vm.prank(merchant);
        escrow.submitDeliverable(id, keccak256("fork-output"));
        vm.prank(agent);
        escrow.approveMilestone(id, 0);
        vm.prank(agent);
        escrow.approveMilestone(id, 1);

        assertEq(ITUSD8(TUSD8).balanceOf(merchant), PRICE + 200_000);
        assertEq(uint256(escrow.escrowOf(id).state), 2); // Completed
        assertEq(trail.effectiveStrength(TASK, merchant), 3); // +3 dig points
    }

    // ---- approval queue: a big payment needs a human, then it flows ----

    function testForkApprovalQueueBigPayment() public {
        bytes32 orderId = keccak256("order-fork-approval-1");
        uint256 amount = 600_000; // over the 0.50 threshold
        assertTrue(queue.needsApproval(agent, merchant, amount));

        uint256 validAfter = block.timestamp - 1;
        uint256 validBefore = validAfter + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _auth(orderId, amount, validAfter, validBefore);
        bytes32 authHash =
            keccak256(abi.encode(orderId, agent, merchant, amount, validAfter, validBefore, v, r, s));
        uint256 reqId =
            queue.requestApproval(orderId, agent, merchant, amount, validAfter, validBefore, authHash);
        assertFalse(queue.approvalOf(authHash));
        queue.approve(reqId);
        assertTrue(queue.approvalOf(authHash));

        pay.payWithAuthorization(orderId, agent, merchant, amount, validAfter, validBefore, v, r, s);
        assertEq(ITUSD8(TUSD8).balanceOf(merchant), amount);
        assertTrue(pay.isPaid(orderId, agent));
    }

    // ---- subscription: quota is metered on real payments ----

    function testForkSubscriptionQuotaRealToken() public {
        uint256 planId = subs.createPlan(merchant, 100_000, 2, 30, TASK);
        vm.prank(agent);
        uint256 subId = subs.subscribe(planId);
        assertEq(subs.remainingCalls(subId), 2);

        for (uint256 i = 0; i < 2; i++) {
            bytes32 orderId = keccak256(abi.encode("sub-order", i));
            _payReal(orderId, 100_000);
            vm.prank(relayer);
            subs.recordCall(subId, orderId);
        }
        assertEq(subs.remainingCalls(subId), 0);
        bytes32 third = keccak256("sub-order-3");
        _payReal(third, 100_000); // the payment itself still settles...
        vm.prank(relayer);
        vm.expectRevert(abi.encodeWithSelector(Subscription.QuotaExceeded.selector, subId, 2));
        subs.recordCall(subId, third); // ...but the meter refuses a third call
    }

    // ---- collapse sweep: room dug, 14-day warp, collapsed, funds swept ----

    function testForkCollapseSweepRealToken() public {
        bytes32 orderId = keccak256("order-fork-sweep-1");
        _payReal(orderId, PRICE);
        trail.noteSettlement(TASK, merchant, agent, PRICE, orderId);
        trail.recordEscrowCompletion(TASK, merchant);
        trail.recordEscrowCompletion(TASK, merchant); // 6 points -> dug
        (Nest.Chamber memory c0,) = nest.chamberOf(TASK);
        assertEq(uint256(c0.state), 1); // Dug

        uint256[] memory milestones = new uint256[](1);
        milestones[0] = 200_000;
        vm.prank(agent);
        IERC20(TUSD8).approve(address(escrow), 200_000);
        vm.prank(agent);
        uint256 id = escrow.create(merchant, TASK, milestones, uint64(block.timestamp + 30 days));

        vm.warp(block.timestamp + 14 days); // strength 6 >> 2 = 1 < 2
        assertTrue(nest.collapseIfWeak(TASK));
        escrow.collapseSweep(id);
        assertEq(uint256(escrow.escrowOf(id).state), 5); // Swept
        // Agent paid 0.50 for the trail + 0.20 locked then swept back.
        assertEq(ITUSD8(TUSD8).balanceOf(agent), 5_000_000 - PRICE);
    }
}
