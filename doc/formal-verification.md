# Formal verification

This document lists the properties of the rule proved with [Halmos](https://github.com/a16z/halmos), what they assume, and what they do not cover.

> **Note:** a proof covers only the properties written here, under the assumptions below. It does not replace a security audit, and this project has not undergone one.

## Table of Contents

<!-- toc -->

- [Summary](#summary)
- [Method](#method)
- [Properties](#properties)
  - [Views](#views)
  - [Transfers](#transfers)
  - [State of a request](#state-of-a-request)
  - [Rights of each account](#rights-of-each-account)
  - [Result of each function](#result-of-each-function)
  - [Batch functions](#batch-functions)
  - [Automatic transfer](#automatic-transfer)
- [Assumptions](#assumptions)
- [Limits](#limits)
- [Check of the properties](#check-of-the-properties)
- [Run the proofs](#run-the-proofs)
- [References](#references)

<!-- tocstop -->

## Summary

Each version of the rule has 51 properties, of which 49 are common to both. All are proved for `RuleConditionalTransferOwnable2Step`, and 50 for `RuleConditionalTransfer`. The last one, `anyCall_onlyAdminGivesRoles_batch`, is not proved yet: its proof has not finished. No bug was found in the contracts.

| | |
| :--- | :--- |
| Properties | [test/Halmos/RuleConditionalTransferHalmos.t.sol](../test/Halmos/RuleConditionalTransferHalmos.t.sol) |
| Settings | [halmos.toml](../halmos.toml) |
| Contracts | `RuleConditionalTransfer` and `RuleConditionalTransferOwnable2Step`, v0.3.0 |
| Tools | Halmos 0.3.3, solver Bitwuzla 0.8.1, Solidity 0.8.39 with the settings of `foundry.toml` |

## Method

A test runs a function with chosen or random values. Halmos runs it with symbolic values, which stand for all the possible ones, and asks a solver whether an assertion can fail. If it can, Halmos gives the values which make it fail.

The storage of the rule is symbolic too: a proof does not start from a new contract, but from any content of the storage. Such a content can be impossible in practice, for example a request saved under the key of another one. The properties therefore assume that the requests they use are *well-formed*:

- either the request does not exist, and its key, status and dates are empty;
- or its key, `from`, `to` and `value` match, its amount is not zero, its id has already been given and leads back to it, its creation date is not in the future, and its dates agree with its status.

This assumption is itself proved by induction: it is true after the deployment, and any direct call keeps it true. It is therefore true after any sequence of direct calls, as long as no token is configured for the automatic transfer.

Two situations are outside this induction: the states where such a token is configured, and the calls relayed by the forwarder. For them, well-formed requests are an assumption, covered by the tests only.

## Properties

Each property is a function whose name starts with `check_`. The names below omit this prefix. Unless stated otherwise, a property is proved for both versions of the rule, and for all accounts, amounts, dates and options.

*Locked* means that the status is `LOCKED` and the deadline has not passed. *Exemption* means the options for the mint and the burn, or the whitelist.

### Views

| **Property** | **Function** |
| :----------- | :----------- |
| The restriction code is 0 if and only if the rule is bound and the transfer allowed: amount of zero, exemption (mint, burn, whitelist), or approval which has not expired. It is 85 if the rule is not bound, else 46. No revert | `views_withoutWhitelist`, `views_withWhitelist` |
| `detectTransferRestrictionFrom`, `canTransfer` and `canTransferFrom` give the same answer as `detectTransferRestriction` | `views_agree` |
| `isTransferExecutor` is true only for the bound token and the bound RuleEngine | `views_executor` |

### Transfers

The first and the last properties cover both `transferred` functions, `created` and `destroyed`. The two others cover `transferred(from, to, value)` only.

| **Property** | **Function** |
| :----------- | :----------- |
| Called by the bound token or the bound RuleEngine, a transfer passes if and only if it is allowed, with the same definition as for the views. If its amount is not zero, its open request becomes `EXECUTED`. Otherwise, this request does not change | `transfer_withoutWhitelist`, `transfer_withWhitelist` |
| Without an exemption, a transfer of a non-zero amount can not be repeated by the same caller, now or later, if nothing else is called in between | `transfer_approvalUsedOnce` |
| An approval created by the operator, locked or not, can be used until its deadline included, and not after without an exemption | `transfer_untilDeadline` |
| Only the bound token and the bound RuleEngine can use an approval. The forwarder can not | `transfer_onlyExecutor` |

### State of a request

| **Property** | **Function** |
| :----------- | :----------- |
| After the deployment, there is no request and every request is well-formed | `initialState_wellFormed` |
| Any direct call, by any account, keeps the requests well-formed. A request keeps its id, an id keeps its request, and the counter never decreases | `anyCall_keepsWellFormed_…` (9 functions, which together cover any call) |

### Rights of each account

Each property calls any function which can change the state, with any arguments. The caller is not the forwarder, which has its own property. `chosenOwnerAccepts` calls `acceptOwnership` only.

| **Property** | **Function** |
| :----------- | :----------- |
| An account which is not the operator, the holder, the bound token or the bound RuleEngine can not change a request | `anyCall_strangerChangesNoRequest` |
| A holder who is neither an operator nor a bound contract can only create their request or cancel it. They can not change a locked approval or a refused request, and no call of theirs approves the request at once, unless the automatic approval has no delay | `anyCall_holderNeverApproves` |
| The bound token and the bound RuleEngine can only execute an open request, never create, approve or reopen one, unless they are also the holder or an operator | `anyCall_executorOnlyExecutes` |
| When the forwarder (ERC-2771) announces an account which is not an operator, it can change a request only as its holder could. The forwarder is assumed not to be a bound contract. Options, bindings and roles are not covered | `anyCall_forwarderHasNoRight` |
| Only the operator changes the options and the whitelist | `anyCall_onlyOperatorChangesOptions` |
| Only the compliance manager, or the owner, changes the bound token and the bound RuleEngine | `anyCall_onlyManagerChangesBindings` |
| `RuleConditionalTransfer`: without the admin role, no account can give one of the three roles or change their admin role | `anyCall_onlyAdminGivesRoles_batch`, `anyCall_onlyAdminGivesRoles_single` |
| `RuleConditionalTransferOwnable2Step`: without a call from the owner, the owner changes only if the account they have chosen accepts | `anyCall_onlyChosenOwner` |
| `RuleConditionalTransferOwnable2Step`: the chosen account can accept, and becomes the owner | `chosenOwnerAccepts` |

### Result of each function

These properties give the exact conditions under which the function passes, and the status and dates of the request afterwards. The id is checked for the creations.

| **Property** | **Function** |
| :----------- | :----------- |
| The holder creates a request, unless the amount is zero or the request is refused or locked | `createTransferRequest` |
| Only the holder cancels a request, if it is open and not locked | `cancelTransferRequest` |
| The operator approves a waiting request within `timeLimitToApprove`, or refuses it if it is not automatically approved yet. By key or by id | `approveTransferRequest` |
| Partial approval: if the request is waiting and not automatically approved, and the smaller one is not locked, the initial request is refused and the smaller one approved. Otherwise nothing changes | `approvePartially` |
| Partial approval of the amount requested: if the request is waiting and not automatically approved, it is approved, and `timeLimitToApprove` does not apply | `approvePartially_sameValue` |
| Creation of an approved request, unless the amount is zero or the request is locked | `createTransferRequestWithApproval` |
| Creation of a locked approval, if the deadline is valid and the amount not zero | `createTransferRequestWithLockedApproval` |
| The deadline of a lock changes if and only if the status is still `LOCKED`, even after its deadline, and the new deadline is valid: not in the past, and not `type(uint64).max` | `changeLockDeadline` |
| The operator can always reset a request | `resetRequestStatus` |
| An id which has not been given yet is refused by the four functions which take one id | `unknownId_reverts` |
| An action of the operator on one request changes no other request, except the one with the smaller amount for a partial approval | `operator_changesOnlyTheRequest` |
| A transfer or an action of the holder changes no other request | `transferAndHolder_changeOnlyTheRequest` |

### Batch functions

Proved for two different requests, except the last two properties. The requests already exist for the functions which take ids.

| **Property** | **Function** |
| :----------- | :----------- |
| The batch passes if and only if both elements are valid, and each request then has the result of the function for one request. For `batch_approve`, only a total decision followed by a partial approval, without the dates of the smaller request | `batch_approve`, `batch_approveWithId`, `batch_createWithApproval`, `batch_createWithLockedApproval`, `batch_create`, `batch_cancel`, `batch_reset` |
| The same request twice: `approveTransferRequestBatchWithId` and `cancelTransferRequestBatch` revert, and `createTransferRequestWithApprovalBatch` creates one request at most | `batch_sameRequestTwice` |
| An empty batch is refused by the seven functions, and arrays of different lengths in the four cases tested, with zero to two elements | `batch_wrongLength` |

### Automatic transfer

Proved with a model of the token whose balances, allowances and behavior are symbolic. The properties approve one existing request by its id, without whitelist or automatic approval, and with a holder different from the recipient.

| **Property** | **Function** |
| :----------- | :----------- |
| For a waiting request approved in time, if the option is active, the operation is not a burn, and the allowance and the balance are sufficient, the tokens move once and the request becomes `EXECUTED`. The approval reverts if the token does not call the rule or is not bound to it | `automaticTransfer_moves` |
| Otherwise no token moves, and the request is only approved | `automaticTransfer_doesNotMove` |
| If the holder makes one call during the transfer, which creates or cancels this same request, the tokens move at most once, or everything reverts | `automaticTransfer_reentrancy` |

## Assumptions

- `block.timestamp` is below `type(uint64).max`, and `requestId` leaves room for the new requests.
- The operator who acts is one fixed account, different from the forwarder.
- Two different requests do not have the same `keccak256` hash.
- The whitelist does not revert, and does not change during a call.
- The compiler, Halmos and the solver are correct. Halmos executes the compiled bytecode, not the source code.
- `RuleConditionalTransfer`: the roles are managed by `DEFAULT_ADMIN_ROLE`, the default value. The property on the roles proves that a direct call by an account without the admin role does not change this.

## Limits

- **Arrays:** the batches have two elements, also in the properties on any call. Longer batches are covered by the tests only.
- **Batches of approvals:** `batch_approve`, `batch_approveWithId` and `batch_createWithApproval` are proved without automatic approval and automatic transfer, which are proved for one request.
- **Automatic transfer:** only its three properties have a token configured. They use a model of the token called directly by the rule, not the code of the CMTAT nor a RuleEngine.
- **Forwarder:** the relayed calls are covered by one property only, `anyCall_forwarderHasNoRight`.
- **Other contracts:** the CMTAT, the RuleEngine and the ERC-3643 tokens are not verified. Their integration is covered by the tests.
- **Not proved:** `getRequestByStatus` and `getRequestByStatusInRange`, the result of the functions which change the options and the bindings, the events, the gas used, and the content of the errors.
- **Proof not finished:** `anyCall_onlyAdminGivesRoles_batch`, for the batch functions of `RuleConditionalTransfer`. The same property is proved for all the other functions.
- **Privileged accounts:** the operator, the manager and the admin are trusted. The proofs say what the other accounts can not do, see the [trust model](./README.md#trust-model).

## Check of the properties

A property which can never fail proves nothing. 37 errors were therefore introduced one by one in the contracts, for example `<` instead of `<=` for the deadline, a missing access control, or a request which stays open after its transfer. Each one makes at least one property fail, and two properties run on an unchanged copy still pass.

Each property has been seen to fail at least once, except some of the groups of `anyCall_keepsWellFormed_…` and `anyCall_onlyAdminGivesRoles_batch`: they check the same assertions as another group, or as the property before it was divided into groups, which has been seen to fail.

## Run the proofs

`forge test` does not run these properties. Install [Foundry](https://getfoundry.sh/) and Halmos 0.3.3, which downloads the solver at its first use:

```bash
uv tool install --python 3.12 halmos==0.3.3
```

Then, from the root of the project:

```bash
# One property, about one minute
halmos --contract RuleConditionalTransferHalmosAccessControl --match-test '^check_transfer_approvalUsedOnce'

# All the properties of both versions, several hours
halmos
```

Most properties take a few seconds to a few minutes. The longest ones take more than one hour each. To limit the load, `solver-threads` can be reduced in `halmos.toml`.

How to read the result:

- `[PASS]` without warning: the property is proved.
- `[FAIL]` with a counterexample: the property is false for these values.
- `[TIMEOUT]`, `[ERROR]`, or a warning about a loop bound: nothing is proved.

Run the proofs again after a change of the contracts, of the compiler or of its settings.

## References

- a16z, *Halmos*, [v0.3.3](https://github.com/a16z/halmos/tree/v0.3.3), 2025-07-30, accessed 2026-12-30
- *Bitwuzla*, [0.8.1](https://github.com/bitwuzla/bitwuzla/releases/tag/0.8.1), solver used by Halmos
