// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {StakingRewards} from "../src/StakingRewards.sol";

/// @notice Deploy StakingRewards. Set STAKING_TOKEN, REWARDS_TOKEN, OWNER env vars.
/// Usage: forge script script/Deploy.s.sol --rpc-url $RPC --broadcast
contract Deploy is Script {
    function run() external returns (StakingRewards staking) {
        address stakingToken = vm.envAddress("STAKING_TOKEN");
        address rewardsToken = vm.envAddress("REWARDS_TOKEN");
        address owner = vm.envAddress("OWNER");

        vm.startBroadcast();
        staking = new StakingRewards(stakingToken, rewardsToken, owner);
        vm.stopBroadcast();

        console2.log("StakingRewards deployed at:", address(staking));
    }
}
