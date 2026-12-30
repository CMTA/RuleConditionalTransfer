# RuleConditionalTransfer v0.3.0 - Code quality review

| | |
|---|---|
| Scope | `src/` (6 files), tests, documentation and build files. The changes since v0.2.0 (locked approval) were examined in detail, and each check was run on the whole project |
| Starting point | commit `d5a5468`, branch `v0.3.0` |
| Compiler | solc 0.8.39, EVM version *osaka*, optimizer with 200 runs, without `via_ir` |
| Date | 2026-12-30 |
| Mode | Fixes applied when they were certain, the others decided by the maintainer. Questions at the end: on (same choices as for v0.2.0) |
| Author | Produced with Claude Code |

This is a code quality review, **not a security audit**. Nothing found here is a vulnerability: only the rule operator, who is trusted, can call the functions concerned by U-1.

The [review of v0.2.0](../v0.2.0/CLAUDE_ANALYSIS.md) is still valid for the points left as is there: C-1, D-1, F-2, I-1, J-1. They are not repeated here.

## Summary

| ID | Finding | Outcome |
|---|---|---|
| G-1 | The gas figures of the comparison were measured with v0.2.0 | ⬜ Left as is, the difference is below 1% |
| H-1 | A deadline very far in the future is accepted | ⬜ Left as is |
| K-1 | A test accepts any error | ✅ Fixed |
| K-2 | Locked approval of a mint, and of the same request twice in a batch, not tested | ✅ Tests added |
| N-1 | RuleEngine is a release candidate | ⬜ Kept, required by the other versions |
| N-2 | Solidity 0.9.0 is available | ⬜ Kept, 0.9.0 can not be used yet |
| G-2 | The documentation of the new function promised too much | ✅ Fixed |
| U-1 | No safe function to change the deadline of a locked approval | ✅ Added, `changeLockDeadline` |

8 findings: 4 fixed, 4 left as is. Checks A, B, C, D, E, F, I, J, L and M gave no new finding.

## Outstanding

Nothing is waiting for a decision. To do later: update RuleEngine when v3.0.0 is released (N-1).

## A. Loops

The new batch function uses `++i` and an array in `calldata`. The operator is checked once for the whole batch. The deadline is checked for each request, because the check is in the internal function which writes it: no other function writes the deadline of a lock. Nothing found.

## B. Storage

`maxTime` and `status` share one slot. The event `transferLocked` uses the parameters in memory instead of reading the request again. A first version of U-1 read it from the storage: 6,567 gas more for a second lock of the same request. This version was not kept.

## C. Events

`transferLocked` is emitted in one place, with the deadline. Nothing found.

## D. Duplication

`block.timestamp <= request.maxTime` is in `_isApproved` and `_isLocked`. The two functions answer different questions (can the transfer be made, can the holder change the request): nothing to share.

## E. `virtual`

The 77 functions of `src/` are `virtual`. Nothing found.

## F. Standards

No interface and no standard function changed since v0.2.0, so the table of the previous review is still valid. `LOCKED` is added at the end of the enum: the other values are the same. A contract compiled with the enum of v0.2.0 can not decode a request which is `LOCKED`, and must be compiled again.

No standard describes a transfer approval which the holder can not cancel. The approval of ERC-20 and `permit` of ERC-2612 are given by the holder, which is the opposite. The custom code is justified.

## G. Documentation

- The statements on the locked approval, in the two READMEs, the comparison and the NatSpec, were compared with the code. No contradiction found.
- 69 NatSpec blocks: median of 4 lines, 90th percentile of 8, maximum of 14.
- `src/` contains no reference to the documentation, the tests or a report.

### G-1. Gas figures of the comparison

`comparison-RuleConditionalTransferLight.md` says that its gas figures come from v0.2.0. Both versions were measured with the same test, one transaction for each call:

