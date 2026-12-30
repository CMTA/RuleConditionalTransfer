# RuleConditionalTransfer v0.2.0 - Code quality review

| | |
|---|---|
| Scope | `src/` (5 files), tests, documentation and build files |
| Starting point | commit `83d9249`, branch `dev` |
| Compiler | solc 0.8.39, EVM version *osaka*, optimizer with 200 runs, without `via_ir` |
| Date | 2026-12-29 |
| Mode | Fixes applied when they were certain, the others decided by the maintainer. Questions at the end: on |
| Author | Produced with Claude Code |

This is a code quality review, **not a security audit**. Nothing found here is a vulnerability.

Line numbers refer to the code after the changes of this review.

## Summary

| ID | Finding | Outcome |
|---|---|---|
| A-1 | Two batch functions check the operator again for each request | ✅ Fixed |
| B-1 | The dates and the status of a request use three storage slots | ✅ Fixed, chosen by the maintainer |
| C-1 | The events of the options are emitted in two places | ⬜ Left as is |
| D-1 | Same three functions in the two deployable contracts | ⬜ Left as is, required by the compiler |
| F-1 | Difference with ERC-3643 for mint and burn not documented | ✅ Documented |
| F-2 | Names of v0.1.0 which do not follow the Solidity conventions | ⬜ Left as is |
| G-1 | Ethlint and Prettier are offered but do not work with the project | ✅ Removed, chosen by the maintainer |
| I-1 | The rule requires more functions of a whitelist than it uses | ⬜ Left as is, the change costs more gas |
| J-1 | ERC-2771 is part of the shared contract | ⬜ Left as is |
| K-1 | A test calls another function than the one in its name | ✅ Fixed |
| K-2 | The two interface checks of the whitelist are not tested separately | ✅ Tests added |
| K-3 | Missing edge cases: same id approved then refused in a batch, reentrant token holder, options above `uint64` | ✅ Tests added |
| L-1 | Conditions without braces in the tests | ✅ Fixed |
| N-1 | RuleEngine is a release candidate | ⬜ Kept, required by the other versions |
| N-2 | Solidity 0.9.0 is available | ⬜ Kept, 0.9.0 can not be used yet |
| U-1 | The status does not say if a transfer is possible now | ✅ Documented |
| U-2 | Two option values have a surprising effect | ✅ Documented |
| U-3 | Reading a request from its id is not explained | ✅ Documented |

18 findings: 11 fixed or documented, 7 left as is. Checks E, H and M gave no finding.

## Outstanding

Nothing waits for a decision. N-1 and N-2 must be looked at again for the next version.

## A. Loops

The loops use `++i`, and the arrays are in `calldata`. No `unchecked` is needed: since Solidity 0.8.22, the compiler removes the overflow check of such a counter. `getRequestByStatus` loops over all the requests, which anyone can create. It is documented, and `getRequestByStatusInRange` reads a part of them.

### A-1. Operator checked for each request of a batch

`approveTransferRequestBatchWithId` and `resetRequestStatusBatch` called the public functions, whose modifier reads the role again. The two other batch functions already used internal functions.

They now call `_approveTransferRequestWithId` and `_resetRequestStatusWithId` (`RuleConditionalTransferOperator.sol:212-220`). For 10 requests: 8,318 gas less for the approval, 6,655 less for the reset. Cost: 21 bytes, and 26 gas for a single approval.

A contract which overrides `approveTransferRequestWithId` or `resetRequestStatus` no longer changes the batch functions. The comments ask to override the internal functions instead. The two deployable contracts do not override them.

## B. Storage

### B-1. One slot for the dates and the status

`askTime`, `maxTime` and `status` used three slots. With `uint64` dates they use one (slot 5 of the request, offsets 0, 8 and 16), and a request takes 6 slots instead of 8.

