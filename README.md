# Rule ConditionalTransfer

> This repository includes the rule RuleConditionalTransfer for CMTAT and RuleEngine
>
> This repository is currently under development 

- The RuleEngine is an external contract used to apply transfer restrictions to another contract such as a CMTAT or ERC-3643 tokens. Acting as a controller, it can call different contract rules and apply these rules on each transfer.
- Rules: 
  - There are two types of rules in our RuleEngine implementation: validation and operation rules.
  - Validation rules are read-only rules. These rules cannot update the state of the blockchain during a transfer call; they can only read information from the blockchain.
  - The second type of rules, known as operation rules, can also modify the state of the blockchain (write) during a transfer call. 

[TOC]



## Rules details

### Operation rule

For the moment, there is only one operation rule available: ConditionalTransfer.

Currently, we only have one operation rule: *ConditionalTransfer*. This rule requires that transfers must be approved before being executed by the token holders. During the transfer call, the rule will check if the transfer has been approved. If it has, the approval will be removed since the transfer has been processed, applying a write operation on the blockchain.

#### Conditional transfer

This rule requires that transfers be approved by the token holders before being executed.

Initially, this rule was designed to implement a specific requirement in Swiss law (Vinkulierung), but it has since been generalized to be more flexible.

According to Swiss law, if a transfer is not approved or denied within three months, the request is considered approved. This option can be activated by setting the option AUTOMATIC_APPROVAL in the rule.

We have added another option, not required by Swiss law, to automatically perform a transfer if the transfer request is approved. This option can be activated by setting the option AUTOMATIC_TRANSFER in the rule.

