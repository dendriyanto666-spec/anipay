// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {anipay} from "../src/anipay.sol";
import {MockUSD8} from "../src/mocks/MockUSD8.sol";

/// @notice Unit tests for anipay against the local MockUSD8 (same EIP-712 domain
///         "tUSD8" v2 and EIP-3009 functions as the real tUSD8 on Aevum testnet).
contract anipayTest is Test {
    MockUSD8 internal token;
    anipay internal pay;

    address internal owner = address(this);
    uint256 internal agentKey = 0xA11CE;
    address internal agent;
    address internal merchant = address(0xD474A); // DataHub mock merchant
    address internal stranger = address(0xBEEF);

    bytes32 internal constant ORDER_1 = keccak256("order-1");
    bytes32 internal constant ORDER_2 = keccak256("order-2");

    uint256 internal constant PER_PAYMENT_CAP = 1_000_000; // 1 tUSD8
    uint256 internal constant DAILY_CAP = 5_000_000; // 5 tUSD8
    uint256 internal constant PRICE = 500_000; // 0.50 tUSD8

    function setUp() public {
        agent = vm.addr(agentKey);
        token = new MockUSD8();
        pay = new anipay(token);
        token.mint(agent, 5_000_000); // 5 tUSD8, like the faucet
        pay.setPolicy(agent, PER_PAYMENT_CAP, DAILY_CAP, 0); // no expiry
        pay.setMerchantAllowed(agent, merchant, true);
    }

    // ---- helpers ----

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

    // ---- happy paths ----

    function testPayApprove() public {
        vm.prank(agent);
        token.approve(address(pay), PRICE);
        vm.prank(agent);
        pay.pay(ORDER_1, merchant, PRICE);
        assertEq(token.balanceOf(merchant), PRICE);
        assertEq(pay.spentToday(agent), PRICE);
        assertTrue(pay.isPaid(ORDER_1, agent));
        assertEq(pay.paymentOf(ORDER_1).amount, PRICE);
    }

    function testPayWithAuthorization() public {
        // Note: MockUSD8 requires block.timestamp > validAfter (strict), while the
        // real tUSD8 accepts validAfter == now. validAfter = now - 1 here.
        uint256 validAfter = block.timestamp - 1;
        uint256 validBefore = validAfter + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _auth(ORDER_1, PRICE, validAfter, validBefore);
        pay.payWithAuthorization(ORDER_1, agent, merchant, PRICE, validAfter, validBefore, v, r, s);
        assertEq(token.balanceOf(merchant), PRICE);
        assertEq(token.balanceOf(agent), 5_000_000 - PRICE);
        assertTrue(pay.isPaid(ORDER_1, agent));
    }

    // ---- the kit's isPaid hole is closed ----

    function testDustPaymentDoesNotMarkOthersOrderPaid() public {
        // A stranger pays order ORDER_1 with dust (0.000001 tUSD8 = 1 raw unit).
        token.mint(stranger, 1);
        pay.setPolicy(stranger, PER_PAYMENT_CAP, DAILY_CAP, 0);
        pay.setMerchantAllowed(stranger, merchant, true);
        vm.prank(stranger);
        token.approve(address(pay), 1);
        vm.prank(stranger);
        pay.pay(ORDER_1, merchant, 1);
        // The agent can still pay the SAME order id — the stranger's dust payment
        // marked only the stranger's own (payer, orderId) key as paid.
        assertFalse(pay.isPaid(ORDER_1, agent));
        vm.prank(agent);
        token.approve(address(pay), PRICE);
        vm.prank(agent);
        pay.pay(ORDER_1, merchant, PRICE);
        assertTrue(pay.isPaid(ORDER_1, agent));
    }

    function testDoublePaySamePayerReverts() public {
        vm.prank(agent);
        token.approve(address(pay), PRICE * 2);
        vm.prank(agent);
        pay.pay(ORDER_1, merchant, PRICE);
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(anipay.AlreadyPaid.selector, ORDER_1, agent));
        pay.pay(ORDER_1, merchant, PRICE);
    }

    // ---- policy enforcement (negative demos) ----

    function testOverCapRejected() public {
        uint256 over = 2_000_000; // 2 tUSD8 > 1 tUSD8 cap
        vm.prank(agent);
        token.approve(address(pay), over);
        vm.prank(agent);
        vm.expectRevert(
            abi.encodeWithSelector(anipay.ExceedsPerPaymentCap.selector, over, PER_PAYMENT_CAP)
        );
        pay.pay(ORDER_1, merchant, over);
    }

    function testOverCapGaslessRejected() public {
        uint256 over = 2_000_000;
        uint256 validAfter = block.timestamp;
        uint256 validBefore = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _auth(ORDER_1, over, validAfter, validBefore);
        vm.expectRevert(
            abi.encodeWithSelector(anipay.ExceedsPerPaymentCap.selector, over, PER_PAYMENT_CAP)
        );
        pay.payWithAuthorization(ORDER_1, agent, merchant, over, validAfter, validBefore, v, r, s);
    }

    function testNonAllowlistedMerchantRejected() public {
        address other = address(0xBAD);
        vm.prank(agent);
        token.approve(address(pay), PRICE);
        vm.prank(agent);
        vm.expectRevert(
            abi.encodeWithSelector(anipay.MerchantNotAllowed.selector, agent, other)
        );
        pay.pay(ORDER_1, other, PRICE);
    }

    function testDailyCapEnforced() public {
        pay.setPolicy(agent, PER_PAYMENT_CAP, 1_000_000, 0); // daily cap 1 tUSD8
        vm.prank(agent);
        token.approve(address(pay), PRICE * 3);
        vm.prank(agent);
        pay.pay(ORDER_1, merchant, PRICE);
        vm.prank(agent);
        pay.pay(ORDER_2, merchant, PRICE); // total now 1.0 tUSD8 = cap
        vm.prank(agent);
        vm.expectRevert(
            abi.encodeWithSelector(anipay.ExceedsDailyCap.selector, 1_500_000, 1_000_000)
        );
        pay.pay(keccak256("order-3"), merchant, PRICE);
    }

    function testRevokeBlocksNextPayment() public {
        pay.revoke(agent);
        vm.prank(agent);
        token.approve(address(pay), PRICE);
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(anipay.PolicyRevoked.selector, agent));
        pay.pay(ORDER_1, merchant, PRICE);
    }

    function testSetPolicyRestoresAfterRevoke() public {
        pay.revoke(agent);
        pay.setPolicy(agent, PER_PAYMENT_CAP, DAILY_CAP, 0);
        vm.prank(agent);
        token.approve(address(pay), PRICE);
        vm.prank(agent);
        pay.pay(ORDER_1, merchant, PRICE);
        assertTrue(pay.isPaid(ORDER_1, agent));
    }

    function testExpiredPolicyRejected() public {
        pay.setPolicy(agent, PER_PAYMENT_CAP, DAILY_CAP, uint64(block.timestamp + 1 hours));
        vm.warp(block.timestamp + 2 hours);
        vm.prank(agent);
        token.approve(address(pay), PRICE);
        vm.prank(agent);
        vm.expectRevert(
            abi.encodeWithSelector(
                anipay.PolicyExpired.selector, agent, uint64(block.timestamp - 1 hours)
            )
        );
        pay.pay(ORDER_1, merchant, PRICE);
    }

    function testNoPolicyRejected() public {
        address nobody = address(0x1234);
        token.mint(nobody, PRICE);
        vm.prank(nobody);
        token.approve(address(pay), PRICE);
        vm.prank(nobody);
        vm.expectRevert(abi.encodeWithSelector(anipay.NoPolicy.selector, nobody));
        pay.pay(ORDER_1, merchant, PRICE);
    }

    // ---- signature window ----

    function testSignatureWindowOverOneHourRejected() public {
        uint256 validAfter = block.timestamp;
        uint256 validBefore = block.timestamp + 2 hours;
        (uint8 v, bytes32 r, bytes32 s) = _auth(ORDER_1, PRICE, validAfter, validBefore);
        vm.expectRevert(
            abi.encodeWithSelector(anipay.SignatureWindowTooLong.selector, 2 hours)
        );
        pay.payWithAuthorization(ORDER_1, agent, merchant, PRICE, validAfter, validBefore, v, r, s);
    }

    function testExpiredSignatureRejected() public {
        uint256 validAfter = block.timestamp;
        uint256 validBefore = block.timestamp + 30 minutes;
        vm.warp(block.timestamp + 1 hours);
        (uint8 v, bytes32 r, bytes32 s) = _auth(ORDER_1, PRICE, validAfter, validBefore);
        vm.expectRevert(
            abi.encodeWithSelector(anipay.SignatureExpired.selector, validBefore)
        );
        pay.payWithAuthorization(ORDER_1, agent, merchant, PRICE, validAfter, validBefore, v, r, s);
    }

    // ---- access control ----

    function testOnlyOwnerSetsPolicy() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(anipay.NotOwner.selector, stranger));
        pay.setPolicy(agent, PER_PAYMENT_CAP, DAILY_CAP, 0);
    }

    function testOnlyOwnerRevokes() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(anipay.NotOwner.selector, stranger));
        pay.revoke(agent);
    }
}