| Call (one transaction each, 10 requests already created) | Before | After | Difference |
|---|---:|---:|---:|
| New request by the token holder | 209,947 | 185,683 | -24,264 |
| Approval of this request | 82,433 | 58,527 | -23,906 |
| Approval without a request | 217,566 | 195,637 | -21,929 |
| New request after the execution of the first one | 58,816 | 34,552 | -24,264 |
| Approval of 10 requests | 509,741 | 270,729 | -239,012 |
| Consumption of an approval | 45,967 | 45,696 | -271 |
| Reset of 10 requests | 178,896 | 223,703 | **+44,807** |
| Runtime size, version with roles (bytes) | 13,844 | 14,091 | +247 |

These figures are for B-1 alone. With A-1, the two versions have 14,112 and 13,164 bytes, below the limit of 24,576.

- The reset is the only function which costs more: the slot of the status is no longer emptied, so there is no gas refund. It is meant for exceptional cases.
- A deadline above `type(uint64).max` is reduced to this value, which means no limit. Before, it was `type(uint256).max`.
- The options are still `uint256`. The 60 and 54 function selectors of the two versions and the position of the other variables are the same. The returned data has the same encoding; only the type in the ABI changes, for the four functions which return a request.
- The storage of a rule already deployed is not compatible, but v0.2.0 has not been released and the requests of v0.1.0 are not migrated.

Tests: `testDeadlineIsCappedToUint64`, `testRequestIsReturnedWithTheSameEncodingAsUint256`, `testDatesAndStatusShareOneSlot`. The first one fails if the deadline is truncated instead of capped, the last one with the former layout. The reason of this choice is explained in the specification, section *Attributes*.

## C. Events

Each configuration change emits an event, also in the constructor.

### C-1. Options written in two places

The four events of the options are emitted by the constructor and by the setters. Internal functions `_setX` would guarantee that no future function forgets the event. Measured: 228 bytes and 49,443 gas more at deployment. Left as is: there are only two places, and a test checks the events of the constructor.

`cancelTransferRequest`, called by the token holder, and `resetRequestStatus`, called by the operator, emit the same event `transferReset`. The sender of the transaction makes the difference. Left as is.

## D. Duplication

### D-1. `_msgSender`, `_msgData` and `_contextSuffixLength`

They are the same in the two deployable contracts. The compiler requires them, because `AccessControl` or `Ownable` and the shared contract both inherit `Context`. Nothing to share.

`bindRuleEngine` and `unbindRuleEngine` look like the functions of `RuleConditionalTransferLight` in CMTA/Rules, which has its own errors. A shared module belongs in CMTA/Rules, not here.

## E. `virtual`

All the functions of `src/` are `virtual`. Nothing found.

## F. Standards

| Standard | Status | Use in the project | Result |
|---|---|---|---|
| ERC-165 | Final | `supportsInterface` | Conform. The values of the interface ids are tested |
| ERC-173 | Final | Owner of the `Ownable2Step` version, from OpenZeppelin | Conform |
| ERC-2771 | Final | Gasless support, from OpenZeppelin | Conform. The hooks of the token use `msg.sender` on purpose |
| ERC-3643 | Final | Compliance functions `created`, `destroyed`, `transferred`, `canTransfer`, `bindToken`, `unbindToken`, `isTokenBound`, `getTokenBound` | Conform for the functions and events, see F-1. Tested with real tokens since 2026-12-30: T-REX 4.2.0-beta1 is compatible, the complete token of T-REX 5.0.2 is not |
| ERC-1404 | Not in the ERCs repository | Restriction codes, interface of CMTAT | Same functions as CMTAT |
| ERC-7551 | Not in the ERCs repository | `canTransferFrom`, interface of CMTAT | Same functions as CMTAT |

No other standard describes transfer requests approved by an operator: the custom code is justified.

### F-1. Mint and burn with ERC-3643

The specification says that a mint bypasses the compliance rules. This rule requires an approval, unless `authorizedMintWithoutApproval` is active. This is the purpose of the option, but it was not explained for ERC-3643. Added in the specification, section *ERC-3643*.

### F-2. Names