| Call | v0.2.0 | v0.3.0 | Difference |
|---|---:|---:|---:|
| Request by the holder, first time | 185,675 | 186,035 | +360 |
| Approval of this request | 53,136 | 53,080 | -56 |
| Consumption of the approval | 45,672 | 45,717 | +45 |
| Approval without a request, first time | 193,343 | 193,730 | +387 |
| Same approval after its execution | 48,212 | 48,599 | +387 |
| Locked approval, first time | - | 189,249 | |
| Locked approval, after its execution | - | 38,118 | |
| Change of the deadline (U-1) | - | 45,852 | |

The figures of the comparison differ slightly from these ones, because the test is not the same. They are presented as orders of magnitude, with their version. Left as is.

### G-2. Promise of `changeLockDeadline`

The first text of U-1 said that the function can not authorize a second transfer. This is wrong if the operation did not call the rule: after a `forcedTransfer` or a `forcedBurn` of a CMTAT, the approval is still `LOCKED`, and extending it keeps the approval of another transfer.

The NatSpec, the README and the changelog now say that the function reverts if a transfer has used the approval, and to reset the request after such an operation. `testForcedTransferOfTheCMTATDoesNotUseALock` shows this behavior.

## H. Unexpected behavior

A locked approval replaces a refusal, the balance is not protected, and the options do not apply to the lock: all three are intended, documented and tested.

### H-1. Deadline very far in the future

`type(uint64).max` is refused, because the holder could never use the request again without the operator. A deadline one second earlier is accepted, and so is a deadline given in milliseconds by mistake. A maximum duration would prevent it.

Left as is. The operator can correct the deadline or reset the request at any time. A lock does not give them more power than a refusal, which has no end either. The right maximum depends on the issuer: a contract which inherits the rule can override `_setLocked`, the only function which writes the deadline of a lock. This was tested in check J. The documentation says that the deadline is in seconds.

## I. Interfaces

The locked approval calls no other contract. Nothing found.

## J. Modularity

Two contracts were compiled in a temporary copy:

1. the complete rule with `AccessManaged` from OpenZeppelin instead of roles, and a maximum duration of 30 days for a lock;
2. `RuleConditionalTransferOperator` alone.

Both compile. The first one only needs the usual overrides of `Context`, and its maximum applies to a new lock and to a change of deadline.

## K. Tests

Start: 306 tests, 92 with the real ERC-3643 tokens and 2 with Hardhat. End: 331, 92 and 2. All pass.

Ten of the new tests apply each action to each state of a request, with the effect of time (100 cases). The same table is in the documentation of the rule. Nine errors introduced on purpose in the transitions are all detected by these tests.

The invariant test also covers partial approvals and the changes of `setTimeLimit` and `setAutomaticApproval` while requests are waiting. Eleven errors introduced on purpose in these paths are all detected, with three different seeds.

| Contract | Lines | Branches | Functions |
|---|---:|---:|---:|
| `RuleConditionalTransfer` | 81.82% (9/11) | - | 85.71% (6/7) |
| `RuleConditionalTransferOwnable2Step` | 81.82% (9/11) | - | 85.71% (6/7) |
| `RuleConditionalTransferBase` | 98.46% (128/130) | 100% (40/40) | 96.88% (31/32) |
| `RuleConditionalTransferOperator` | 100% (145/145) | 100% (50/50) | 100% (34/34) |
| `VersionModule` | 100% (2/2) | - | 100% (1/1) |

The six lines not covered are the `_msgData` functions, required by the compiler and never called: acceptable.

**Errors introduced on purpose.** 20 errors were introduced one by one, with a complete compilation each time: 15 in the code of the locked approval at the starting point (deadline, status, operator check, protection from the holder, batch), then 5 in the code of U-1. All are detected, and so is the control, an error known to be detected.

