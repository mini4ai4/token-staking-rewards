// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title StakingRewards
/// @notice Time-based ERC20 staking with a linear reward stream, using the
///         battle-tested "reward-per-token" accumulator pattern (Synthetix-style).
/// @dev    Rewards accrue per staked token per second. The accounting is O(1) per
///         user action — no loops over stakers — so gas stays flat as the pool grows.
///         Security posture: SafeERC20 for non-standard tokens, ReentrancyGuard on all
///         state-changing external calls, checks-effects-interactions ordering, and a
///         reward-rate sanity check to prevent silently under-funded reward periods.
contract StakingRewards is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    // --- Errors (cheaper than require strings, clearer for tooling) ---
    error ZeroAmount();
    error ZeroAddress();
    error RewardPeriodActive();
    error RewardTooHigh();
    error InsufficientBalance();

    // --- Immutable token config ---
    IERC20 public immutable stakingToken;
    IERC20 public immutable rewardsToken;

    // --- Reward stream state ---
    uint256 public periodFinish;          // timestamp when the current reward period ends
    uint256 public rewardRate;            // reward tokens distributed per second
    uint256 public rewardsDuration = 7 days;
    uint256 public lastUpdateTime;        // last time rewardPerToken was updated
    uint256 public rewardPerTokenStored;  // accumulated reward per staked token (scaled 1e18)

    mapping(address => uint256) public userRewardPerTokenPaid;
    mapping(address => uint256) public rewards;

    // --- Balances ---
    uint256 private _totalSupply;
    mapping(address => uint256) private _balances;

    // --- Events ---
    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardPaid(address indexed user, uint256 reward);
    event RewardAdded(uint256 reward, uint256 periodFinish);
    event RewardsDurationUpdated(uint256 newDuration);

    constructor(address _stakingToken, address _rewardsToken, address _owner) Ownable(_owner) {
        if (_stakingToken == address(0) || _rewardsToken == address(0)) revert ZeroAddress();
        stakingToken = IERC20(_stakingToken);
        rewardsToken = IERC20(_rewardsToken);
    }

    // --- Views ---
    function totalSupply() external view returns (uint256) {
        return _totalSupply;
    }

    function balanceOf(address account) external view returns (uint256) {
        return _balances[account];
    }

    /// @notice Reward end time capped at now, so accrual stops at periodFinish.
    function lastTimeRewardApplicable() public view returns (uint256) {
        return block.timestamp < periodFinish ? block.timestamp : periodFinish;
    }

    /// @notice Global accumulated reward per staked token (scaled by 1e18).
    function rewardPerToken() public view returns (uint256) {
        if (_totalSupply == 0) {
            return rewardPerTokenStored;
        }
        return rewardPerTokenStored
            + ((lastTimeRewardApplicable() - lastUpdateTime) * rewardRate * 1e18) / _totalSupply;
    }

    /// @notice Rewards earned by `account` but not yet claimed.
    function earned(address account) public view returns (uint256) {
        return (_balances[account] * (rewardPerToken() - userRewardPerTokenPaid[account])) / 1e18
            + rewards[account];
    }

    // --- Mutations ---

    /// @notice Stake `amount` of the staking token. Requires prior approval.
    function stake(uint256 amount) external nonReentrant updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        _totalSupply += amount;
        _balances[msg.sender] += amount;
        // interactions last — token pull after state is updated
        stakingToken.safeTransferFrom(msg.sender, address(this), amount);
        emit Staked(msg.sender, amount);
    }

    /// @notice Withdraw `amount` of previously staked tokens.
    function withdraw(uint256 amount) public nonReentrant updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        if (_balances[msg.sender] < amount) revert InsufficientBalance();
        _totalSupply -= amount;
        _balances[msg.sender] -= amount;
        stakingToken.safeTransfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount);
    }

    /// @notice Claim accrued rewards.
    function getReward() public nonReentrant updateReward(msg.sender) {
        uint256 reward = rewards[msg.sender];
        if (reward > 0) {
            rewards[msg.sender] = 0;
            rewardsToken.safeTransfer(msg.sender, reward);
            emit RewardPaid(msg.sender, reward);
        }
    }

    /// @notice Withdraw everything and claim rewards in one call.
    function exit() external {
        withdraw(_balances[msg.sender]);
        getReward();
    }

    // --- Admin: fund the reward stream ---

    /// @notice Start/extend a reward period funded with `reward` tokens.
    /// @dev    Reward tokens must be transferred to this contract before/at funding.
    ///         The rate-vs-balance check prevents configuring a stream the contract
    ///         cannot actually pay out (a common real-world footgun).
    function notifyRewardAmount(uint256 reward) external onlyOwner updateReward(address(0)) {
        if (block.timestamp >= periodFinish) {
            rewardRate = reward / rewardsDuration;
        } else {
            uint256 remaining = periodFinish - block.timestamp;
            uint256 leftover = remaining * rewardRate;
            rewardRate = (reward + leftover) / rewardsDuration;
        }

        uint256 balance = rewardsToken.balanceOf(address(this));
        if (rewardRate > balance / rewardsDuration) revert RewardTooHigh();

        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + rewardsDuration;
        emit RewardAdded(reward, periodFinish);
    }

    /// @notice Update reward duration. Only allowed when no period is active.
    function setRewardsDuration(uint256 _duration) external onlyOwner {
        if (block.timestamp <= periodFinish) revert RewardPeriodActive();
        if (_duration == 0) revert ZeroAmount();
        rewardsDuration = _duration;
        emit RewardsDurationUpdated(_duration);
    }

    // --- Modifier: settle rewards before any balance change ---
    modifier updateReward(address account) {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();
        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }
        _;
    }
}