Five events start with a lower case letter (`transferWaiting`...), and `IdToKey`, `STATUS` or `RuleConditionalTransfer_timeExceeded` do not follow the usual conventions. They come from v0.1.0. A new name would change the ABI, and the event signatures used by the applications, without any functional benefit. Left as is.

## G. Documentation

- The statements of the documentation were compared with the code. No contradiction found, except the missing points F-1 and U-1 to U-3.
- 62 NatSpec blocks: median of 3 lines, 90th percentile of 7, maximum of 14. None is too long.
- `src/` contains no reference to the documentation, the tests or a report.

### G-1. Ethlint and Prettier

`npm run lint:sol` failed because there is no configuration file for Ethlint. Prettier wanted to rewrite the six files checked in `src/`, because its style is not the one of `forge fmt`. The five scripts and the two packages are removed. `package-lock.json` has 224 packages less, and no version of the others changed. The compilation and the test with Hardhat still work.

## H. Unexpected behavior

The behaviors which can surprise are intended and documented: refusal impossible after the automatic approval, request closed by an exempt transfer, automatic transfer skipped if the balance is too low, batch cancelled by one invalid request. Nothing found.

## I. Interfaces

### I-1. Whitelist

`setConditionalWhitelist` requires the interface `IAddressList` (8 functions), but the rule calls only `isAddressListed` and `isAllowList`. `IAddressListBatchQuery` has a single function and would accept a read-only list.

The change was expected to save gas, with one external call instead of two. The measure shows the contrary: 1,855 gas more for each exempt transfer, and 277 to 341 bytes more. The whitelists of CMTA/Rules meant for this option implement the complete interface. Left as is.

## J. Modularity

Two contracts were written and compiled to check the reuse of the code, then removed:

1. the complete rule with `AccessManaged` from OpenZeppelin instead of roles, and with requests reserved to registered holders;
2. `RuleConditionalTransferOperator` alone, without binding or ERC-2771.

Both compile. The first one only needs the usual overrides of `Context`.

### J-1. ERC-2771 in the shared contract

`RuleConditionalTransferBase` includes the gasless support. A version without it needs the zero address as forwarder, which is already possible. Left as is.

## K. Tests

278 tests pass (271 at the start). On 2026-12-30, 66 tests with a real ERC-3643 token were added, in a separate Foundry profile, and reviewed by the same agent specialized in security: no exploitable issue. A holder can block a forced transfer or a burn by cancelling the request, which is now documented and tested.

The same day, tests with T-REX 5.0.2 were added. Its complete token is not compatible with a RuleEngine: `transferFrom`, the automatic transfer, `forcedTransfer` and `recoveryAddress` always revert, because they call functions which only the compliance contract of T-REX v5 has. Its ERC-3643 part (`ERC3643Token`) works, and a recovery needs an approval. No contract was changed.

| Contract | Lines | Branches | Functions |
|---|---:|---:|---:|
| `RuleConditionalTransfer` | 81.82% (9/11) | - | 85.71% (6/7) |
| `RuleConditionalTransferOwnable2Step` | 81.82% (9/11) | - | 85.71% (6/7) |
| `RuleConditionalTransferBase` | 98.43% (125/127) | 100% (36/36) | 96.77% (30/31) |
| `RuleConditionalTransferOperator` | 100% (122/122) | 100% (42/42) | 100% (28/28) |
| `VersionModule` | 100% (2/2) | - | 100% (1/1) |
| **Total** | **97.80% (267/273)** | **100% (78/78)** | **95.95% (71/74)** |

The six lines not covered are the three `_msgData` functions. They are required by the compiler and never called: acceptable.

**Errors introduced on purpose.** 37 errors were introduced one by one in the contracts, and the tests run each time: 34 were detected at the start. The three others led to K-1 and K-2, and are now detected. Five more errors in the code changed by this review are detected as well.

A first run gave wrong results: it reported as undetected errors which the tests detect when they are run by hand. The cause was not found. That run was discarded and replaced by one which compiles everything again or checks the compilation.

