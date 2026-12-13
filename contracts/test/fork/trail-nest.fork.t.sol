// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {anipay} from "../../src/anipay.sol";
import {Trail} from "../../src/Trail.sol";
import {Nest} from "../../src/Nest.sol";

interface ITUSD8 {
    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function balanceOf(address account) external view returns (uint256);
    function decimals() external view returns (uint8);
}

/// @notice Fork tests for the weapon (Trail + Nest) against the REAL tUSD8 on
///         a local fork of Aevum testnet (anvil --fork-url https://rpc-test.qday.info,
///         chain 440050). This is the "sarang runtuh" act of the demo: the full
///         growth arc, then a 14-day time-warp and the collapse — the mechanism
///         is identical on the live chain, only time is sped up here.
///         Run: forge test --match-path 'test/fork/*'
///              --fork-url http://127.0.0.1:8555 -vv
contract TrailNestForkTest is Test {
    address internal constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    address internal constant DATAHUB = 0xf1f46bA25BF229381E3Aeef8751c9c20bd208646;

    anipay internal pay;
    Trail internal trail;
    Nest internal nest;

    uint256 internal agentKey = 0xA11CE;
    address internal agent;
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
    uint256 internal constant NURSERY_PAYMENT = 100_000; // 0.10 tUSD8

    function setUp() public {
        require(block.chainid == 440050, "run on the Aevum fork (chain 440050)");
        agent = vm.addr(agentKey);
        pay = new anipay(IERC20(TUSD8));
        deal(TUSD8, agent, 5_000_000); // 5 tUSD8, like the faucet
        pay.setPolicy(agent, 1_000_000, 5_000_000, 0);
        pay.setMerchantAllowed(agent, DATAHUB, true);
        trail = new Trail(address(pay));
        nest = new Nest(address(trail));
        trail.setNest(address(nest));
    }

    // ---- helpers ----

    function _payGasless(bytes32 orderId, uint256 amount) internal {
        uint256 validAfter = block.timestamp - 1;
        uint256 validBefore = validAfter + 1 hours;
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
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(agentKey, digest);
        pay.payWithAuthorization(orderId, agent, DATAHUB, amount, validAfter, validBefore, v, r, s);
    }

    function _attest(uint256 consumerKey, bytes32 receiptId, bytes32 consumerJob) internal {
        address consumer = vm.addr(consumerKey);
        uint256 nonce = trail.attestationNonce(consumer);
        uint256 deadline = block.timestamp + 1 hours;
        bytes32 digest = keccak256(
            abi.encodePacked(
                "\x19\x01",
                trail.DOMAIN_SEPARATOR(),
                keccak256(
                    abi.encode(
                        trail.ATTEST_TYPEHASH(),
                        consumer,
                        receiptId,
                        consumerJob,
                        nonce,
                        deadline
                    )
                )
            )
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(consumerKey, digest);
        trail.attestConsumption(consumer, receiptId, consumerJob, nonce, deadline, v, r, s);
    }

    /// @notice Real gasless payment + note + receipt + one attestation, n times.
    function _grow(bytes32 taskType, uint256 amount, uint256 n) internal {
        for (uint256 i = 0; i < n; i++) {
            bytes32 orderId = keccak256(abi.encode(taskType, i));
            _payGasless(orderId, amount);
            trail.noteSettlement(taskType, DATAHUB, agent, amount, orderId);
            vm.prank(agent);
            bytes32 receiptId = trail.recordReceipt(
                taskType,
                orderId,
                keccak256(abi.encode("output", taskType, i)),
                keccak256(abi.encode("job", taskType, i))
            );
            _attest(consumerKeys[i], receiptId, keccak256(abi.encode("consumer-job", i)));
        }
    }

    // ---- the full arc on the fork: grow -> dig -> warp -> collapse ----

    function testForkFullArcDigThenCollapse() public {
        // Tanah kosong: no chambers yet.
        assertEq(nest.taskTypeCount(), 0);
        (uint256 cap, ) = nest.capFor(TASK_PRICE);
        assertEq(cap, 100_000); // nursery

        // Jejak pertama + pembibitan: 5 real payments, 5 receipts, 5 distinct
        // downstream consumers prove the output was used. (The fork starts
        // from live state, so DataHub already holds 1.00 tUSD8 — assert the
        // delta, not the absolute balance.)
        uint256 datahubBefore = ITUSD8(TUSD8).balanceOf(DATAHUB);
        uint256 agentBefore = ITUSD8(TUSD8).balanceOf(agent);
        _grow(TASK_PRICE, NURSERY_PAYMENT, 5);

        // Real token moved: DataHub got 5 x 0.10 = 0.50 tUSD8.
        assertEq(ITUSD8(TUSD8).balanceOf(DATAHUB), datahubBefore + 500_000);
        assertEq(ITUSD8(TUSD8).balanceOf(agent), agentBefore - 500_000);

        // Gali: the room is dug, cap rises 0.10 -> 1.00, median price 0.10.
        (Nest.Chamber memory c, uint256 strength) = nest.chamberOf(TASK_PRICE);
        assertEq(uint256(c.state), uint256(Nest.State.Dug));
        assertEq(c.preferredMerchant, DATAHUB);
        assertEq(c.cap, 1_000_000);
        assertEq(c.dailyCap, 5_000_000);
        assertEq(c.priceMedian, NURSERY_PAYMENT);
        assertEq(strength, 5);
        assertEq(trail.trailPrice(TASK_PRICE), NURSERY_PAYMENT);

        // Runtuh: 14 days pass with no new proven use — strength 5 -> 1,
        // below the collapse threshold 2. Anyone may trigger the collapse.
        vm.warp(block.timestamp + 14 days);
        assertEq(trail.effectiveStrength(TASK_PRICE, DATAHUB), 1);
        assertTrue(nest.collapseIfWeak(TASK_PRICE));
        (Nest.Chamber memory c2, ) = nest.chamberOf(TASK_PRICE);
        assertEq(uint256(c2.state), uint256(Nest.State.Collapsed));
        (uint256 capAfter, ) = nest.capFor(TASK_PRICE);
        assertEq(capAfter, 100_000); // back to nursery
    }

    function testForkSlashCollapsesInstantly() public {
        _grow(TASK_WEATHER, NURSERY_PAYMENT, 5);
        (Nest.Chamber memory c, ) = nest.chamberOf(TASK_WEATHER);
        assertEq(uint256(c.state), uint256(Nest.State.Dug));
        // A dispute: the queen slashes the trail to zero, the room collapses.
        trail.slashTrail(TASK_WEATHER, DATAHUB);
        assertEq(trail.effectiveStrength(TASK_WEATHER, DATAHUB), 0);
        assertTrue(nest.collapseIfWeak(TASK_WEATHER));
        (Nest.Chamber memory c2, ) = nest.chamberOf(TASK_WEATHER);
        assertEq(uint256(c2.state), uint256(Nest.State.Collapsed));
    }
}
