# Rule ConditionalTransfer

**RuleConditionalTransfer** is a transfer rule for the security tokens [CMTAT](https://github.com/CMTA/CMTAT). It requires that each transfer is approved by an operator before the token holder executes it. In Swiss law, it allows to implement a specific restriction called *Vinkulierung*.

This document is the full reference. The [README](../README.md) at the root of the repository is a summary.

**Version:** v0.3.0. See [Compatibility](#compatibility) for the versions of CMTAT and RuleEngine.

> **Note:** This project has not undergone an audit and is provided as-is without any warranties. It is an experimental rule, currently under development.

## Table of Contents

<!-- toc -->

- [Introduction](#introduction)
  - [Which conditional transfer rule to use](#which-conditional-transfer-rule-to-use)
  - [Swiss Law requirement](#swiss-law-requirement)
- [Installation of the rule](#installation-of-the-rule)
  - [Bindings](#bindings)
  - [Constructor](#constructor)
  - [Deployment steps](#deployment-steps)
  - [Removing the rule](#removing-the-rule)
- [Compatibility](#compatibility)
  - [Versions](#versions)
  - [CMTAT](#cmtat)
  - [ERC-3643](#erc-3643)
  - [Interfaces (ERC-165)](#interfaces-erc-165)
- [Configuration](#configuration)
  - [Options/Parameters](#optionsparameters)
  - [Automatic approval](#automatic-approval)
  - [Conditional Whitelist](#conditional-whitelist)
  - [Automatic transfer after approval](#automatic-transfer-after-approval)
- [Schema](#schema)
  - [Graph](#graph)
  - [Inheritance](#inheritance)
  - [Workflow](#workflow)
- [Request](#request)
  - [Status](#status-1)
  - [Attributes](#attributes)
  - [Initiate by the token holder(sender)](#initiate-by-the-token-holdersender)
  - [Initiate by the operator](#initiate-by-the-operator)
  - [Partial approval](#partial-approval)
  - [Amount of zero](#amount-of-zero)
  - [Batch](#batch)
  - [Forced transfer](#forced-transfer)
  - [Locked approval](#locked-approval)
  - [Reading the requests](#reading-the-requests)
  - [Checking a transfer before sending it](#checking-a-transfer-before-sending-it)
- [Functions](#functions)
  - [Token holder](#token-holder)
  - [Rule operator](#rule-operator)
  - [Compliance manager](#compliance-manager)
  - [Views](#views)
  - [Events](#events)
  - [Main errors](#main-errors)
- [Restriction codes](#restriction-codes)
- [Access Control](#access-control)
  - [Trust model](#trust-model)
- [Gasless support (ERC-2771)](#gasless-support-erc-2771)
- [Time Condition](#time-condition)
- [FAQ](#faq)
- [Security](#security)
- [Formal verification](#formal-verification)
- [References](#references)
- [Development](#development)
- [Intellectual property](#intellectual-property)

<!-- /toc -->

## Introduction

The ConditionalTransfer rule is an operation rule: it updates its own storage during a transfer. It can be used behind a [RuleEngine](https://github.com/CMTA/RuleEngine), or set directly on a CMTAT.

Two versions can be deployed. They have the same behavior and the same constructor parameters:

| **Contract** | **Access control** |
| :----------- | :----------------- |
| `RuleConditionalTransfer` | Roles (OpenZeppelin `AccessControl`) |
| `RuleConditionalTransferOwnable2Step` | One owner, transferred in two steps (OpenZeppelin `Ownable2Step`) |

Why use a dedicated rule instead of implementing the restriction directly in the CMTAT?

1. This feature is not common to all tokens.
2. The size of the CMTAT is close to the maximum contract size, so there is little room for new features inside.
3. An operation rule can update its storage during a transfer called from the CMTAT.

### Which conditional transfer rule to use

[CMTA/Rules](https://github.com/CMTA/Rules) contains a simpler version, `RuleConditionalTransferLight`. Prefer it if you do not need the options of this rule.

| | **RuleConditionalTransfer** (this repository) | **RuleConditionalTransferLight** (CMTA/Rules) |
| :--- | :--- | :--- |
| On-chain request by the token holder | Yes, with a status | No, the request is made off-chain |
| Approval by the operator | One per `from`, `to` and `value` at a time | Counter: the same transfer can be approved several times |
| Time limits (approval, transfer) | Yes | No |
| Automatic approval after a delay | Yes | No |
| Transfer performed with the approval | Option `AUTOMATIC_TRANSFER`, after a request of the token holder | Function `approveAndTransferIfAllowed`, without a request |
| Transfers without approval between whitelisted addresses | Yes | No |
| Mint and burn | Need an approval, unless the options authorize them | Never need an approval |
| Transfer of zero token | Always authorized | Needs an approval (v0.7.0) |
| Gasless (ERC-2771) | Yes | No |

Both rules return the code 46 with the same message.

More details, including the multi-token version of the light rule, the equivalent functions and the gas cost: [comparison with RuleConditionalTransferLight](./comparison-RuleConditionalTransferLight.md).

### Swiss Law requirement

- The Swiss law defines that if the transfer is not approved or denied within three months, the request is considered as approved.

This option can be activated by setting the option `AUTOMATIC_APPROVAL` in the rule

- Not required by the Swiss Law, but upon request, we have also added the option to perform automatically a transfer if the transfer request is approved.

This option can be activated by setting the option `AUTOMATIC_TRANSFER` in the rule.

## Installation of the rule

### Bindings

The rule accepts a call to `transferred` only from the contracts bound to it. The choice depends on who calls the rule:

| **Topology** | **Who calls the rule** | **Binding on the rule** | **Use it when** |
| :----------- | :--------------------- | :---------------------- | :-------------- |
| Behind a RuleEngine | The RuleEngine | `rule.bindRuleEngine(ruleEngine)`, or the constructor | Other rules are needed, now or later |
| Directly on the token | The token | `rule.bindToken(token)` | This rule is the only one |

```mermaid
flowchart LR
    subgraph S1["Behind a RuleEngine"]
        T1["CMTAT"] -->|"transferred"| E1["RuleEngine"]
        E1 -->|"transferred"| R1["RuleConditionalTransfer<br/>bindRuleEngine(ruleEngine)"]
        E1 -->|"transferred"| O1["Other rules"]
    end
    subgraph S2["Directly on the token"]
        T2["CMTAT"] -->|"transferred"| R2["RuleConditionalTransfer<br/>bindToken(token)"]
    end
```

- Behind a RuleEngine, `bindRuleEngine` is mandatory and `bindToken` is not needed on the rule, even with the automatic transfer. The RuleEngine has its own binding: the token must be bound on it with `ruleEngine.bindToken(token)`.
- **One rule serves one token.** A request does not contain the address of the token: use a RuleEngine which serves only one token.
- Only one token and one RuleEngine can be bound at the same time.
- Prefer a new rule to a rebinding. To rebind anyway: reset the requests with the status `WAIT`, `APPROVED` and `LOCKED`, remove both bindings (`unbindToken`, `unbindRuleEngine`) and update the automatic transfer option. Removing a binding does not clear the requests.

### Constructor

`RuleConditionalTransfer` and `RuleConditionalTransferOwnable2Step` have the same parameters:

| **Parameter** | **Description** |
| :------------ | :-------------- |
| `admin` or `owner_` | Receives the default admin role, or the ownership. The zero address is refused |
| `forwarderIrrevocable` | ERC-2771 forwarder, which can not be changed later. Zero address: no gasless support |
| `ruleEngineContract` | RuleEngine to bind. Zero address: bind it, or a token, later |
| `options_` | Initial [options](#optionsparameters), which can be changed later |

### Deployment steps

The rule, or the RuleEngine, can be given to the constructor of the token (`Engine(ruleEngine)`), or set later with `token.setRuleEngine`. With the constructor, no operation is possible before the bindings are done. With `setRuleEngine`, the token has no restriction until this call: do not mint before.

**Directly on the token**

1. Deploy the rule, without RuleEngine.
2. Deploy the token with the rule as RuleEngine.
3. `rule.bindToken(token)`.

**Behind a RuleEngine**

1. Deploy the RuleEngine without token: `RuleEngine(admin, address(0))`.
2. Deploy the rule with this RuleEngine in the constructor, or call `rule.bindRuleEngine(ruleEngine)`.
3. `ruleEngine.addRule(rule)`.
4. Deploy the token with this RuleEngine.
5. `ruleEngine.bindToken(token)`.

```mermaid
sequenceDiagram
    autonumber
    actor A as Admin
    participant E as RuleEngine
    participant R as RuleConditionalTransfer
    participant T as CMTAT
    A->>E: deploy RuleEngine(admin, 0)
    A->>R: deploy RuleConditionalTransfer(admin, forwarder, ruleEngine, options)
    Note over R: the RuleEngine is bound
    A->>E: addRule(rule)
    A->>T: deploy CMTAT(..., Engine(ruleEngine))
    Note over E,T: every operation reverts, TokenBinding_UnauthorizedCaller
    A->>E: bindToken(token)
    A->>R: grantRole(RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE, operator)
    A->>R: setAutomaticTransfer, if used, with the address of the token
```

**Then, in both cases**

- Grant `RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE` to the account which answers the requests, if it is not the admin.
- Decide how to mint: a mint needs an approval unless `authorizedMintWithoutApproval` is active. Otherwise, the operator approves each mint with `createTransferRequestWithApproval`, with the zero address as `from`.
- If the automatic transfer is used, set it now with `setAutomaticTransfer`, because it needs the address of the token.

**Checks**

- `rule.isTransferExecutor(caller)` returns true, where `caller` is the RuleEngine in the first topology and the token in the second one.
- Behind a RuleEngine, `ruleEngine.isTokenBound(token)` returns true.
- `token.detectTransferRestriction(from, to, 1)` returns 46 for two addresses without request, and not 85.
- Perform a first mint. The code 85 is only returned without any binding: with the wrong one, for example `bindToken` instead of `bindRuleEngine`, every operation reverts with `RuleConditionalTransfer_TransferExecutorUnauthorized`, but `canTransfer` can not detect it.

### Removing the rule

The rule has no pause and is not upgradeable. To stop it, remove it from the RuleEngine (`ruleEngine.removeRule`), or set another RuleEngine on the token. Deactivate the automatic transfer before. The requests stay in the storage of the rule.

## Compatibility

### Versions

| **RuleConditionalTransfer** | **CMTAT** | **RuleEngine** | **Rules** | **OpenZeppelin** |
| :--- | :--- | :--- | :--- | :--- |
| **v0.3.0** (current), v0.2.0 | [v3.3.0](https://github.com/CMTA/CMTAT/releases/tag/v3.3.0), also tested with [v3.0.0](https://github.com/CMTA/CMTAT/releases/tag/v3.0.0) | [v3.0.0-rc7](https://github.com/CMTA/RuleEngine/releases/tag/v3.0.0-rc7) | [v0.7.0](https://github.com/CMTA/Rules/releases/tag/v0.7.0) | [v5.7.0](https://github.com/OpenZeppelin/openzeppelin-contracts/releases/tag/v5.7.0) |

The contracts are compiled with Solidity 0.8.39 and the EVM version *osaka*. Check that the target chain supports it. Otherwise, change `evm_version` in `foundry.toml` and `evmVersion` in `hardhat.config.js`.

### CMTAT

The rule is tested with CMTAT v3.3.0 and v3.0.0, in both topologies, and behaves the same way with both. The functions called by the token differ for a mint, a burn and a `batchTransfer`, without effect here because the rule ignores the spender:

| **Operation of the CMTAT** | **`from`, `to`** | **Call with v3.3.0** | **Call with v3.0.0** | **Request needed** |
| :--- | :--- | :--- | :--- | :--- |
| `transfer` | holder, recipient | `transferred(from, to, value)` | same | Yes |
| `transferFrom` | holder, recipient | `transferred(spender, from, to, value)` | same | Yes, the one of the holder |
| `mint`, `batchMint`, `crosschainMint` | zero address, recipient | `transferred(minter, 0, to, value)` | `transferred(0, to, value)` | Yes, unless `authorizedMintWithoutApproval` |
| `burn`, `batchBurn`, `burnFrom`, `crosschainBurn` | holder, zero address | `transferred(burner, from, 0, value)` | `transferred(from, 0, value)` | Yes, unless `authorizedBurnWithoutApproval` |
| `batchTransfer` of a minter | minter, recipient | `transferred(minter, from, to, value)` | `transferred(from, to, value)` | Yes, one per recipient |
| `forcedTransfer` | - | not called | not called | No, see [Forced transfer](#forced-transfer) |

- No request is needed either for an amount of zero, or if both addresses are in the [conditional whitelist](#conditional-whitelist).
- A cross-chain bridge which mints and burns needs an approval for each amount. Without the mint and burn options, the bridge is blocked.
- The CMTAT calls the rule before it moves the tokens. Its own checks (pause, frozen address, active balance) are done first.
- The rule works with the CMTAT versions which have a RuleEngine. The *Light* and *Allowlist* versions do not have one.

### ERC-3643

This section describes T-REX v4, the usual implementation of ERC-3643. **The complete token of T-REX v5 is not compatible**, see [T-REX v5](#t-rex-v5).

An ERC-3643 token must use a RuleEngine, not the rule directly: the token binds itself to its compliance contract, which the rule refuses by default. To install the rule:

1. `rule.bindRuleEngine(ruleEngine)` (or the constructor) and `ruleEngine.addRule(rule)`
2. `ruleEngine.setTokenSelfBindingApproval(token, true)`
3. `token.setCompliance(ruleEngine)`, or `token.init` for a new token. Do not call `ruleEngine.bindToken` before: the token does it, and a second binding reverts.

| **Operation (T-REX v4)** | **Call to the RuleEngine** | **Approval needed** |
| :--- | :--- | :--- |
| `transfer`, `transferFrom`, `batchTransfer` | `canTransfer`, then `transferred(from, to, value)`, without the spender | Yes, one per transfer |
| `mint`, `batchMint` | `canTransfer`, then `created(to, value)` | Yes, unless `authorizedMintWithoutApproval` |
| `burn`, `batchBurn` | `destroyed(from, value)` | Yes, unless `authorizedBurnWithoutApproval` |
| `forcedTransfer` | `transferred(from, to, value)` | Yes, unlike with a CMTAT |
| `recoveryAddress`, T-REX 4.2.0-beta1 | not called | No |
| `recoveryAddress`, T-REX 4.1.3 | `transferred(from, to, value)`, as a forced transfer | Yes, for the whole balance |

- The RuleEngine converts `created` and `destroyed` to `transferred`, with the zero address as sender or recipient.
- The token calls `transferred`, `created` and `destroyed` after it has moved the tokens, instead of before: a refusal still reverts the whole transaction.
- A refused transfer reverts with the error of the token (`TransferNotPossible`, or `ComplianceNotFollowed` for a mint). A refused burn or forced transfer reverts with the error of the rule.
- **A holder can block a forced transfer or a burn with an ordinary approval**: they can cancel the approved request, or create it again, even if their address is frozen. Use a [locked approval](#locked-approval) instead. The same applies to a burn with a CMTAT.
- With T-REX 4.2.0-beta1, a recovery moves the whole balance of a wallet without any approval. The owner of the token can remove this right from an agent with `setAgentRestrictions`.
- With T-REX 4.1.3, a recovery reverts without an approved request from the lost wallet to the new one, for the whole balance. Whoever controls the lost wallet can cancel this request, unless it is a [locked approval](#locked-approval). Freeze the wallet too: the approval is for an exact amount, so it is useless if the balance changes.
- A recovery does not close the other requests of the lost wallet. Reset those which are waiting, approved or locked: they can be used if this wallet is registered and receives tokens again. The new wallet needs its own requests.
- With T-REX 4.2.0, the owner of the token can give a default allowance to a contract for all the holders (`setAllowanceForAll`). If it is given to the rule and the automatic transfer is active, a holder does not have to approve the rule: their request is enough. The operator can not transfer tokens without this request. An approval then reverts, with its whole batch, if the token refuses the transfer, for example to an address which is not verified: refuse this request instead.

The ERC-3643 specification says that a mint bypasses the compliance rules. This rule still requires an approval for a mint, unless `authorizedMintWithoutApproval` is active: activate this option to follow the specification. The same applies to a burn with `authorizedBurnWithoutApproval`.

Both versions of the rule are tested behind a RuleEngine with the token of [ERC-3643 4.2.0-beta1](https://github.com/ERC-3643/ERC-3643/tree/a708758313f7589c6709c29d003f73b6db24663a), the version used by the tests of the RuleEngine. The last stable version of T-REX v4, 4.1.3, is not tested. See [TOOLCHAIN.md](./TOOLCHAIN.md#foundry) to run these tests.

#### T-REX v5

**Do not use a RuleEngine, and therefore this rule, with the complete token of T-REX v5** (`Token`, tested with [5.0.2](https://github.com/T-REX-Network/T-REX/tree/f86b7e68dadd1be1ff6af59f4e07eedf9c0cd596)). This token calls functions which only the compliance contract of T-REX v5 has:

| **Operation (T-REX 5.0.2)** | **Complete token (`Token`)** | **ERC-3643 part only (`ERC3643Token`)** |
| :--- | :--- | :--- |
| `setCompliance(ruleEngine)` | Reverts | Accepted |
| `transfer`, `mint`, `burn` | Same as T-REX v4 | Same as T-REX v4 |
| `identityTransfer` | Needs an approval, as `transfer` | Does not exist |
| `transferFrom`, automatic transfer of the rule | Always reverts (`canSpenderCall` is missing) | Same as T-REX v4 |
| `forcedTransfer` | Always reverts (`agentTransferred` is missing) | Same as T-REX v4 |
| `recoveryAddress` | Always reverts (`agentTransferred` is missing) | Needs an approval for the whole balance, as T-REX 4.1.3 |

- `init` does not check the compliance contract: it accepts a RuleEngine without any error, and the first transfers work. The compliance contract can then only be replaced if the whole supply is burned first.
- `init` does not bind the token to the compliance contract, unlike T-REX v4: call `ruleEngine.bindToken(token)`.
- The abstract contract `ERC3643Token` of T-REX v5 can be used to build a token which works with a RuleEngine.
- To use this rule with the complete token, there are two ways, and neither exists in this project: a compliance module for T-REX v5 which calls the rule, or a RuleEngine with the functions `canSpenderCall` and `agentTransferred`, which must call the rules. This RuleEngine must be set with `init`, because `setCompliance` also requires the other interfaces of T-REX v5. Do not only add empty functions `canSpenderCall` and `agentTransferred` to a RuleEngine: forced transfers, recoveries and transfers to another chain would no longer ask the rule.

### Interfaces (ERC-165)

| **Interface** | **ID** | **Used for** |
| :--- | :--- | :--- |
| `IRule` | `0xb1a69752` | Added to a RuleEngine, since v3.0.0-rc7 |
| `IRule` before v3.0.0-rc7 | `0x2497d6cb` | Added to a RuleEngine v3.0.0-rc6 or older. Not tested with these versions |
| `IRuleEngine` | `0x20c49ce7` | Set directly on a CMTAT |
| `IERC1404Extend` | `0x78a8de7d` | Restriction codes and messages |
| `IERC3643Compliance` | `0x3144991c` | Hooks and token binding |
| `IERC7551Compliance` | `0x7157797f` | `canTransferFrom` |

`RuleConditionalTransfer` also supports the interfaces of `AccessControl`, and `RuleConditionalTransferOwnable2Step` those of ERC-173 and `Ownable2Step`.

## Configuration

### Options/Parameters

At the rule issuance, the operator has different options to customize the behavior of the rule.

All these parameters can be updated after deployment.

Each change emits an event.

| **Struct name**      | **Parameter**                      | **Description**                                              |
| :------------------- | :--------------------------------- | :----------------------------------------------------------- |
| `AUTOMATIC_TRANSFER` |                                    | Manage automatic transfer                                    |
|                      | `isActivate`                       | Activate automatic transfer                                  |
|                      | `cmtat`                            | CMTAT token contract                                         |
| `ISSUANCE`           |                                    |                                                              |
|                      | `authorizedMintWithoutApproval`    | Authorize mint without the need of approval                  |
|                      | `authorizedBurnWithoutApproval`    | Authorize burn without the need of approval                  |
| `TIME_LIMIT`         |                                    |                                                              |
|                      | `timeLimitToApprove`               | Time to approve a request(e.g 7 days)                        |
|                      | `timeLimitToTransfer`              | Time to perform a transfer after the approval (e.g 30 days)  |
| `AUTOMATIC_APPROVAL` |                                    |                                                              |
|                      | `isActivate`                       | Activate automatic approval                                  |
|                      | `timeLimitBeforeAutomaticApproval` | Time limit before an approval is “automatically” approved. In this case, it is possible to perform the transfer with a status request to WAITING |

Special values:

- `type(uint256).max` for a time limit means no limit. For `timeLimitBeforeAutomaticApproval`, it means never.
- `timeLimitToApprove = 0`: a request can be approved only in the block of its creation. In practice, the operator can then only refuse it, or replace it with `createTransferRequestWithApproval`. A constructor called with empty options gives this result.
- `timeLimitToTransfer = 0`: an approval is valid only in the block of the approval.
- `timeLimitBeforeAutomaticApproval = 0` with the option activated: each request is approved immediately.
- `AUTOMATIC_TRANSFER` activated with the zero address as `cmtat`: the approvals succeed, but no transfer is performed.

### Automatic approval

Once the delay has passed without an answer:

- the token holder can perform the transfer, without time limit;
- the operator can no longer refuse the request, totally or partially. The call reverts with `RuleConditionalTransfer_AlreadyApprovedAutomatically`;
- an explicit approval, still possible within `timeLimitToApprove` or with `createTransferRequestWithApproval`, does not add a deadline to the transfer. A second `createTransferRequestWithApproval` does, since the request is then no longer waiting;
- the operator can still reset the request with `resetRequestStatus`. This function is meant for exceptional cases, such as a mistake.

A change of the option applies also to the existing requests: if it is deactivated, the requests which are still waiting can be refused again.

If it is activated, or its delay shortened, each request waiting for longer than the new delay is approved immediately, even when it was too late for the operator to approve it. Refuse or reset the old requests which must not be executed before this change.

The answers possible for a request with the status `WAIT`, with `approveTransferRequest` or `approveTransferRequestWithId`:

```mermaid
flowchart TD
    A["Request WAIT"] --> B{"Answer of<br/>the operator"}
    B -->|"approve"| C{"now <= askTime +<br/>timeLimitToApprove?"}
    C -->|"no"| X1["Revert: timeExceeded"]
    C -->|"yes"| D{"Automatic approval<br/>delay passed?"}
    D -->|"no"| E["APPROVED<br/>maxTime = now + timeLimitToTransfer"]
    D -->|"yes"| F["APPROVED<br/>no time limit"]
    B -->|"refuse, or<br/>approve partially"| G{"Automatic approval<br/>delay passed?"}
    G -->|"yes"| X2["Revert:<br/>AlreadyApprovedAutomatically"]
    G -->|"no"| H["DENIED<br/>if partial: new request APPROVED<br/>for partialValue"]
```

### Conditional Whitelist

There is the possibility to add a Rule whitelist. If `from` and `to` are in the whitelist, a CMTAT transfer will be authorized by the rule without an approved requestTransfer.

The function to call is `setConditionalWhitelist`. The zero address removes the whitelist.

- The whitelist is a `RuleWhitelist` from [CMTA/Rules](https://github.com/CMTA/Rules). A deny-list such as `RuleBlacklist` is refused. `RuleReceiverWhitelist` is accepted, because it can not be distinguished from a whitelist, but must not be used here.
- Whoever manages the whitelist can remove the need of an approval between two addresses: this account must be trusted like the rule operator.
- If a request for the same `from`, `to` and `value` is `WAIT`, `APPROVED` or `LOCKED`, the transfer sets it to `EXECUTED`. Otherwise, the request could be used for a second transfer. The same applies to a mint or a burn authorized without approval.

### Automatic transfer after approval

This option, if activated, will perform the transfer if the request is approved by the rule operator.

To perform the transfer, the token holder has to `approve` the rule to spend tokens on their behalf (standard ERC-20 approval). If the allowance or the balance is not sufficient, the request will be approved, but without performing the transfer.

- `cmtat` must be the token which uses this rule. Otherwise, the approval reverts with `RuleConditionalTransfer_ApprovalNotConsumed`.
- If the token refuses the transfer for another reason (token paused, address frozen, balance partially frozen, other rule), the approval reverts, as well as the whole batch which contains it. The token holder chooses the recipient, and can therefore make a batch revert: simulate a batch before sending it, and remove the refused request.
- Deactivate the option before removing the rule from the token. Otherwise, the approvals revert.
- A burn request is approved without performing the burn.

```mermaid
sequenceDiagram
    actor H as Token holder
    actor O as Rule operator
    participant T as CMTAT
    participant E as RuleEngine
    participant R as RuleConditionalTransfer
    H->>T: approve(rule, value)
    H->>R: createTransferRequest(to, value)
    Note over R: WAIT
    O->>R: approveTransferRequest(...) or approveTransferRequestWithId(...)
    Note over R: APPROVED
    alt allowance and balance sufficient
        R->>T: transferFrom(from, to, value)
        T->>E: transferred(rule, from, to, value)
        E->>R: transferred(rule, from, to, value)
        Note over R: EXECUTED
        R-->>E: no revert
        E-->>T: no revert
        Note over T: tokens moved
        T-->>R: true
    else allowance or balance too low
        Note over R: stays APPROVED, no transfer
    end
```

## Schema

The graph and the inheritance are generated from the code with [Surya](https://github.com/Consensys/surya).

### Graph

Calls between the functions of `RuleConditionalTransfer` and of its two parent contracts, which contain the logic of the rule:

![surya_graph_RuleConditionalTransfer](./surya/surya_graph/surya_graph_RuleConditionalTransfer.sol.png)

Detail of `RuleConditionalTransferBase`: token holder, transfer hooks, bindings and views

![surya_graph_RuleConditionalTransferBase](./surya/surya_graph/surya_graph_RuleConditionalTransferBase.sol.png)

Detail of `RuleConditionalTransferOperator`: rule operator and options

![surya_graph_RuleConditionalTransferOperator](./surya/surya_graph/surya_graph_RuleConditionalTransferOperator.sol.png)

### Inheritance

![surya_inheritance_RuleConditionalTransfer](./surya/surya_inheritance/surya_inheritance_RuleConditionalTransfer.sol.png)

### Workflow

#### Status

Each request has a status, which changes regarding the decision of the operator

The default status is `NONE`.

```mermaid
stateDiagram-v2
    [*] --> NONE
    NONE --> WAIT: request by the token holder
    NONE --> APPROVED: created and approved by the operator
    NONE --> LOCKED: created and locked by the operator
    WAIT --> APPROVED: approved by the operator
    WAIT --> DENIED: refused by the operator
    WAIT --> EXECUTED: transfer, approved automatically or exempt
    WAIT --> NONE: cancelled or reset
    APPROVED --> EXECUTED: transfer
    APPROVED --> WAIT: new request, approval lost
    APPROVED --> NONE: cancelled or reset
    LOCKED --> EXECUTED: transfer
    LOCKED --> NONE: reset, or cancelled after the deadline
    LOCKED --> WAIT: new request after the deadline
    LOCKED --> LOCKED: deadline changed by the operator
    DENIED --> NONE: reset by the operator
    EXECUTED --> WAIT: new request
```

Three functions of the operator are not limited to the arrows above:

- `createTransferRequestWithApproval` sets the status to `APPROVED`, whatever the previous status, except a `LOCKED` request before its deadline;
- `createTransferRequestWithLockedApproval` sets the status to `LOCKED`, whatever the previous status;
- `resetRequestStatus` sets the status to `NONE`, whatever the previous status.

A new request of the token holder with the status `WAIT` keeps this status, with a new delay. An approval which has expired keeps the status `APPROVED` or `LOCKED`, but the transfer is refused.

#### State machine with the effect of time

The status is only updated by a transaction. When a time limit passes, the status stays the same but the possible actions change. `WAIT`, `APPROVED` and `LOCKED` are therefore divided here into several states:

```mermaid
stateDiagram-v2
    state "WAIT, can be approved" as W1
    state "WAIT, too late to approve" as W2
    state "WAIT, approved automatically" as W3
    state "APPROVED, valid" as A1
    state "APPROVED, expired" as A2
    state "LOCKED, valid" as L1
    state "LOCKED, expired" as L2
    [*] --> W1: request by the token holder
    [*] --> A1: created and approved by the operator
    [*] --> L1: created and locked by the operator
    W1 --> W2: time, timeLimitToApprove
    W2 --> W3: time, automatic approval
    W1 --> A1: approved by the operator
    W1 --> DENIED: refused by the operator
    W2 --> DENIED: refused by the operator
    A1 --> A2: time, maxTime
    L1 --> L2: time, deadline
    L2 --> L1: changeLockDeadline
    W3 --> EXECUTED: transfer
    A1 --> EXECUTED: transfer
    L1 --> EXECUTED: transfer
```

The diagram shows the usual path, with an automatic approval delay longer than `timeLimitToApprove`. With a shorter delay, a request goes directly from the first state to *approved automatically*. Without automatic approval, it stays *too late to approve*.

An approval, a transfer and a lock are still valid at the exact second of their limit. The automatic approval starts at the exact second of its delay.

The table gives the result of each action, for a transfer which calls the rule and needs an approval. *Approve* and *refuse* concern the whole amount. *No* means that the transaction reverts and changes nothing.

| **State** | **Transfer** | **Holder: request** | **Holder: cancel** | **Operator: approve** | **Operator: refuse** |
| :--- | :--- | :--- | :--- | :--- | :--- |
| NONE | No | WAIT | No | No | No |
| WAIT, can be approved | No | WAIT, new delay | NONE | APPROVED (1) | DENIED |
| WAIT, too late to approve | No | WAIT, new delay | NONE | No | DENIED |
| WAIT, approved automatically | EXECUTED | WAIT, new delay | NONE | No (2) | No |
| APPROVED, valid | EXECUTED | WAIT | NONE | No | No |
| APPROVED, expired | No | WAIT | NONE | No | No |
| LOCKED, valid | EXECUTED | No | No | No | No |
| LOCKED, expired | No | WAIT | NONE | No | No |
| DENIED | No | No | No | No | No |
| EXECUTED | No | WAIT | No | No | No |

(1) `EXECUTED` if the [automatic transfer](#automatic-transfer-after-approval) is active, with a sufficient allowance and balance.

(2) Possible if `timeLimitToApprove` has not passed yet, which requires an automatic approval delay no longer than this limit. The approval then has no deadline, and (1) applies too.

A [partial approval](#partial-approval) refuses the initial request, then creates another one as `createTransferRequestWithApproval` does. It is therefore also possible when it is too late to approve.

The other actions have the same result in almost every state:

- `resetRequestStatus`: `NONE`, from every state, if the request has already been created;
- `createTransferRequestWithLockedApproval`: `LOCKED`, from every state;
- `createTransferRequestWithApproval`: `APPROVED`, from every state except `LOCKED` before its deadline;
- `changeLockDeadline`: `LOCKED`, only from `LOCKED`, expired or not;
- a transfer which does not need an approval (whitelist, mint or burn option): always authorized by this rule. The request becomes `EXECUTED` if it is `WAIT`, `APPROVED` or `LOCKED`, expired or not. Otherwise it does not change.

`setTimeLimit` and `setAutomaticApproval` apply to the requests which are already waiting: a change of these options can move them from one state `WAIT` to another, in both directions.

These properties follow from the table:

- Without exemption, a transfer of a non-zero amount which calls the rule is possible only after an approval, explicit or automatic, and uses it: the same transfer needs a new approval. A [forced transfer](#forced-transfer) of the CMTAT does not call the rule, and leaves the approval open.
- Before its deadline, only a transfer or the operator can end a locked approval.
- `DENIED` is the only status which the token holder can never leave alone. A locked approval blocks them only until its deadline, which the operator chooses and can extend.
- No request is blocked forever: the operator can reset it from every state.

#### With the CMTAT

```mermaid
sequenceDiagram
    actor H as Token holder
    actor O as Rule operator
    participant T as CMTAT
    participant E as RuleEngine
    participant R as RuleConditionalTransfer
    H->>R: 1. createTransferRequest(to, value)
    O->>R: 2. approveTransferRequest(...) or approveTransferRequestWithId(...)
    H->>T: 3. transfer(to, value)
    T->>E: 3a. transferred(from, to, value)
    E->>R: 3b. transferred(from, to, value)
    alt transfer approved
        R-->>E: 3c. no revert
        E-->>T: 3d. no revert
        Note over T: 3e. perform the transfer
    else transfer not approved
        R--xE: 3c. revert InvalidTransfer
        E--xT: 3d. revert
        T--xH: 3e. the whole transaction reverts
    end
```

With `transferFrom`, the CMTAT also gives the spender: `transferred(spender, from, to, value)`. The rule ignores it.

#### With Storage

```mermaid
sequenceDiagram
    actor H as Token holder
    actor O as Rule operator
    participant T as CMTAT
    participant E as RuleEngine
    participant R as RuleConditionalTransfer
    participant S as Rule storage
    H->>R: 1. createTransferRequest(to, value)
    R->>S: 1b. create or update the request, WAIT
    O->>R: 2. approveTransferRequest(...) or approveTransferRequestWithId(...)
    R->>S: 2b. update the request, APPROVED
    H->>T: 3. transfer(to, value)
    T->>E: 3a. transferred(from, to, value)
    E->>R: 3b. transferred(from, to, value)
    R->>S: 3c. update the request, EXECUTED
    R-->>E: 3d. no revert
    E-->>T: 3e. no revert
    Note over T: 3f. perform the transfer
```

#### Check during a transfer

`transferred` applies these checks in this order. The views `detectTransferRestriction` and `canTransfer` give the same answer without changing the request, but return the code 85 if nothing is bound to the rule.

```mermaid
flowchart TD
    A["transferred(from, to, value)"] --> B{"Caller bound<br/>to the rule?"}
    B -->|"no"| X1["Revert:<br/>TransferExecutorUnauthorized"]
    B -->|"yes"| C{"value = 0?"}
    C -->|"yes"| OK["Authorized,<br/>request unchanged"]
    C -->|"no"| D{"Exempt?<br/>whitelist, mint or burn option"}
    D -->|"yes"| W{"Request WAIT,<br/>APPROVED or LOCKED?"}
    W -->|"no"| OK
    W -->|"yes"| EX["Authorized,<br/>request EXECUTED"]
    D -->|"no"| F{"Status?"}
    F -->|"APPROVED<br/>or LOCKED"| G{"now <= maxTime?"}
    G -->|"yes"| EX
    G -->|"no"| X2["Revert:<br/>InvalidTransfer, code 46"]
    F -->|"WAIT"| I{"Automatic approval active<br/>and delay passed?"}
    I -->|"yes"| EX
    I -->|"no"| X2
    F -->|"NONE, DENIED<br/>or EXECUTED"| X2
```

## Request

- Each request has a status and a list of corresponding attributes.

### Status

| **Status** | **Description**                                              |
| :--------- | :----------------------------------------------------------- |
| NONE       | Default status \|\| the request has been reset by an operator \|\| the request has been cancelled by the token holder. |
| WAIT       | The request is waiting for an approval                       |
| APPROVED   | The request has been approved                                |
| DENIED     | The request has been denied                                  |
| EXECUTED   | The request has been executed, which means a successful CMTAT transfer |
| LOCKED     | The request has been approved, and the token holder can not cancel or replace it before `maxTime`. See [Locked approval](#locked-approval) |

 

### Attributes

| Name      | **Description**                                              |
| :-------- | :----------------------------------------------------------- |
| `key`     | Each request is identified with three elements: `from`, address `to` and `value`.  From these three elements, a `key` is computed with the one-way hash function *Keccak-256.* |
| `id`      | Each request has a unique identifier. Starts from zero       |
| `from`    | Token holder                                                 |
| `to`      | Token receiver                                               |
| `value`   | `value` amount of tokens to transfer                         |
| `askTime` | Date when the request was created by the token holder (`uint64`) |
| `maxTime` | Date limit to perform the transfer after approval (`uint64`). `type(uint64).max` means no limit |
| `status`  | `request status`                                             |

`askTime`, `maxTime` and `status` are stored together in one storage slot, because creating or approving a request writes two of them. Writing a new slot is one of the most expensive operations of the EVM: compared with three separate slots, this saves about 24,000 gas for a new request, and as much for its approval.

- A `uint64` is large enough for a date in seconds: it covers about 584 billion years. The time limits of the options are still `uint256`, and a later deadline is reduced to `type(uint64).max`, which means no limit.
- For the applications, nothing changes when they read a request: the ABI encodes a `uint64` on 32 bytes, like a `uint256`. Only the value for "no limit" is different.

### Initiate by the token holder(sender)

1. The sender calls the contract rule to perform a request of transfer under the form of

"to | value"

=> Status Wait

2. The rule operator has to validate the request

"sender, recipient, amount, date"

=> Status Approved

3. The sender then makes the transfer by calling the corresponding function from the CMTAT.

a. Before performing the transfer, the CMTAT calls the RuleEngine. The RuleEngine checks the request by calling the corresponding rule

 => if the request is valid, the status of the transferRequest is set to `Executed`. Otherwise, the rule reverts with `RuleConditionalTransfer_InvalidTransfer`, and the whole transfer with it.

The rest of the transaction is performed inside the CMTAT.

=> Status Executed

### Initiate by the operator

1. The rule operator creates and validates the request : `from | to | value`

=> Status Approved

2. The token holder then makes the transfer by calling the corresponding function from the CMTAT

=> Status Executed

### Partial approval

The operator can approve a smaller amount than the one requested, with `approveTransferRequest` and `partialValue`. The initial request is denied, and a new request is created for `partialValue`, already approved. `timeLimitToApprove` and the automatic transfer do not apply to a partial approval. This is also the case if `partialValue` is equal to the amount requested: use zero for a total approval.

### Amount of zero

A transfer of zero token is always authorized and does not change any request, as required by ERC-20. A request for an amount of zero is rejected.

### Batch

A batch reverts entirely if one of its requests can not be processed, for example if the token holder has cancelled it in the meantime or if it can no longer be refused. Send the refusals well before the delay of the automatic approval.

### Forced transfer

The CMTAT does not call the rule for a `forcedTransfer` or a `forcedBurn`. An open request for the same `from`, `to` and `value` stays open, a locked approval included: reset it with `resetRequestStatus` if it must not be used anymore.

### Locked approval

A token holder can cancel an approved request, or lose the approval by creating the request again. This is a problem if the operation is imposed on them and the token asks the rule: a burn, or the forced transfer of an ERC-3643 token.

`createTransferRequestWithLockedApproval(keyElement, deadline)` creates an approved request which the holder can not cancel or replace until `deadline` included, unless the operator changes it. Only these events end the lock:

- the transfer, which uses the approval as usual;
- `resetRequestStatus`, called by the operator;
- the deadline. The holder can then cancel the request or create it again.

An ordinary approval of the same `from`, `to` and `value` reverts with `RequestLocked` until the deadline, also when it comes from a partial approval.

To change the deadline, call `changeLockDeadline(requestId, deadline)`. Do not create the locked approval again: if the transfer has been made just before, the new approval authorizes a second one. `changeLockDeadline` reverts in this case, because the request is no longer `LOCKED`. It can also extend a lock after its deadline, as long as the holder has not cancelled the request or created it again.

To release the holder immediately, or after a [forced transfer](#forced-transfer) which did not call the rule, call `resetRequestStatus` instead.

A locked approval also replaces an automatic approval, which had no deadline: after the deadline of the lock, the holder must create the request again.

It also replaces a refusal: after the deadline, the holder can create again a request which was `DENIED`, and it can then be approved automatically if this option is active. Refuse it again if needed.

`deadline` is a timestamp in seconds. It can not be in the past, or be `type(uint64).max` (no limit). `timeLimitToTransfer` and the automatic transfer do not apply.

**The lock protects the approval, not the balance.** A holder who is not frozen can still spend their tokens with another authorized transfer, or make this exact transfer themselves. To impose an operation:

1. freeze the address of the holder on the token;
2. create the locked approval;
3. execute the forced transfer or the burn.

If the same account, for example a multisig, is the rule operator and can also force the transfer or burn on the token, an ordinary approval is enough: send the approval and the operation in a single transaction, so that the holder can not act in between.

### Reading the requests

- `getRequestTrade(from, to, value)` returns one request. With an id, use `transferRequests(IdToKey(requestId))`.
- The status alone does not say if the transfer is possible now: a request approved automatically stays `WAIT`, and an expired approval stays `APPROVED` or `LOCKED`. Use `canTransfer`, or compare the current time with `askTime + timeLimitBeforeAutomaticApproval` (`WAIT`, if the automatic approval is active) or `maxTime` (`APPROVED` and `LOCKED`).
- `getRequestByStatus(APPROVED)` does not return the locked approvals: ask for `LOCKED` too.
- `getRequestByStatus(status)` loops over all the requests. Since anyone can create a request, it can become too expensive for a node: use `getRequestByStatusInRange(status, start, end)`, where `end` is excluded, or the events.

### Checking a transfer before sending it

The views `detectTransferRestriction`, `detectTransferRestrictionFrom`, `canTransfer` and `canTransferFrom` give the answer of the rule for a transfer done now.

- Call them on the token rather than on the rule, to include the checks of the token and of the other rules. A RuleEngine returns the first code different from zero, so the code depends on the order of the rules.
- For a mint or a burn, call `canTransfer` or `canTransferFrom` on the token, with the zero address as `from` or `to`. `detectTransferRestriction` of the CMTAT is meant for transfers only.
- The answer can change before the transaction is executed, for example if the time limit is reached.

## Functions

The functions of a RuleEngine or a token (`transferred`, `created`, `destroyed`) are not listed, since only the bound contracts can call them.

### Token holder

| **Function** | **Description** |
| :--- | :--- |
| `createTransferRequest(to, value)` | Create a request, or renew it. Use the zero address as `to` to request a burn |
| `cancelTransferRequest(requestId)` | Cancel your own request, if it is `WAIT`, `APPROVED`, or `LOCKED` after its deadline |
| `createTransferRequestBatch`, `cancelTransferRequestBatch` | Batch versions |

### Rule operator

| **Function** | **Description** |
| :--- | :--- |
| `approveTransferRequest(keyElement, partialValue, isApproved)` | Approve or refuse a request identified by `from`, `to` and `value` |
| `approveTransferRequestWithId(requestId, isApproved)` | Approve or refuse a request identified by its id |
| `createTransferRequestWithApproval(keyElement)` | Create a request already approved. The automatic transfer does not apply |
| `createTransferRequestWithLockedApproval(keyElement, deadline)` | Create a request already approved, which the holder can not cancel or replace before the deadline. See [Locked approval](#locked-approval) |
| `changeLockDeadline(requestId, deadline)` | Change the deadline of a locked approval. Reverts if the request is no longer `LOCKED` |
| `resetRequestStatus(requestId)` | Set the status to `NONE` |
| `approveTransferRequestBatch`, `approveTransferRequestBatchWithId`, `createTransferRequestWithApprovalBatch`, `createTransferRequestWithLockedApprovalBatch`, `resetRequestStatusBatch` | Batch versions |
| `setIssuanceOptions`, `setTimeLimit`, `setAutomaticApproval`, `setAutomaticTransfer` | Change the [options](#optionsparameters) |
| `setConditionalWhitelist(whitelist)` | Set or remove the [conditional whitelist](#conditional-whitelist) |

### Compliance manager

| **Function** | **Description** |
| :--- | :--- |
| `bindToken(token)`, `unbindToken(token)` | Manage the token which calls the rule directly |
| `bindRuleEngine(ruleEngine)`, `unbindRuleEngine()` | Manage the RuleEngine which calls the rule |

### Views

| **Function** | **Description** |
| :--- | :--- |
| `getRequestTrade`, `getRequestByStatus`, `getRequestByStatusInRange` | See [Reading the requests](#reading-the-requests) |
| `requestId()` | Number of requests created, which is also the next id |
| `options()`, `whitelistConditionalTransfer()` | Current configuration |
| `ruleEngine()`, `getTokenBound()`, `isTransferExecutor(caller)` | Current bindings |
| `version()` | Version of the rule |

### Events

| **Event** | **Emitted when** |
| :--- | :--- |
| `transferWaiting` | A token holder creates or renews a request |
| `transferApproved` | A request is approved by the operator. No event is emitted when the delay of the automatic approval is reached |
| `transferLocked` | The operator creates a locked approval, or changes its deadline. `transferApproved` is not emitted |
| `transferDenied` | A request is refused, also with a partial approval |
| `transferReset` | A request is cancelled by the token holder or reset by the operator |
| `transferProcessed` | A transfer sets the request to `EXECUTED` |
| `IssuanceOptionsUpdated`, `TimeLimitUpdated`, `AutomaticApprovalUpdated`, `AutomaticTransferUpdated`, `WhitelistConditionalTransfer` | The configuration changes |
| `RuleEngineBound`, `RuleEngineUnbound`, `TokenBound`, `TokenUnbound` | A binding changes |

The six events on requests have the same parameters: `key`, `from`, `to`, `value` and `id`. `transferLocked` also has the `deadline`.

### Main errors

| **Error** (prefix `RuleConditionalTransfer_`) | **Meaning** |
| :--- | :--- |
| `InvalidTransfer(rule, from, to, value, code)` | The transfer has no valid approved request |
| `TransferExecutorUnauthorized(account)` | The caller is not bound to the rule: check the [bindings](#bindings) |
| `Wrong_Status` | The request does not have the status required, for example it has already been answered |
| `timeExceeded` | The time limit to approve the request has passed |
| `AlreadyApprovedAutomatically` | The delay of the automatic approval has passed: the request can no longer be refused |
| `TransferDenied` | The token holder asks again for a refused request. The operator must reset it first |
| `RequestLocked(id)` | The operator has locked this approval, and its deadline has not passed |
| `InvalidDeadline(deadline)` | The deadline of a locked approval is in the past, or has no limit |
| `ApprovalNotConsumed(token, from, to, value)` | Automatic transfer: the token did not call the rule |
| `InvalidWhitelist(whitelist)` | The address is not a whitelist from CMTA/Rules |
| `ZeroValueNotAllowed` | A request for an amount of zero is rejected |

## Restriction codes

| **Code** | **Meaning** |
| :------- | :---------- |
| 46 | The request is not approved. Same code and same message as `RuleConditionalTransferLight` from CMTA/Rules |
| 85 | The rule is not bound to a token or a RuleEngine |

The codes of the other rules are in the [code list](./codelist.md).

## Access Control

The default admin is the address put in argument(`admin`) inside the constructor. It is set in the constructor when the contract is deployed.

| Name                                    | Description                                                  |
| --------------------------------------- | ------------------------------------------------------------ |
| DEFAULT_ADMIN_ROLE                      | Manage all the roles, and has all of them implicitly: `getRoleMember` does not list the admin for a role which was not granted explicitly |
| RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE | Approve, deny and reset the requests, manage the options and the whitelist. Functions defined in the contract `RuleConditionalTransferOperator` |
| COMPLIANCE_MANAGER_ROLE                 | Manage the bindings: `bindToken`, `unbindToken`, `bindRuleEngine`, `unbindRuleEngine` |

With `RuleConditionalTransferOwnable2Step`, the owner can call all these functions. The ownership moves in two steps: `transferOwnership`, then `acceptOwnership` by the new owner.

No role allows an account to call `transferred`, `created` or `destroyed`: only the bound contracts can.

### Trust model

- **Rule operator**: decides which transfers are possible. This account can not move tokens, except with the automatic transfer, which only applies to a transfer requested by the token holder, within the allowance given to the rule.
- **Compliance manager**: decides which contract can use the approvals. A wrong binding blocks the token.
- **Manager of the conditional whitelist**: can remove the need of an approval between two addresses.
- **RuleEngine, token and whitelist**: trusted contracts. If the whitelist reverts, the transfers revert too.

During a transfer, the rule only updates its own storage and reads the whitelist with view calls. This is required by the CMTAT, because several of its versions have no reentrancy guard around this call.

## Gasless support (ERC-2771)

The token holder and the operator can use the rule without paying the gas, through the forwarder set in the constructor. It can not be changed: to replace it, deploy a new rule.

- The forwarder is trusted: it can act for any address, including the admin and the operator. Use one which verifies the signatures, such as `ERC2771Forwarder` from OpenZeppelin, or the zero address if the feature is not needed.
- The forwarder can not act as the token or the RuleEngine: the transfer hooks check `msg.sender` directly.

## Time Condition

- Once a request is `Approved`, the token holder has a date limit (e.g. 7 days) to perform the transfer. After that, they have to begin the whole process again. This parameter can be changed by the rule operator.
- Once a request is created `Wait`, the operator has a date limit (e.g. 7 days) to  approve the transfer. After that, the token holder has to begin the whole process again. This parameter can be changed by the rule operator.

## FAQ

> With transferFrom, what is the corresponding workflow ?

With `transferFrom`, the spender, who has the allowance from the token holder, is not part of the Vinkulierung workflow. Thus, a valid request for “from, to, value” has to exist.

There is no control performed on the sender of the `transferFrom` call

> Can I create several transfer requests with the same value/amount?

No, it is not possible since each request has a key under the form of 

`hash(from, to, value)`

> Can an approval of 100 be used for a transfer of 60, or for two transfers of 50?

No. The amount must be the same as in the request.

> Who can request a mint?

Only the rule operator, with `createTransferRequestWithApproval` and the zero address as `from`. A token holder can only create a request for their own tokens.

> Why does each transfer revert although `canTransfer` returns true?

The binding is probably wrong, see the [checks after the deployment](#deployment-steps).

> Can several tokens use the same rule?

No, see [Bindings](#bindings). Deploy one rule, and one RuleEngine, for each token.

## Security

> **Note:** This project has not undergone an audit and is provided as-is without any warranties.

The static analysis of v0.3.0 gives no result which requires a change:

| **Tool** | **Results** | **Report** |
| :------- | :---------- | :--------- |
| [Slither](https://github.com/crytic/slither) 0.11.6 | 1 High (false positive), 1 Medium (false positive), 12 Low, 18 Informational | [Report](./security/audits/tools/v0.3.0/slither-report.md), [assessment](./security/audits/tools/v0.3.0/slither-report-feedback.md) |
| [Aderyn](https://github.com/Cyfrin/aderyn) 0.6.5 | 2 High (false positives), 7 Low | [Report](./security/audits/tools/v0.3.0/aderyn-report.md), [assessment](./security/audits/tools/v0.3.0/aderyn-report-feedback.md) |

A [code quality review](./security/audits/tools/v0.3.0/CLAUDE_ANALYSIS.md) of v0.3.0 was made with Claude Code. It is not a security audit.

The tests cover 98% of the lines and all the branches, see the [coverage report](./coverage/coverage/index.html). The main properties are also proved, see [Formal verification](#formal-verification).

To report a vulnerability, follow the [security policy of the CMTAT](https://github.com/CMTA/CMTAT/blob/master/SECURITY.md).

## Formal verification

The main properties of the rule are proved with [Halmos](https://github.com/a16z/halmos), for both versions of the contract. Contrary to a test, a proof covers all the accounts, amounts, dates and options at once. The main results are:

- A transfer passes if and only if it has a valid approval or an exemption, and the views give the same answer.
- Without an exemption, an approval is used only once, not after its deadline, and only by the bound token or the bound RuleEngine.
- Only the operator can approve a request. The token holder can only create it or cancel it, and can not change a locked approval before its deadline.
- Only the operator changes the options, and only the compliance manager or the owner changes the bindings.
- Each function on a request passes under exact conditions, with the expected status and dates, and does not change the other requests.

These proofs have limits: batches of two elements, a model of the token for the automatic transfer, and assumptions for the calls relayed by a forwarder. The CMTAT and the RuleEngine are not verified. They do not replace a security audit.

The document [Formal verification](./formal-verification.md) lists each property, the assumptions, the limits and the commands to run the proofs.

## References

- [CMTA/CMTAT](https://github.com/CMTA/CMTAT/tree/v3.3.0): token, and its [integration of a RuleEngine](https://github.com/CMTA/CMTAT/blob/v3.3.0/doc/technical/ruleengine-integration.md)
- [CMTA/RuleEngine](https://github.com/CMTA/RuleEngine/tree/v3.0.0-rc7), and its [guide with a CMTAT](https://github.com/CMTA/RuleEngine/blob/v3.0.0-rc7/doc/technical/RuleEngine-with-CMTAT.md)
- [CMTA/Rules](https://github.com/CMTA/Rules/tree/v0.7.0), and its [comparison of the rules](https://github.com/CMTA/Rules/blob/v0.7.0/doc/technical/guides/RULE_SEMANTICS.md)
- [Taurus - Token Transfer Management: How to Apply Restrictions with CMTAT and ERC-1404](https://www.taurushq.com/blog/token-transfer-management-how-to-apply-restrictions-with-cmtat-and-erc-1404/)

## Development

Parts of this project were written with the help of AI coding assistants, principally **Claude Code** (Anthropic).

## Intellectual property

The code is released under the [Mozilla Public License 2.0](../LICENSE.md).