| Edge cases of the locked approval | State |
|---|---|
| Zero amount, invalid deadlines, exact deadline, one second later | Tested, also with fuzzing |
| Lock from each status, option changed during a lock | Tested |
| Transfer, `transferFrom`, burn, forced transfer (ERC-3643) | Tested |
| Mint, same request twice in a batch, invalid element in a batch | Added (K-2) |
| Forced transfer of a CMTAT, which does not use the lock | Added (G-2) |
| Forwarder, other account, attacker, two versions of the contract | Tested |
| Comparison with a model | Invariant tests, with locks and exact deadlines |

### K-1. Any error accepted

`testReplaceTheRuleEngine` (`TREXv5.t.sol`) used `vm.expectRevert()` without an error, so it would also pass if the transfer failed for another reason. It now expects `TokenBinding_UnauthorizedCaller`, the error of a RuleEngine which is not bound to the token. The other tests already name the error.

### K-2. Edge cases added

- `testLockAllowsOnlyOneMint`
- `testCanLockTheSameRequestTwiceInABatch`: only one transfer is authorized.
- `testInvalidElementCancelsTheWholeBatch`

### K-3. Formal verification

Added after this review, without a change of the contracts: 101 of the 102 properties, 51 for each version of the rule, are proved with Halmos. The proof of the last one has not finished. 37 errors introduced on purpose are all detected. No bug was found. The properties, the assumptions and the limits are in [Formal verification](../../../../formal-verification.md).

## L. Braces

Nothing found in `src/` and `test/`.

## M. Guards

All the guards use `require(condition, CustomError(...))`. The argument `request.id` of `RequestLocked` is read from the storage even if the check passes. An `if` with `revert` would avoid it, but would be the only one in the project. Left as is: the holder's functions and the approval read the same request anyway.

## N. Versions of the dependencies and of the compiler

Tags read again on GitHub on 2026-12-30, without the release candidates.

