// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {anipay} from "../src/anipay.sol";
import {Trail} from "../src/Trail.sol";
import {Nest} from "../src/Nest.sol";
import {MockUSD8} from "../src/mocks/MockUSD8.sol";

/// @notice Unit tests for the weapon: Trail (Jejak Teruji) + Nest (Galian).
///         Covers settlement noting, receipts, EIP-712 attestations, the
///         distinct-consumer rule, decay, slash, dig and collapse.
contract TrailNestTest is Test {
    MockUSD8 internal token;
    anipay internal pay;
    Trail internal trail;
    Nest internal nest;

    address internal owner = address(this);
    uint256 internal agentKey = 0xA11CE;
    address internal agent;
    uint256 internal merchantKey = 0xD474A; // DataHub mock merchant
    address internal merchant;
    address internal stranger = address(0xBEEF);

    uint256[5] internal consumerKeys = [
        uint256(0xC01),
        uint256(0xC02),
        uint256(0xC03),
        uint256(0xC04),
        uint256(0xC05)
    ];

    bytes32 internal constant TASK_PRICE = keccak256("price-data");
    bytes32 internal constant TASK_WEATHER = keccak256("weather-data");
    bytes32 internal constant TASK_NEVER = keccak256("never-seen");

    uint256 internal constant PER_PAYMENT_CAP = 1_000_000; // 1 tUSD8
    uint256 internal constant DAILY_CAP = 5_000_000; // 5 tUSD8
    uint256 internal constant NURSERY_PAYMENT = 100_000; // 0.10 tUSD8

    function setUp() public {
        agent = vm.addr(agentKey);
        merchant = vm.addr(merchantKey);
        token = new MockUSD8();
        pay = new anipay(token);
        token.mint(agent, 10_000_000); // 10 tUSD8
        pay.setPolicy(agent, PER_PAYMENT_CAP, DAILY_CAP, 0);
        pay.setMerchantAllowed(agent, merchant, true);
        trail = new Trail(address(pay));
        nest = new Nest(address(trail));
        trail.setNest(address(nest));
    }

    // ---- helpers ----

    function _pay(bytes32 orderId, address merchant_, uint256 amount) internal {
        vm.prank(agent);
        token.approve(address(pay), amount);
        vm.prank(agent);
        pay.pay(orderId, merchant_, amount);
    }

    function _auth(
        bytes32 orderId,
        uint256 amount,
        uint256 validAfter,
        uint256 validBefore
    ) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        bytes32 nonce = pay.authorizationNonce(orderId);
        bytes32 digest = keccak256(
            abi.encodePacked(
                "\x19\x01",
                token.DOMAIN_SEPARATOR(),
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

    function _attestSig(
        uint256 consumerKey,
        bytes32 receiptId,
        bytes32 consumerJob,
        uint256 nonce,
        uint256 deadline
    ) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        bytes32 digest = keccak256(
            abi.encodePacked(
                "\x19\x01",
                trail.DOMAIN_SEPARATOR(),
                keccak256(
                    abi.encode(
                        trail.ATTEST_TYPEHASH(),
                        vm.addr(consumerKey),
                        receiptId,
                        consumerJob,
                        nonce,
                        deadline
                    )
                )
            )
        );
        (v, r, s) = vm.sign(consumerKey, digest);
    }

    function _attest(uint256 consumerKey, bytes32 receiptId, bytes32 consumerJob)
        internal
    {
        address consumer = vm.addr(consumerKey);
        uint256 nonce = trail.attestationNonce(consumer);
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _attestSig(
            consumerKey, receiptId, consumerJob, nonce, deadline
        );
        trail.attestConsumption(consumer, receiptId, consumerJob, nonce, deadline, v, r, s);
    }

    /// @notice Pay + note + receipt + one attestation, repeated n times with
    ///         n distinct consumers. Returns the last receipt id.
    function _grow(bytes32 taskType, address merchant_, uint256 amount, uint256 n)
        internal
        returns (bytes32 lastReceipt)
    {
        for (uint256 i = 0; i < n; i++) {
            bytes32 orderId = keccak256(abi.encode(taskType, merchant_, i));
            _pay(orderId, merchant_, amount);
            trail.noteSettlement(taskType, merchant_, agent, amount, orderId);
            bytes32 outputHash = keccak256(abi.encode("output", taskType, i));
            bytes32 jobId = keccak256(abi.encode("job", taskType, i));
            vm.prank(agent);
            lastReceipt = trail.recordReceipt(taskType, orderId, outputHash, jobId);
            _attest(
                consumerKeys[i], lastReceipt, keccak256(abi.encode("consumer-job", i))
            );
        }
    }

    function _chamberState(bytes32 taskType) internal view returns (Nest.State) {
        (Nest.Chamber memory c, ) = nest.chamberOf(taskType);
        return c.state;
    }

    // ---- settlement noting ----

    function testNoteSettlementHappy() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        assertTrue(trail.settlementNoted(orderId));
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 0); // no strength yet
        (address best, uint256 strength) = trail.bestMerchant(TASK_PRICE);
        assertEq(best, address(0)); // no proven trail yet
        assertEq(strength, 0);
        assertEq(trail.trailPrice(TASK_PRICE), 0);
    }

    function testNoteSettlementUnpaidReverts() public {
        bytes32 orderId = keccak256("order-1");
        vm.expectRevert(
            abi.encodeWithSelector(Trail.NotPaid.selector, orderId, agent)
        );
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
    }

    function testNoteSettlementMismatchReverts() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        vm.expectRevert(
            abi.encodeWithSelector(Trail.PaymentMismatch.selector, orderId)
        );
        trail.noteSettlement(TASK_PRICE, merchant, agent, 200_000, orderId);
    }

    function testNoteSettlementIdempotent() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        (uint256 rawPoints, , uint256 distinct, uint256 settlements, bool exists) =
            trail.trails(TASK_PRICE, merchant);
        assertEq(rawPoints, 0);
        assertEq(distinct, 0);
        assertEq(settlements, 1); // second call was a no-op
        assertTrue(exists);
    }

    // ---- receipts ----

    function testRecordReceiptHappy() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        (bytes32 taskType, address m, address p, uint256 amount, , , bool exists) =
            trail.receipts(receiptId);
        assertTrue(exists);
        assertEq(taskType, TASK_PRICE);
        assertEq(m, merchant);
        assertEq(p, agent);
        assertEq(amount, NURSERY_PAYMENT);
    }

    function testRecordReceiptWrongCallerReverts() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(Trail.NotReceiptParty.selector, stranger)
        );
        trail.recordReceipt(TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1"));
    }

    function testRecordReceiptDuplicateReverts() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        vm.prank(agent);
        vm.expectRevert(
            abi.encodeWithSelector(Trail.ReceiptExists.selector, receiptId)
        );
        trail.recordReceipt(TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1"));
    }

    // ---- attestations ----

    function testAttestationAddsOnePoint() public {
        bytes32 receiptId = _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 1);
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 1);
        (uint256 rawPoints, , uint256 distinct, , ) = trail.trails(TASK_PRICE, merchant);
        assertEq(rawPoints, 1);
        assertEq(distinct, 1);
        // Receipt id is deterministic and reproducible.
        assertEq(
            receiptId,
            keccak256(
                abi.encode(
                    TASK_PRICE,
                    merchant,
                    agent,
                    keccak256(abi.encode("output", TASK_PRICE, 0)),
                    keccak256(abi.encode("job", TASK_PRICE, 0))
                )
            )
        );
    }

    function testAttestationReplayReverts() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        address consumer = vm.addr(consumerKeys[0]);
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _attestSig(
            consumerKeys[0], receiptId, keccak256("consumer-job"), 0, deadline
        );
        trail.attestConsumption(consumer, receiptId, keccak256("consumer-job"), 0, deadline, v, r, s);
        // Same signature again: nonce already consumed.
        vm.expectRevert(
            abi.encodeWithSelector(Trail.BadNonce.selector, consumer, 1, 0)
        );
        trail.attestConsumption(consumer, receiptId, keccak256("consumer-job"), 0, deadline, v, r, s);
    }

    function testAttestationBadSignatureReverts() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        address consumer = vm.addr(consumerKeys[0]);
        uint256 deadline = block.timestamp + 1 hours;
        // Signed by consumer 1, claimed as consumer 0.
        (uint8 v, bytes32 r, bytes32 s) = _attestSig(
            consumerKeys[1], receiptId, keccak256("consumer-job"), 0, deadline
        );
        vm.expectRevert(abi.encodeWithSelector(Trail.BadSignature.selector, consumer));
        trail.attestConsumption(consumer, receiptId, keccak256("consumer-job"), 0, deadline, v, r, s);
    }

    function testSelfAttestationReverts() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _attestSig(
            merchantKey, receiptId, keccak256("consumer-job"), 0, deadline
        );
        vm.expectRevert(
            abi.encodeWithSelector(Trail.SelfAttestation.selector, merchant)
        );
        trail.attestConsumption(merchant, receiptId, keccak256("consumer-job"), 0, deadline, v, r, s);
    }

    function testSameConsumerTwiceCountsOnce() public {
        // Consumer 0 attests receipt 1 -> +1.
        bytes32 orderId1 = keccak256("order-1");
        _pay(orderId1, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId1);
        vm.prank(agent);
        bytes32 receipt1 = trail.recordReceipt(
            TASK_PRICE, orderId1, keccak256("output-1"), keccak256("job-1")
        );
        _attest(consumerKeys[0], receipt1, keccak256("consumer-job-1"));
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 1);
        // Consumer 0 attests a SECOND receipt of the same trail -> reverts.
        bytes32 orderId2 = keccak256("order-2");
        _pay(orderId2, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId2);
        vm.prank(agent);
        bytes32 receipt2 = trail.recordReceipt(
            TASK_PRICE, orderId2, keccak256("output-2"), keccak256("job-2")
        );
        address consumer = vm.addr(consumerKeys[0]);
        uint256 nonce = trail.attestationNonce(consumer);
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _attestSig(
            consumerKeys[0], receipt2, keccak256("consumer-job-2"), nonce, deadline
        );
        vm.expectRevert(
            abi.encodeWithSelector(Trail.AlreadyContributed.selector, consumer)
        );
        trail.attestConsumption(consumer, receipt2, keccak256("consumer-job-2"), nonce, deadline, v, r, s);
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 1);
    }

    function testAttestationExpiredReverts() public {
        bytes32 orderId = keccak256("order-1");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        address consumer = vm.addr(consumerKeys[0]);
        uint256 deadline = block.timestamp - 1;
        (uint8 v, bytes32 r, bytes32 s) = _attestSig(
            consumerKeys[0], receiptId, keccak256("consumer-job"), 0, deadline
        );
        vm.expectRevert(
            abi.encodeWithSelector(Trail.AttestationExpired.selector, deadline)
        );
        trail.attestConsumption(consumer, receiptId, keccak256("consumer-job"), 0, deadline, v, r, s);
    }

    // ---- escrow completion (+3) ----

    function testEscrowCompletionAddsThreePoints() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 1); // 1 point
        trail.recordEscrowCompletion(TASK_PRICE, merchant); // +3
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 4);
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Nursery); // 4 < 5
    }

    function testEscrowCompletionOnlyOwnerOrEscrow() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 1);
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(Trail.NotAuthorized.selector, stranger)
        );
        trail.recordEscrowCompletion(TASK_PRICE, merchant);
    }

    // ---- the dig ----

    function testDigAtThreshold() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 5);
        (Nest.Chamber memory c, uint256 strength) = nest.chamberOf(TASK_PRICE);
        assertEq(uint256(c.state), uint256(Nest.State.Dug));
        assertEq(c.preferredMerchant, merchant);
        assertEq(c.cap, 1_000_000); // queen max, up from nursery 0.10
        assertEq(c.dailyCap, 5_000_000);
        assertEq(c.priceMedian, NURSERY_PAYMENT); // all 5 settlements 0.10
        assertEq(strength, 5);
        (uint256 cap, uint256 dailyCap) = nest.capFor(TASK_PRICE);
        assertEq(cap, 1_000_000);
        assertEq(dailyCap, 5_000_000);
    }

    function testFourPointsStayNursery() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 4);
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Nursery);
        (uint256 cap, ) = nest.capFor(TASK_PRICE);
        assertEq(cap, 100_000); // still nursery
    }

    function testEscrowPlusAttestationsDig() public {
        // 1 attestation (+1) + 1 escrow completion (+3) + 1 attestation (+1) = 5.
        bytes32 orderId = keccak256("order-escrow");
        _pay(orderId, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        vm.prank(agent);
        bytes32 receipt1 = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        _attest(consumerKeys[0], receipt1, keccak256("consumer-job-1"));
        trail.recordEscrowCompletion(TASK_PRICE, merchant);
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 4);
        bytes32 orderId2 = keccak256("order-escrow-2");
        _pay(orderId2, merchant, NURSERY_PAYMENT);
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId2);
        vm.prank(agent);
        bytes32 receipt2 = trail.recordReceipt(
            TASK_PRICE, orderId2, keccak256("output-2"), keccak256("job-2")
        );
        _attest(consumerKeys[1], receipt2, keccak256("consumer-job-2"));
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Dug);
    }

    // ---- decay + collapse ----

    function testDecayHalvesEveryWeek() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 5);
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 5);
        vm.warp(block.timestamp + 7 days);
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 2); // 5 >> 1
        vm.warp(block.timestamp + 7 days);
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 1); // 5 >> 2
    }

    function testCollapseBelowThreshold() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 5);
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Dug);
        vm.warp(block.timestamp + 7 days); // strength 2 == threshold: no collapse
        assertFalse(nest.collapseIfWeak(TASK_PRICE));
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Dug);
        vm.warp(block.timestamp + 7 days); // strength 1 < 2: collapses
        assertTrue(nest.collapseIfWeak(TASK_PRICE));
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Collapsed);
        (uint256 cap, ) = nest.capFor(TASK_PRICE);
        assertEq(cap, 100_000); // back to nursery
    }

    function testCollapsedRoomCanBeDugAgain() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 5);
        vm.warp(block.timestamp + 14 days);
        assertTrue(nest.collapseIfWeak(TASK_PRICE));
        // Trail recovers: fresh points reset the decay clock (lastUpdate = now).
        // Raw points are history — the 5 old points are still there, decayed
        // to 1 effective before the new points land: 5 + 3 + 3 = 11 raw.
        trail.recordEscrowCompletion(TASK_PRICE, merchant);
        trail.recordEscrowCompletion(TASK_PRICE, merchant);
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 11);
        // The first escrow completion already re-dug the room via Trail's
        // automatic checkDig callback — a manual checkDig now returns false
        // because the room is already Dug.
        assertFalse(nest.checkDig(TASK_PRICE));
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Dug);
    }

    function testSlashZeroesTrailThenCollapses() public {
        _grow(TASK_WEATHER, merchant, NURSERY_PAYMENT, 5);
        assertTrue(_chamberState(TASK_WEATHER) == Nest.State.Dug);
        trail.slashTrail(TASK_WEATHER, merchant);
        assertEq(trail.effectiveStrength(TASK_WEATHER, merchant), 0);
        assertTrue(nest.collapseIfWeak(TASK_WEATHER));
        assertTrue(_chamberState(TASK_WEATHER) == Nest.State.Collapsed);
    }

    function testSlashOnlyOwner() public {
        _grow(TASK_WEATHER, merchant, NURSERY_PAYMENT, 1);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Trail.NotOwner.selector, stranger));
        trail.slashTrail(TASK_WEATHER, merchant);
    }

    // ---- best merchant + median price ----

    function testBestMerchantPicksStrongest() public {
        address merchantB = vm.addr(0xBEEF2);
        pay.setMerchantAllowed(agent, merchantB, true);
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 3); // 3 points
        _grow(TASK_PRICE, merchantB, NURSERY_PAYMENT, 1); // 1 point
        (address best, uint256 strength) = trail.bestMerchant(TASK_PRICE);
        assertEq(best, merchant);
        assertEq(strength, 3);
    }

    function testTrailPriceMedian() public {
        // Three settlements 0.10 / 0.20 / 0.30 + one attestation -> median 0.20.
        bytes32 orderId1 = keccak256("order-m1");
        _pay(orderId1, merchant, 100_000);
        trail.noteSettlement(TASK_PRICE, merchant, agent, 100_000, orderId1);
        bytes32 orderId2 = keccak256("order-m2");
        _pay(orderId2, merchant, 200_000);
        trail.noteSettlement(TASK_PRICE, merchant, agent, 200_000, orderId2);
        bytes32 orderId3 = keccak256("order-m3");
        _pay(orderId3, merchant, 300_000);
        trail.noteSettlement(TASK_PRICE, merchant, agent, 300_000, orderId3);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId1, keccak256("output-1"), keccak256("job-1")
        );
        _attest(consumerKeys[0], receiptId, keccak256("consumer-job-1"));
        assertEq(trail.trailPrice(TASK_PRICE), 200_000);
    }

    // ---- queen params + manual powers ----

    function testQueenParamsChangeThreshold() public {
        Nest.QueenParams memory p = Nest.QueenParams({
            digThreshold: 3,
            collapseThreshold: 1,
            nurseryPerPaymentCap: 100_000,
            nurseryDailyCap: 1_000_000,
            roomPerPaymentCap: 1_000_000,
            roomDailyCap: 5_000_000
        });
        nest.setQueenParams(p);
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 3);
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Dug);
    }

    function testQueenParamsBadReverts() public {
        Nest.QueenParams memory p = Nest.QueenParams({
            digThreshold: 2,
            collapseThreshold: 2, // must be < digThreshold
            nurseryPerPaymentCap: 100_000,
            nurseryDailyCap: 1_000_000,
            roomPerPaymentCap: 1_000_000,
            roomDailyCap: 5_000_000
        });
        vm.expectRevert(abi.encodeWithSelector(Nest.BadParams.selector));
        nest.setQueenParams(p);
    }

    function testManualDigAndSeal() public {
        nest.digManually(TASK_PRICE, merchant);
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Dug);
        (uint256 cap, ) = nest.capFor(TASK_PRICE);
        assertEq(cap, 1_000_000);
        nest.sealManually(TASK_PRICE);
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Collapsed);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Nest.NotOwner.selector, stranger));
        nest.digManually(TASK_PRICE, merchant);
    }

    function testCapForUnseenTaskTypeIsNursery() public {
        (uint256 cap, uint256 dailyCap) = nest.capFor(TASK_NEVER);
        assertEq(cap, 100_000);
        assertEq(dailyCap, 1_000_000);
    }

    function testTaskTypeEnumeration() public {
        _grow(TASK_PRICE, merchant, NURSERY_PAYMENT, 1);
        _grow(TASK_WEATHER, merchant, NURSERY_PAYMENT, 1);
        assertEq(nest.taskTypeCount(), 2);
        assertEq(nest.taskTypeAt(0), TASK_PRICE);
        assertEq(nest.taskTypeAt(1), TASK_WEATHER);
    }

    // ---- full gasless flow (EIP-3009) ----

    function testFullGaslessFlow() public {
        bytes32 orderId = keccak256("order-gasless");
        uint256 validAfter = block.timestamp - 1;
        uint256 validBefore = validAfter + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _auth(orderId, NURSERY_PAYMENT, validAfter, validBefore);
        pay.payWithAuthorization(
            orderId, agent, merchant, NURSERY_PAYMENT, validAfter, validBefore, v, r, s
        );
        assertTrue(pay.isPaid(orderId, agent));
        trail.noteSettlement(TASK_PRICE, merchant, agent, NURSERY_PAYMENT, orderId);
        vm.prank(agent);
        bytes32 receiptId = trail.recordReceipt(
            TASK_PRICE, orderId, keccak256("output-1"), keccak256("job-1")
        );
        _attest(consumerKeys[0], receiptId, keccak256("consumer-job-1"));
        assertEq(trail.effectiveStrength(TASK_PRICE, merchant), 1);
        assertTrue(_chamberState(TASK_PRICE) == Nest.State.Nursery); // 1 < 5
    }
}
