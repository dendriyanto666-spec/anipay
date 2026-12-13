// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Trail} from "../src/Trail.sol";
import {Nest} from "../src/Nest.sol";

/// @notice Deploys the weapon (Trail + Nest) and wires them together.
///         Env: ANIPAY (default: the live anipay contract on Aevum testnet).
///         Run: forge script script/DeployTrailNest.s.sol --rpc-url <rpc>
///              --broadcast --legacy
///         Deployer becomes the queen (owner) of both contracts.
contract DeployTrailNest is Script {
    function run() external {
        address anipayAddr = vm.envOr(
            "ANIPAY", address(0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C)
        );
        vm.startBroadcast();
        Trail trail = new Trail(anipayAddr);
        Nest nest = new Nest(address(trail));
        trail.setNest(address(nest));
        vm.stopBroadcast();

        console.log("Trail:", address(trail));
        console.log("Nest:", address(nest));
        console.log("anipay:", anipayAddr);
        console.log("owner (queen):", msg.sender);
    }
}
