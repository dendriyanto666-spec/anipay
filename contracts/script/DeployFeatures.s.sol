// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Trail} from "../src/Trail.sol";
import {Escrow, INestView} from "../src/Escrow.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {ApprovalQueue} from "../src/ApprovalQueue.sol";
import {PauseGuard} from "../src/PauseGuard.sol";
import {Subscription} from "../src/Subscription.sol";

/// @notice Deploys the supporter features (6, 1, 2, 3, 4, 5 — 8 is
///         dashboard-only) and wires them into the live core + weapon.
///         Env: TUSD8, TRAIL, NEST, RELAYER, AGENT, MERCHANT (defaults: the
///         live Aevum testnet addresses).
///         Run: forge script script/DeployFeatures.s.sol --rpc-url
///              https://rpc-test.qday.info --broadcast --legacy
///              --private-key $(cat ~/workspace/agent_wallet/evm_testnet_private.key)
///         Deployer (the agent) becomes the queen/owner of every contract.
contract DeployFeatures is Script {
    function run() external {
        address tusd8 = vm.envOr("TUSD8", address(0x456569838f1d43009A91ebA4263147Afd7233483));
        address trailAddr = vm.envOr("TRAIL", address(0xf8f8eE7Fbf81D21952660D8b118754Cc629c2d38));
        address nestAddr = vm.envOr("NEST", address(0x0e531663CC2C5A121f6e7793402A646c7b321354));
        address relayerWallet = vm.envOr("RELAYER", address(0x4183A345392DfC11a904e0A0921ccA36b9bd3AA6));
        address agent = vm.envOr("AGENT", address(0xBC49bB357eC028Ad195821627b2f4c4eF92ac984));
        address merchant = vm.envOr("MERCHANT", address(0xf1f46bA25BF229381E3Aeef8751c9c20bd208646));

        vm.startBroadcast();

        Escrow escrow = new Escrow(IERC20(tusd8), Trail(trailAddr), INestView(nestAddr));
        PayeeRegistry registry = new PayeeRegistry();
        ApprovalQueue queue = new ApprovalQueue(500_000); // 0.50 tUSD8 threshold
        PauseGuard guard = new PauseGuard();
        Subscription subs = new Subscription();

        // ---- wiring ----
        Trail(trailAddr).setEscrow(address(escrow));
        queue.setRelayer(relayerWallet);
        guard.setRelayer(relayerWallet);
        subs.setRelayer(relayerWallet);
        // DataHub already has payment history on anipay — seed it as seen so
        // the approval queue does not treat the next routine payment as new.
        queue.seedSeen(agent, merchant);
        // Seed the known merchant in the registry (queen-seeded, then verified).
        registry.registerFor(merchant, "DataHub", "data-api", "https://datahub.example");
        registry.verify(merchant, true);

        vm.stopBroadcast();

        console.log("Escrow:", address(escrow));
        console.log("PayeeRegistry:", address(registry));
        console.log("ApprovalQueue:", address(queue));
        console.log("PauseGuard:", address(guard));
        console.log("Subscription:", address(subs));
        console.log("Trail:", trailAddr);
        console.log("Nest:", nestAddr);
        console.log("owner (queen):", msg.sender);
    }
}
