# Token Staking Rewards — Solidity Reference Implementation

A production-grade **ERC20 staking rewards** contract with a linear reward stream, written in Solidity and fully tested with Foundry. Built as a reference implementation of the reward accounting pattern used by protocols like Synthetix — the version most audited and battle-tested in DeFi.

> Part of our Web3 portfolio. We build Telegram Mini Apps, token systems, staking/DeFi mechanics and on-chain payments end-to-end. See the [live case study](#case-study) below.

## Why this pattern

Naive staking contracts loop over stakers to distribute rewards — gas grows with the number of users and eventually the contract becomes unusable (a real cause of stuck funds). This implementation uses the **reward-per-token accumulator**: every stake, withdraw, or claim is **O(1)** regardless of how many people are staking.

```
rewardPerToken = stored + (timeElapsed * rewardRate * 1e18) / totalStaked
earned(user)   = balance[user] * (rewardPerToken - paid[user]) / 1e18 + rewards[user]
```

Each user only ever settles the *difference* between the global accumulator and the value they last saw. No loops, flat gas.

## Features

- Linear reward emission over a configurable period (default 7 days), extendable mid-stream
- Stake / withdraw / claim / `exit()` (withdraw + claim in one tx)
- `notifyRewardAmount` funding flow with a **solvency check** — the owner cannot start a reward stream the contract can't actually pay out
- Custom errors, full event coverage, clean NatSpec

## Security considerations

This contract was written with an auditor's checklist in mind:

| Risk | Mitigation |
|------|-----------|
| Reentrancy on token transfers | `ReentrancyGuard` on all state-changing externals + checks-effects-interactions ordering (state updated *before* transfers) |
| Non-standard ERC20s (missing return values, fee-on-transfer surprises) | `SafeERC20` for every transfer |
| Under-funded reward periods | `rewardRate` validated against the contract's actual reward-token balance |
| Reward accounting drift | Global accumulator settled via `updateReward` modifier before *every* balance change |
| Precision loss | Rewards scaled by `1e18`; residual dust stays in the contract, never over-pays |
| Privileged misuse | `Ownable` gating on funding/config; duration only changeable between periods |

**Known trade-offs (documented, not hidden):** integer division means a negligible amount of reward dust can remain unclaimed in the contract — standard for this pattern. Not intended for fee-on-transfer or rebasing staking tokens without adaptation.

## Test coverage

```bash
forge test -vv
```

10 passing tests including a fuzz test:

- Balance/supply accounting on stake
- Single-staker earns the full stream
- Two stakers split rewards proportionally by time-weighted stake
- Reward claim transfers and zeroes accrual
- `exit()` withdraws principal + claims
- Reverts: zero amounts, over-withdraw, over-funded stream, non-owner funding
- Fuzz: withdraw never returns more than deposited

```
Suite result: ok. 10 passed; 0 failed; 0 skipped
```

## Stack

- Solidity `0.8.24`
- [Foundry](https://book.getfoundry.sh/) (forge) for build, test, fuzzing
- OpenZeppelin Contracts v5

## Layout

```
src/StakingRewards.sol   — the contract
test/StakingRewards.t.sol — Foundry test suite
test/MockERC20.sol        — test-only mintable token
script/Deploy.s.sol       — deployment script
```

## <a name="case-study"></a>Case study

We shipped a full multi-chain Web3 product — **LilApe**: play-to-earn mini-games, a jetton (token) on TON, staking and on-chain reward payouts, wrapped in a Telegram Mini App. If you're building token mechanics, a Mini App, or DeFi features and want them done properly and securely, get in touch.

---

*MIT licensed. This repository contains clean reference/demo code only — no production keys, backend, or infrastructure.*
