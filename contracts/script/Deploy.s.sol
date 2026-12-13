// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {anipay} from "../src/anipay.sol";
import {MockUSD8} from "../src/mocks/MockUSD8.sol";

/// @notice Deploys anipay.
///   - Aevum testnet (44005): uses the real tUSD8.
///   - anvil (31337) only: deploys MockUSD8 first and mints 1,000 to the deployer.
///   Env (optional): AGENT (default: deployer), MERCHANT (default: deployer),
///   PER_PAYMENT_CAP (default 1_000_000 = 1 tUSD8), DAILY_CAP (default 5_000_000),
///   POLICY_EXPIRY (unix seconds, default 0 = never).
contract Deploy is Script {
    address constant AEVUM_TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    uint256 constant ANVIL_CHAIN = 31337;

    function run() external returns (anipay pay, address token) {
        vm.startBroadcast();
        (, address deployer,) = vm.readCallers();
        address agent = vm.envOr("AGENT", deployer);
        address merchant = vm.envOr("MERCHANT", deployer);
        uint256 perPaymentCap = vm.envOr("PER_PAYMENT_CAP", uint256(1_000_000));
        uint256 dailyCap = vm.envOr("DAILY_CAP", uint256(5_000_000));
        uint64 expiry = uint64(vm.envOr("POLICY_EXPIRY", uint256(0)));

        if (AEVUM_TUSD8.code.length > 0) {
            token = AEVUM_TUSD8;
        } else {
            require(block.chainid == ANVIL_CHAIN, "tUSD8 not found. Aevum testnet is 44005.");
            MockUSD8 mock = new MockUSD8();
            mock.mint(deployer, 1_000e6);
            token = address(mock);
        }

        pay = new anipay(IERC20(token));
        pay.setPolicy(agent, perPaymentCap, dailyCap, expiry);
        pay.setMerchantAllowed(agent, merchant, true);
        vm.stopBroadcast();

        console.log("chainId  ", block.chainid);
        console.log("token    ", token);
        console.log("anipay   ", address(pay));
        console.log("owner    ", deployer);
        console.log("agent    ", agent);
        console.log("merchant ", merchant);
        console.log("perPayCap", perPaymentCap);
        console.log("dailyCap ", dailyCap);
        console.log("expiry   ", expiry);
    }
}