| Edge cases | State |
|---|---|
| Zero amount, zero address, sender equal to recipient | Tested |
| Maximum values, exact deadlines, one second later | Tested, also with fuzzing. Options just above `uint64` added (K-3) |
| Empty batch, different lengths, invalid id | Tested |
| Same request twice in a batch | Added (K-3) |
| Role, whitelist or option changed while a request is open | Tested |
| Reentrancy during an automatic transfer | Added (K-3) |
| Events | Each event is tested |

Fuzzing covers the agreement between the views and `transferred`, the partial approval and the time limits. Two invariants compare the rule with a model.

### K-1. `testCannotAttackerResetBatch`

This test called `approveTransferRequestBatchWithId`, with empty arrays. In the version with roles, nothing checked that `resetRequestStatusBatch` is reserved to the operator. The function was protected and the `Ownable2Step` version was tested: only the test was wrong. Fixed. It fails if the modifier is removed.

### K-2. Checks of the whitelist

`setConditionalWhitelist` checks two interface ids. Each check could be removed without failing a test. `testCannotSetAnInvalidWhitelist` now has a contract which declares only one of the two, for each of them.

### K-3. Edge cases added

- `testCannotDecideTheSameRequestTwiceInABatch`
- `testTimeLimitToApproveAboveUint64` and `testAutomaticApprovalDelayAboveUint64`, proposed by the security review: the options must stay `uint256`. A delay reduced to `uint64` could become zero and approve each request immediately.
- `testReentrantHolderCannotKeepARequestOpenDuringAnAutomaticTransfer`: a token holder which asks for the same transfer again during its execution makes the approval revert.

## L. Braces

### L-1. Tests

27 lines with an `if` or `else` body without braces in `RuleConditionalTransferInvariant.t.sol`, `RuleConditionalTransferTopology.t.sol` and `RuleConditionalTransferEdgeCases.t.sol`. Fixed. None in `src/`.

## M. Guards

All the guards use `require(condition, CustomError(...))`, with arguments already available. Nothing found.

## N. Versions of the dependencies and of the compiler

Latest versions read on GitHub on 2026-12-29, without the release candidates.

