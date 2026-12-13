// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {anipay} from "../../src/anipay.sol";

interface ITUSD8 {
    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function balanceOf(address account) external view returns (uint256);
    function decimals() external view returns (uint8);
}

/// @notice Fork tests for anipay against the REAL tUSD8 on a local fork of
///         Aevum testnet (anvil --fork-url https://rpc-test.qday.info,
///         chain 440050). Run: forge test --match-path 'test/fork/*'
///         --fork-url http://127.0.0.1:8555 -vv
contract anipayForkTest is Test {
    address internal constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    anipay internal pay;

    uint256 internal agentKey = 0xA11CE;
    address internal agent;
    address internal merchant = address(0xD474A); // DataHub mock merchant

    uint256 internal constant PRICE = 500_000; // 0.50 tUSD8

    function setUp() public {
        require(block.chainid == 440050, "run on the Aevum fork (chain 440050)");
        agent = vm.addr(agentKey);
        pay = new anipay(IERC20(TUSD8));
        // Fund the agent like the faucet did: 5 tUSD8.
        deal(TUSD8, agent, 5_000_000);
        pay.setPolicy(agent, 1_000_000, 5_000_000, 0);
        pay.setMerchantAllowed(agent, merchant, true);
    }

    function testForkRealTokenGaslessPayment() public {
        assertEq(ITUSD8(TUSD8).decimals(), 6);
        // Real FiatTokenV2 requires block.timestamp > validAfter (strict).
        uint256 validAfter = block.timestamp - 1;
        uint256 validBefore = validAfter + 1 hours;
        bytes32 nonce = pay.authorizationNonce(keccak256("order-fork-1"));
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
                        PRICE,
                        validAfter,
                        validBefore,
                        nonce
                    )
                )
            )
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(agentKey, digest);
        // Anyone (the relayer) can submit.
        pay.payWithAuthorization(
            keccak256("order-fork-1"), agent, merchant, PRICE, validAfter, validBefore, v, r, s
        );
        assertEq(ITUSD8(TUSD8).balanceOf(merchant), PRICE);
        assertEq(ITUSD8(TUSD8).balanceOf(agent), 5_000_000 - PRICE);
        assertTrue(pay.isPaid(keccak256("order-fork-1"), agent));
        assertEq(pay.spentToday(agent), PRICE);
    }

    function testForkOverCapRejectedBeforeTokenCall() public {
        uint256 over = 2_000_000;
        uint256 validAfter = block.timestamp - 1;
        uint256 validBefore = validAfter + 1 hours;
        bytes32 nonce = pay.authorizationNonce(keccak256("order-fork-2"));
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
                        over,
                        validAfter,
                        validBefore,
                        nonce
                    )
                )
            )
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(agentKey, digest);
        vm.expectRevert(
            abi.encodeWithSelector(anipay.ExceedsPerPaymentCap.selector, over, 1_000_000)
        );
        pay.payWithAuthorization(
            keccak256("order-fork-2"), agent, merchant, over, validAfter, validBefore, v, r, s
        );
        assertEq(ITUSD8(TUSD8).balanceOf(merchant), 0);
    }
}