| Dependency | Version used | Latest stable version | Result |
|---|---|---|---|
| [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts/releases) and [Upgradeable](https://github.com/OpenZeppelin/openzeppelin-contracts-upgradeable/releases) | v5.7.0 (`cab19933`, `14f52c54`) | v5.7.0, 2026-07-29 | Up to date, same version. v5.8.0 is a release candidate |
| [CMTAT](https://github.com/CMTA/CMTAT/releases) | v3.3.0 (`08b4fd02`), and v3.0.0 (`69eecc97`) for the compatibility tests | v3.3.0, 2026-11-04 | Up to date |
| [RuleEngine](https://github.com/CMTA/RuleEngine/releases) | v3.0.0-rc7 (`b41b9b69`), 2026-10-16 | v2.1.0, 2025-07-04 | Keep, see N-1 |
| [Rules](https://github.com/CMTA/Rules/releases) | v0.7.0 (`492f7a5a`) | v0.7.0, 2026-10-28 | Up to date |
| [forge-std](https://github.com/foundry-rs/forge-std/releases) (tests) | v1.18.0 (`429be6ed`) | v1.18.0, 2026-12-11 | Up to date |
| [ERC-3643](https://github.com/ERC-3643/ERC-3643/tags) (tests) | 4.2.0-beta1 (`a7087583`) | 4.1.3 | Keep: version tested by RuleEngine and Rules, and it uses OpenZeppelin 5 |
| [T-REX](https://github.com/T-REX-Network/T-REX/releases) (tests) | 5.0.2 (`f86b7e68`) | 5.0.2, 2026-12-08 | Up to date |
| [Hardhat](https://github.com/NomicFoundation/hardhat/releases) (tool) | 2.30.0 | 3.25.0 | Keep: only used to check the compilation, version 3 needs a new configuration |
| [solc](https://github.com/argotorg/solidity/releases), in `foundry.toml` and `hardhat.config.js` | 0.8.39, 2026-11-19, EVM version *osaka* in both. 0.8.30 and *prague* for the tests with ERC-3643 tokens, which require this version | 0.9.0, 2026-12-08. Usable here: 0.8.39 | Keep, see N-2 |

The latest [security advisory of OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts/security/advisories) is still GHSA-9rcw-c2f9-2j55 of 2025-07-17 (accessed 2026-12-30), older than v5.7.0.

### N-1. RuleEngine

The latest stable version has the interface of RuleEngine v2, which is not compatible with CMTAT v3.3.0 and Rules v0.7.0. Update it when v3.0.0 is released.

### N-2. Solidity

The contracts and the libraries use `^0.8.x`, which excludes 0.9.0. Version 0.8.39 is the latest possible.

## U. User experience

| ID | Who | Step | Today | Proposed addition | Result |
|---|---|---|---|---|---|
| U-1 | Operator | Change the deadline of a locked approval | Reset, search for an event, then lock again | `changeLockDeadline(requestId, deadline)` | ✅ Added, `changeLockDeadline` |

### U-1. Change the deadline of a locked approval

1. **When:** a forced transfer or a burn takes longer than planned, or the operator wants to release the holder earlier.
2. **Before:** the natural call, a new `createTransferRequestWithLockedApproval`, authorizes a second transfer if the first one was made just before (`testNewLockAfterTheExecutionAllowsASecondTransfer`). The documentation asked instead to reset the request, wait, search for the event `transferProcessed`, then create the lock again. Between the reset and the new lock, the holder was free.
3. **Change** (implemented, in `RuleConditionalTransferOperator.sol`):

```solidity
function changeLockDeadline(uint256 requestId_, uint64 deadline) public virtual onlyRuleOperator {
    _checkRequestId(requestId_);
    bytes32 key = IdToKey[requestId_];
    require(transferRequests[key].status == STATUS.LOCKED, RuleConditionalTransfer_Wrong_Status());
    _setLocked(key, transferRequests[key].keyElement, deadline);
}
```

   `_setLocked` contains the deadline check, the two writes and the event, moved from `_createTransferRequestWithLockedApproval`, which calls it too.

4. **How to use it:** one call. It reverts with `Wrong_Status` if the transfer has been made, or if the holder has cancelled or replaced the request after the deadline.
5. **Limits:** if another operator has locked the same request again after its execution, the call changes this new lock. A lock whose deadline has passed can be extended, as long as the holder has not changed it. An operation which did not call the rule is not detected (G-2). For a new lock with both a value of zero and an invalid deadline, the error is now the one of the value. No change of the storage layout.
6. **Cost:** 300 bytes (15,281 and 14,363, limit 24,576). 45,852 gas for the call. A locked approval costs 191 gas more.
7. **Tests:** new deadline later, earlier and after the end; refused after the transfer and for each other status, for an invalid deadline or id, and for another caller. The holder is blocked until the new deadline. The function is also in the invariant tests.
8. **Decision:** added on 2026-12-30, chosen by the maintainer. v0.3.0 is not released, so no deployed contract is concerned.

The change was also reviewed by a separate agent specialized in the security of smart contracts: no change of the code requested, G-2 and four of the tests come from this review.

## Review completeness

- [x] Mode and question mode: same choices as for v0.2.0
- [x] Conventions read: `CONTRIBUTING.md`; the project has no agent guide
- [x] Starting point: compilation, 306 + 92 + 2 tests pass
- [x] A, C, D, E, I, L, M: searches done
- [x] B: measured
- [x] F.1: no standard function changed since the comparison with the texts made for v0.2.0; not repeated. F.2: no standard for the locked approval
- [x] G: documentation compared, NatSpec measured, references searched
- [x] H: locked approval examined
- [x] J: two contracts compiled, then removed
- [x] K.1: errors introduced on purpose, with a control. K.2: coverage measured. K.3: edge cases examined
- [x] N: tags and advisories read on GitHub
- [x] U: gap described, code compiled, size and gas measured
- [x] Fixes tested, then all the tests, Slither, Aderyn, the coverage and the diagrams run again
- [x] Question asked at the end: U-1, added