| Dependency | Version used | Latest stable version | Result |
|---|---|---|---|
| [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts/releases) | v5.7.0 (`cab19933`) | v5.7.0, 2026-07-29 | Up to date |
| [OpenZeppelin Contracts Upgradeable](https://github.com/OpenZeppelin/openzeppelin-contracts-upgradeable/releases) | v5.7.0 (`14f52c54`) | v5.7.0, 2026-07-29 | Up to date, same version |
| [CMTAT](https://github.com/CMTA/CMTAT/releases) | v3.3.0 (`08b4fd02`), and v3.0.0 for the compatibility tests | v3.3.0, 2026-11-04 | Up to date |
| [RuleEngine](https://github.com/CMTA/RuleEngine/releases) | v3.0.0-rc7 (`b41b9b69`), 2026-10-16 | v2.1.0, 2025-07-04 | Keep, see N-1 |
| [Rules](https://github.com/CMTA/Rules/releases) | v0.7.0 (`492f7a5a`) | v0.7.0, 2026-10-28 | Up to date |
| [forge-std](https://github.com/foundry-rs/forge-std/releases) (tests) | v1.18.0 (`429be6ed`) | v1.18.0, 2026-12-11 | Up to date |
| [ERC-3643](https://github.com/ERC-3643/ERC-3643/tags) (tests), added and checked on 2026-12-30 | 4.2.0-beta1 (`a7087583`) | 4.1.3 in this repository | Keep: version tested by RuleEngine and Rules, and it uses OpenZeppelin 5. Correction: the development continues in the T-REX repository, see the next row |
| [T-REX](https://github.com/T-REX-Network/T-REX/releases) (tests), added and checked on 2026-12-30 | 5.0.2 (`f86b7e68`) | 5.0.2, 2026-12-08 | Up to date. The complete token is not compatible with a RuleEngine, see section K |
| [Hardhat](https://github.com/NomicFoundation/hardhat/releases) (tool) | 2.30.0 | 3.25.0, and 2.30.0 for version 2 | Keep: only used to check the compilation, version 3 needs a new configuration |
| [solc](https://github.com/argotorg/solidity/releases), in `foundry.toml` and `hardhat.config.js` | 0.8.39, 2026-11-19, EVM version *osaka* in both | 0.9.0, 2026-12-08. Usable here: 0.8.39 | Keep, see N-2 |

The versions given in the documentation are the ones used. The [security advisories of OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts/security/advisories) (accessed 2026-12-29) were read: the latest one, GHSA-9rcw-c2f9-2j55 of 2025-07-17, is older than v5.7.0 and concerns a function of `Bytes` which is not used here.

### N-1. RuleEngine

The latest stable version has the interface of RuleEngine v2, which is not compatible with CMTAT v3.3.0 and Rules v0.7.0. Version v3.0.0-rc7 is the most recent. Update it when v3.0.0 is released.

### N-2. Solidity

The contracts and the libraries use `^0.8.x`, which excludes 0.9.0. Version 0.8.39 is the latest possible. It fixes the storage corruption of recursive structures present in the previous versions. The [list of known bugs](https://github.com/argotorg/solidity/blob/v0.9.0/docs/bugs.json) (undated, accessed 2026-12-29) gives only one bug for 0.8.39, of very low severity, with `abi.decode` and the old ABI encoder, which this project does not use.

## U. User experience

| ID | Who | Problem | Before | Answer |
|---|---|---|---|---|
| U-1 | Application | Know if a request can be executed now | A request approved automatically stays `WAIT` and an expired approval stays `APPROVED` | Documented: use `canTransfer`, or the formula for each status |
| U-2 | Issuer | Choose the options | `timeLimitToApprove = 0`, the value of empty options, allows an approval only in the block of the request. The automatic transfer without a token address does nothing | Documented in *Special values* |
| U-3 | Operator | Read a request from its id | Two calls, not explained | Documented: `transferRequests(IdToKey(id))` |

A new view for U-1 was considered. `canTransfer` already gives the answer, and the rest can be computed from public values: a sentence is enough. A check of the options for U-2 would forbid a valid configuration.

## Review completeness

- [x] Mode and question mode decided and stated
- [x] Conventions read: `CONTRIBUTING.md`; the project has no agent guide
- [x] Starting point: compilation and 271 tests pass
- [x] A: loops, compiler version checked
- [x] B: each proposal measured
- [x] C: events counted, helper proposed and measured
- [x] D: reasons of the duplication found
- [x] E: `virtual` checked on all the functions
- [x] F.1: inventory and comparison with the text of ERC-165, ERC-173, ERC-2771 and ERC-3643 ([ERCs repository](https://github.com/ethereum/ERCs), commit `b2998577`, 2026-12-22). ERC-1404 and ERC-7551 are not in this repository: compared with the interfaces of CMTAT only
- [x] F.2: no standard for the custom features
- [x] G: documentation compared, NatSpec measured, references searched. No rule added to an agent guide, since there is none
- [x] H: each contract examined
- [x] I: functions called and required counted
- [x] J: two contracts compiled, then removed
- [x] K.1: guards, errors introduced on purpose
- [x] K.2: coverage measured, uncovered lines explained
- [x] K.3: edge cases examined
- [x] L and M: searches done
- [x] N: dependencies, compiler and EVM version compared with GitHub
- [x] U: gaps listed. No code proposed, so no size or gas to measure
- [x] Changes: storage layout and ABI compared before and after, tests seen to fail without the fix, except the encoding test of B-1: it checks that the encoding did not change, so it passes with both layouts
- [x] End: `forge fmt --check`, compilation, 278 tests, Hardhat, Slither, Aderyn and coverage run again
- [x] Changes reviewed by a separate agent specialized in the security of smart contracts: no exploitable issue. Its remarks are applied (A-1, B-1, K-3)
- [x] Decisions of the maintainer recorded (B-1, G-1), changelog updated
