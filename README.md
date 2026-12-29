# Rule ConditionalTransfer

**RuleConditionalTransfer** is a transfer rule for the security tokens [CMTAT](https://github.com/CMTA/CMTAT). Each transfer must be approved by an operator before the token holder executes it.

It was designed for a restriction of Swiss law called *Vinkulierung*, and has since been generalized. It can be used behind a [RuleEngine](https://github.com/CMTA/RuleEngine), with other rules, or set directly on the token.

> **Note:** This project has not undergone an audit and is provided as-is without any warranties. It is an experimental rule, currently under development.

**[Full documentation](./doc/technical/RuleConditionalTransfer.md)**: deployment, options, functions, access control and FAQ. This page is a summary.

## How it works

1. The token holder creates a request to transfer an amount to a recipient.
2. The operator approves or refuses it.
3. The token holder executes the transfer. The token calls the rule, which checks the request and sets it to `EXECUTED`. Without an approved request, the transfer reverts.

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

It is an *operation* rule: it updates its own storage during a transfer, unlike the *validation* rules, which only read information.

### Status of a request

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

### Options

| **Option** | **Effect** |
| :--------- | :--------- |
| `TIME_LIMIT` | Time to approve a request, and time to perform the transfer once approved |
| `AUTOMATIC_APPROVAL` | A request without answer after a delay is considered as approved. Swiss law sets this delay to three months |
| `AUTOMATIC_TRANSFER` | The transfer is performed when the operator approves the request |
| `ISSUANCE` | Mint and burn without approval |
| Conditional whitelist | No approval between two whitelisted addresses |

By default, a mint and a burn also need an approval. See [Configuration](./doc/technical/RuleConditionalTransfer.md#configuration).

### Contracts

| **Contract** | **Access control** |
| :----------- | :----------------- |
| `RuleConditionalTransfer` | Roles (OpenZeppelin `AccessControl`) |
| `RuleConditionalTransferOwnable2Step` | One owner, transferred in two steps (OpenZeppelin `Ownable2Step`) |

For a simpler rule without on-chain requests, time limits and options, see `RuleConditionalTransferLight` in [CMTA/Rules](https://github.com/CMTA/Rules), and the [comparison](./doc/technical/RuleConditionalTransfer.md#which-conditional-transfer-rule-to-use).

## Installation of the rule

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

| **Topology** | **Calls** |
| :----------- | :-------- |
| Behind a RuleEngine | `rule.bindRuleEngine(ruleEngine)` (or the constructor), `ruleEngine.addRule(rule)`, `ruleEngine.bindToken(token)`, `token.setRuleEngine(ruleEngine)` |
| Directly on the token | `rule.bindToken(token)`, `token.setRuleEngine(rule)` |

One rule serves only one token. Follow the [deployment steps](./doc/technical/RuleConditionalTransfer.md#deployment-steps), which also list the checks to do afterwards.

## Compatibility

| **RuleConditionalTransfer** | **CMTAT** | **RuleEngine** | **Rules** | **OpenZeppelin** |
| :--- | :--- | :--- | :--- | :--- |
| **v0.2.0** (current) | [v3.3.0](https://github.com/CMTA/CMTAT/releases/tag/v3.3.0), also tested with [v3.0.0](https://github.com/CMTA/CMTAT/releases/tag/v3.0.0) | [v3.0.0-rc7](https://github.com/CMTA/RuleEngine/releases/tag/v3.0.0-rc7) | [v0.7.0](https://github.com/CMTA/Rules/releases/tag/v0.7.0) | [v5.7.0](https://github.com/OpenZeppelin/openzeppelin-contracts/releases/tag/v5.7.0) |

It has not been tested with a real ERC-3643 token, see [ERC-3643](./doc/technical/RuleConditionalTransfer.md#erc-3643).

The contracts are compiled with Solidity 0.8.39 and the EVM version *osaka*. Check that the target chain supports it. Otherwise, change `evm_version` in `foundry.toml` and `evmVersion` in `hardhat.config.js`.

## Quick start

The dependencies are git submodules. The submodules of the dependencies are not needed.

```shell
git submodule update --init
forge build
forge test
```

The contracts can also be compiled with Hardhat, which requires Foundry to be installed:

```shell
npm install
npm run hardhat:compile
npm run hardhat:test
```

The other commands are in [TOOLCHAIN.md](./doc/TOOLCHAIN.md).

## Documentation

| **Topic** | **Document** |
| :-------- | :----------- |
| Full reference | [RuleConditionalTransfer.md](./doc/technical/RuleConditionalTransfer.md) |
| Restriction codes | [codelist.md](./doc/codelist.md) |
| Tools and commands | [TOOLCHAIN.md](./doc/TOOLCHAIN.md) |
| Release history | [CHANGELOG.md](./CHANGELOG.md) |
| Contributing | [CONTRIBUTING.md](./CONTRIBUTING.md) |

## Security

> **Note:** This project has not undergone an audit and is provided as-is without any warranties.

The static analysis of v0.2.0 gives no result which requires a change:

| **Tool** | **Results** |
| :------- | :---------- |
| [Slither](https://github.com/crytic/slither) 0.11.6 | 17 results, false positives or by design |
| [Aderyn](https://github.com/Cyfrin/aderyn) | 2 High, both false positives, and 7 Low |

The [Slither report](./doc/security/audits/tools/slither-report.md) in this repository is older: it concerns the code before v0.2.0.

To report a vulnerability, follow the [security policy of the CMTAT](https://github.com/CMTA/CMTAT/blob/master/SECURITY.md).

## Development

Parts of this project were written with the help of AI coding assistants, principally **Claude Code** (Anthropic).

## Intellectual property

The code is released under the [Mozilla Public License 2.0](./LICENSE.md).
