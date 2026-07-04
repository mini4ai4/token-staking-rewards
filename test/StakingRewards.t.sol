// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StakingRewards} from "../src/StakingRewards.sol";
import {MockERC20} from "./MockERC20.sol";

contract StakingRewardsTest is Test {
    StakingRewards internal staking;
    MockERC20 internal stakeToken;
    MockERC20 internal rewardToken;

    address internal owner = address(0xA11CE);
    address internal alice = address(0xA);
    address internal bob = address(0xB);

    uint256 internal constant REWARD = 700 ether; // over 7 days => 100/day
    uint256 internal constant DURATION = 7 days;

    function setUp() public {
        stakeToken = new MockERC20("Stake", "STK");
        rewardToken = new MockERC20("Reward", "RWD");
        staking = new StakingRewards(address(stakeToken), address(rewardToken), owner);

        // seed users with stake tokens
        stakeToken.mint(alice, 1_000 ether);
        stakeToken.mint(bob, 1_000 ether);

        // fund reward stream
        rewardToken.mint(address(staking), REWARD);
        vm.prank(owner);
        staking.notifyRewardAmount(REWARD);
    }

    function _stake(address who, uint256 amt) internal {
        vm.startPrank(who);
        stakeToken.approve(address(staking), amt);
        staking.stake(amt);
        vm.stopPrank();
    }

    function test_StakeUpdatesBalances() public {
        _stake(alice, 100 ether);
        assertEq(staking.balanceOf(alice), 100 ether);
        assertEq(staking.totalSupply(), 100 ether);
    }

    function test_RevertOnZeroStake() public {
        vm.prank(alice);
        vm.expectRevert(StakingRewards.ZeroAmount.selector);
        staking.stake(0);
    }

    function test_SingleStakerEarnsFullReward() public {
        _stake(alice, 100 ether);
        vm.warp(block.timestamp + DURATION);
        // sole staker for the whole period should earn ~all rewards (minus rounding)
        uint256 earned = staking.earned(alice);
        assertApproxEqRel(earned, REWARD, 1e15); // within 0.1%
    }

    function test_TwoStakersSplitProportionally() public {
        _stake(alice, 100 ether); // alice alone for first half
        vm.warp(block.timestamp + DURATION / 2);
        _stake(bob, 100 ether); // equal stake for second half
        vm.warp(block.timestamp + DURATION / 2);

        uint256 aliceEarned = staking.earned(alice);
        uint256 bobEarned = staking.earned(bob);

        // Alice: full first half + half of second half = 75% ; Bob: 25%
        assertApproxEqRel(aliceEarned, (REWARD * 75) / 100, 1e15);
        assertApproxEqRel(bobEarned, (REWARD * 25) / 100, 1e15);
    }

    function test_GetRewardTransfersTokens() public {
        _stake(alice, 100 ether);
        vm.warp(block.timestamp + DURATION);
        uint256 before = rewardToken.balanceOf(alice);
        vm.prank(alice);
        staking.getReward();
        assertGt(rewardToken.balanceOf(alice) - before, 0);
        assertEq(staking.rewards(alice), 0);
    }

    function test_ExitWithdrawsAndClaims() public {
        _stake(alice, 100 ether);
        vm.warp(block.timestamp + DURATION);
        vm.prank(alice);
        staking.exit();
        assertEq(staking.balanceOf(alice), 0);
        assertEq(stakeToken.balanceOf(alice), 1_000 ether);
        assertGt(rewardToken.balanceOf(alice), 0);
    }

    function test_CannotWithdrawMoreThanStaked() public {
        _stake(alice, 100 ether);
        vm.prank(alice);
        vm.expectRevert(StakingRewards.InsufficientBalance.selector);
        staking.withdraw(101 ether);
    }

    function test_NotifyRewardTooHighReverts() public {
        // owner tries to configure a stream larger than the contract's reward balance
        vm.prank(owner);
        vm.expectRevert(StakingRewards.RewardTooHigh.selector);
        staking.notifyRewardAmount(REWARD * 1000);
    }

    function test_OnlyOwnerCanNotify() public {
        vm.prank(alice);
        vm.expectRevert();
        staking.notifyRewardAmount(REWARD);
    }

    function testFuzz_StakeWithdrawNeverExceedsDeposit(uint256 amount) public {
        amount = bound(amount, 1, 1_000 ether);
        _stake(alice, amount);
        vm.prank(alice);
        staking.withdraw(amount);
        assertEq(staking.balanceOf(alice), 0);
        assertEq(stakeToken.balanceOf(alice), 1_000 ether);
    }
}