Reference: [Taurus - Token Transfer Management: How to Apply Restrictions with CMTAT and ERC-1404](https://www.taurushq.com/blog/token-transfer-management-how-to-apply-restrictions-with-cmtat-and-erc-1404/)

## Dependencies

The toolchain includes the following components, where the versions are the latest ones that we tested:

| **Component** | **Version** |
| :------------ | :---------- |
| Solidity | 0.8.39, EVM version *osaka* |
| [CMTAT](https://github.com/CMTA/CMTAT) | [v3.3.0](https://github.com/CMTA/CMTAT/releases/tag/v3.3.0), also tested with [v3.0.0](https://github.com/CMTA/CMTAT/releases/tag/v3.0.0) |
| [RuleEngine](https://github.com/CMTA/RuleEngine) | [v3.0.0-rc7](https://github.com/CMTA/RuleEngine/releases/tag/v3.0.0-rc7) |
| [Rules](https://github.com/CMTA/Rules) | [v0.7.0](https://github.com/CMTA/Rules/releases/tag/v0.7.0) |
| OpenZeppelin Contracts and Contracts Upgradeable | [v5.7.0](https://github.com/OpenZeppelin/openzeppelin-contracts/releases/tag/v5.7.0) |
| forge-std | [v1.18.0](https://github.com/foundry-rs/forge-std/releases/tag/v1.18.0) |
| Foundry | v1.5.0 |
| Hardhat | v2.30 |

Check that the target chain supports the EVM version *osaka*. Otherwise, change `evm_version` in `foundry.toml` and `evmVersion` in `hardhat.config.js`.

The RuleEngine is an external contract used to apply transfer restrictions to another contract, initially the CMTAT. Acting as a controller, it can call different contract rules and apply these rules on each transfer.



This page describes a Conditional Transfer implementation. This rule requires that transfers have to be approved before being executed by the token holders.

In the Swiss law, this rule allows to implement a specific restriction called *Vinkulierung*.



## Introduction

The ConditionalTransfer rule is an operation rule: it updates its own storage during a transfer. It can be used behind a [RuleEngine](https://github.com/CMTA/RuleEngine), or set directly on a CMTAT.

Two versions can be deployed. They have the same behavior and the same constructor parameters:

| **Contract** | **Access control** |
| :----------- | :----------------- |
| `RuleConditionalTransfer` | Roles (OpenZeppelin `AccessControl`) |
| `RuleConditionalTransferOwnable2Step` | One owner, transferred in two steps (OpenZeppelin `Ownable2Step`) |

Why use a dedicated rule instead of directly implementing the solution directly in the CMTAT ?

1. This feature is not a standard features common to all tokens. 
2. The CMTAT is curently too “heavy” and its contract code size is close to the maximum size limit (if the snapshot module is included), it is not possible to include new features inside.
3. With the new version of the RuleEngine, it is now possible to update the storage of a rule during a transfer call from the CMTAT by using an operation rule.

### Swiss Law requirement

- The Swiss law defines that if the transfer is not approved or denied within three months, the request is considered as approved.

This option can be activated by setting the option `AUTOMATIC_APPROVAL` in the rule

- Not required by the Swiss Law, but upon request, we have also added the option to perform automatically a transfer if the transfer request is approved.

This option can be activated by setting the option `AUTOMATIC_TRANSFER` in the rule.

## Installation of the rule

The rule accepts a call to `transferred` only from the contracts bound to it. The choice depends on who calls the rule:

| **Topology** | **Steps** |
| :----------- | :-------- |
| Behind a RuleEngine | `rule.bindRuleEngine(ruleEngine)` (or put the engine in the constructor), `ruleEngine.addRule(rule)`, `token.setRuleEngine(ruleEngine)` |
| Directly on the token | `rule.bindToken(token)`, `token.setRuleEngine(rule)` |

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

- Behind a RuleEngine, `bindRuleEngine` is mandatory and `bindToken` is not needed, even with the automatic transfer.
- After the deployment, check that `rule.isTransferExecutor(caller)` returns true, where `caller` is the RuleEngine in the first case and the token in the second one. With the wrong binding, every transfer reverts, but `canTransfer` can not detect it.
- Without any binding, the rule returns the code 85 for every transfer.
- **One rule serves one token.** A request does not contain the address of the token: use a RuleEngine which serves only one token.
- Prefer a new rule to a rebinding. To rebind anyway: reset the requests with the status `WAIT` and `APPROVED`, remove both bindings (`unbindToken`, `unbindRuleEngine`) and update the automatic transfer option. Removing a binding does not clear the requests.

## Configuration

### Options/Parameters

At the rule issuance, the operator has different options to customize the behavior of the rule.

All these parameters can be updated after deployment.

Each change emits an event.

| **Struct name**      | **Parameter**                      | **Description**                                              |
| :------------------- | :--------------------------------- | :----------------------------------------------------------- |
| `AUTOMATIC_TRANSFER` |                                    | Manage automatic transfer                                    |
|                      | `isActivate`                       | Activate automatic transfer                                  |
|                      | cmtat                              | CMTAT token contract                                         |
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
- `timeLimitToTransfer = 0`: an approval is valid only in the block of the approval.
- `timeLimitBeforeAutomaticApproval = 0` with the option activated: each request is approved immediately.

### Automatic approval

Once the delay has passed without an answer:

- the token holder can perform the transfer, without time limit;
- the operator can no longer refuse the request, totally or partially. The call reverts with `RuleConditionalTransfer_AlreadyApprovedAutomatically`;
- an explicit approval, still possible within `timeLimitToApprove` or with `createTransferRequestWithApproval`, does not add a deadline to the transfer. A second `createTransferRequestWithApproval` does, since the request is then no longer waiting;
- the operator can still reset the request with `resetRequestStatus`. This function is meant for exceptional cases, such as a mistake.

A change of the option applies also to the existing requests: if it is deactivated, the requests which are still waiting can be refused again.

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

There is the possibility to add a Rule whitelist. If `from`and `to` are in the whitelist, a CMTAT transfer will be authorized by the rule without an approved requestTransfer.

The function to call is `setConditionalWhitelist`. The zero address removes the whitelist.

- The whitelist is a `RuleWhitelist` from [CMTA/Rules](https://github.com/CMTA/Rules). A deny-list such as `RuleBlacklist` is refused. `RuleReceiverWhitelist` is accepted, because it can not be distinguished from a whitelist, but must not be used here.
- Whoever manages the whitelist can remove the need of an approval between two addresses: this account must be trusted like the rule operator.
- If a request for the same `from`, `to` and `value` is `WAIT` or `APPROVED`, the transfer sets it to `EXECUTED`. Otherwise, the request could be used for a second transfer. The same applies to a mint or a burn authorized without approval.

### Automatic transfer after approval

This option, if activated, will perform the transfer if the request is approved by the rule operator.

To perform the transfer, the token holder has to `approve` the rule to spend tokens on his behalf (standard ERC-20 approval). If the allowance or the balance is not sufficient, the request will be approved, but without performing the transfer.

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

### Graph

![surya_graph_Blacklist](./doc/surya/surya_graph/surya_graph_RuleConditionalTransfer.sol.png)

### Inheritance

![surya_inheritance_RuleWhitelistWrapper.sol](./doc/surya/surya_inheritance/surya_inheritance_RuleConditionalTransfer.sol.png)

### Workflow

#### Status

Each request has a status, which changes regarding the decision of the operator

The default status is `NONE`.

```mermaid
stateDiagram-v2
    [*] --> NONE
    NONE --> WAIT: request by the token holder
    NONE --> APPROVED: created and approved by the operator
    WAIT --> APPROVED: approved by the operator
    WAIT --> DENIED: refused by the operator
    WAIT --> EXECUTED: transfer, approved automatically or exempt
    WAIT --> NONE: cancelled or reset
    APPROVED --> EXECUTED: transfer
    APPROVED --> WAIT: new request, approval lost
    APPROVED --> NONE: cancelled or reset
    DENIED --> NONE: reset by the operator
    EXECUTED --> WAIT: new request
```

Two functions of the operator are not limited to the arrows above:

- `createTransferRequestWithApproval` sets the status to `APPROVED`, whatever the previous status;
- `resetRequestStatus` sets the status to `NONE`, whatever the previous status.

A new request of the token holder with the status `WAIT` keeps this status, with a new delay. An approval which has expired keeps the status `APPROVED`, but the transfer is refused.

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
    D -->|"yes"| W{"Request WAIT<br/>or APPROVED?"}
    W -->|"no"| OK
    W -->|"yes"| EX["Authorized,<br/>request EXECUTED"]
    D -->|"no"| F{"Status?"}
    F -->|"APPROVED"| G{"now <= maxTime?"}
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

 

### Attributes

| Name      | **Description**                                              |
| :-------- | :----------------------------------------------------------- |
| `key`     | Each request is identified with three elements: `from`, address `to` and `value`.  From these three elements, a `key` is computed with the one-way hash function *Keccak-256.* |
| `id`      | Each request has a unique identifier. Starts from zero       |
| `from`    | Token holder                                                 |
| `to`      | Token receiver                                               |
| `valu`e   | `value` amount of tokens to transfer                         |
| `askTime` | Date where the request has been created by the token holder  |
| `maxTime` | date limit to perform the transfer after approval            |
| `status`  | `request status`                                             |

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

The operator can approve a smaller amount than the one requested, with `approveTransferRequest` and `partialValue`. The initial request is denied, and a new request is created for `partialValue`, already approved. `timeLimitToApprove` and the automatic transfer do not apply to a partial approval.

### Amount of zero

A transfer of zero token is always authorized and does not change any request, as required by ERC-20. A request for an amount of zero is rejected.

### Batch

A batch reverts entirely if one of its requests can not be processed, for example if the token holder has cancelled it in the meantime or if it can no longer be refused. Send the refusals well before the delay of the automatic approval.

### Forced transfer

The CMTAT does not call the rule for a `forcedTransfer`. An open request for the same `from`, `to` and `value` stays open: reset it with `resetRequestStatus` if it must not be used anymore.

### Reading the requests

- `getRequestTrade(from, to, value)` returns one request.
- `getRequestByStatus(status)` loops over all the requests. Since anyone can create a request, it can become too expensive for a node: use `getRequestByStatusInRange(status, start, end)`, where `end` is excluded, or the events.

## Restriction codes

| **Code** | **Meaning** |
| :------- | :---------- |
| 46 | The request is not approved. Same code and same message as `RuleConditionalTransferLight` from CMTA/Rules |
| 85 | The rule is not bound to a token or a RuleEngine |

## Access Control

The default admin is the address put in argument(`admin`) inside the constructor. It is set in the constructor when the contract is deployed.

| Name                                    | Description                                                  |
| --------------------------------------- | ------------------------------------------------------------ |
| DEFAULT_ADMIN_ROLE                      | Manage all the roles                                         |
| RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE | Approve, deny and reset the requests, manage the options and the whitelist. Functions defined in the contract `RuleConditionalTransferOperator` |
| COMPLIANCE_MANAGER_ROLE                 | Manage the bindings: `bindToken`, `unbindToken`, `bindRuleEngine`, `unbindRuleEngine` |

The default admin has all the roles. With `RuleConditionalTransferOwnable2Step`, the owner can call all these functions.

No role allows an account to call `transferred`, `created` or `destroyed`: only the bound contracts can.

### Graph

![surya_graph_Whitelist](./doc/surya/surya_graph/surya_graph_RuleConditionalTransfer.sol.png)



## Time Condition

- Once a request is `Approved`, the token holder has a date limit (e.g. 7 days) to perform the transfer. After that, he has to begin the whole process again. This parameter can be changed by the rule operator.
- Once a request is created `Wait`, the operator has a date limit (e.g. 7 days) to  approve the transfer. After that, the token holder has to begin the whole process again. This parameter can be changed by the rule operator.

# FAQ

> With transferFrom, what is the corresponding workflow ?

With `transferFrom`, the sender, which has the approval from the token holder, is not part of the Vinkulierung workflow. Thus, a valid request for “from, to, value” has to exist.

There is no control performed on the sender of the `transferFrom` call

> Can I create several transfer requests with the same value/amount?

No, it is not possible since each request has a key under the form of 

`hash(from, to, value`)

## Installation

The dependencies are git submodules. The submodules of the dependencies are not needed.

```shell
git submodule update --init
```

## Foundry

**Foundry is a blazing fast, portable and modular toolkit for Ethereum application development written in Rust.**

Foundry consists of:

-   **Forge**: Ethereum testing framework (like Truffle, Hardhat and DappTools).
-   **Cast**: Swiss army knife for interacting with EVM smart contracts, sending transactions and getting chain data.
-   **Anvil**: Local Ethereum node, akin to Ganache, Hardhat Network.
-   **Chisel**: Fast, utilitarian, and verbose solidity REPL.

## Documentation

https://book.getfoundry.sh/

## Usage

### Build

```shell
$ forge build
```

### Test

```shell
$ forge test
```

The tests cover the two versions of the rule, behind a RuleEngine and directly on the token, with CMTAT v3.3.0 and v3.0.0.

### Coverage

```shell
$ forge coverage --no-match-coverage '(lib|test)/'
```

### Format

```shell
$ forge fmt
```

### Gas Snapshots

```shell
$ forge snapshot
```

### Anvil

```shell
$ anvil
```

### Cast

```shell
$ cast <subcommand>
```

### Help

```shell
$ forge --help
$ anvil --help
$ cast --help
```

## Hardhat

The contracts can also be compiled with Hardhat. It uses the same remappings, thanks to the plugin `hardhat-foundry`, which requires Foundry to be installed. The tests are written with Foundry, except a smoke test which deploys both contracts.

```shell
npm install
npm run hardhat:compile
npm run hardhat:test
```
