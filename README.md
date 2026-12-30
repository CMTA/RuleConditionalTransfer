# Rule ConditionalTransfer

**RuleConditionalTransfer** is a transfer rule for the security tokens [CMTAT](https://github.com/CMTA/CMTAT). Each transfer must be approved by an operator before the token holder executes it.

It was designed for a restriction of Swiss law called *Vinkulierung*, and has since been generalized. It can be used behind a [RuleEngine](https://github.com/CMTA/RuleEngine), with other rules, or set directly on the token.

> **Note:** This project has not undergone an audit and is provided as-is without any warranties. It is an experimental rule, currently under development.

**[Full documentation](./doc/README.md)**: deployment, options, functions, access control and FAQ. This page is a summary.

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

The effect of time, and the result of each action in each state, are in the [complete state machine](./doc/README.md#state-machine-with-the-effect-of-time).

### Options

| **Option** | **Effect** |
| :--------- | :--------- |
| `TIME_LIMIT` | Time to approve a request, and time to perform the transfer once approved |
| `AUTOMATIC_APPROVAL` | A request without answer after a delay is considered as approved. Swiss law sets this delay to three months |
| `AUTOMATIC_TRANSFER` | The transfer is performed when the operator approves the request |
| `ISSUANCE` | Mint and burn without approval |
| Conditional whitelist | No approval between two whitelisted addresses |

By default, a mint and a burn also need an approval. See [Configuration](./doc/README.md#configuration).

### Contracts

| **Contract** | **Access control** |
| :----------- | :----------------- |
| `RuleConditionalTransfer` | Roles (OpenZeppelin `AccessControl`) |
| `RuleConditionalTransferOwnable2Step` | One owner, transferred in two steps (OpenZeppelin `Ownable2Step`) |

### Comparison with RuleConditionalTransferLight

[CMTA/Rules](https://github.com/CMTA/Rules) contains a simpler rule, `RuleConditionalTransferLight`. Prefer it if the requests are handled off-chain and you do not need the options of this rule.

| | **RuleConditionalTransfer** | **RuleConditionalTransferLight** |
| :--- | :--- | :--- |
| On-chain request by the token holder | Yes | No |
| Approvals of the same transfer | One at a time | Several |
| Time limits, automatic approval, whitelist | Yes | No |
| Mint and burn | Need an approval, unless the options authorize them | Always authorized |
| Transfer performed by the operator | Only for a request of the token holder | Without a request |
| Gasless (ERC-2771) | Yes | No |
| Contract size (version with roles) | 15,281 bytes | 6,731 bytes |

In both cases, a transfer performed by the operator requires an ERC-20 allowance from the token holder to the rule.

See the [full comparison](./doc/comparison-RuleConditionalTransferLight.md), which also covers the multi-token version, the equivalent functions, the gas cost and how to change from one rule to the other.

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

One rule serves only one token. Follow the [deployment steps](./doc/README.md#deployment-steps), which also list the checks to do afterwards.

## Compatibility

| **RuleConditionalTransfer** | **CMTAT** | **RuleEngine** | **Rules** | **OpenZeppelin** |
| :--- | :--- | :--- | :--- | :--- |
| **v0.3.0** (current), v0.2.0 | [v3.3.0](https://github.com/CMTA/CMTAT/releases/tag/v3.3.0), also tested with [v3.0.0](https://github.com/CMTA/CMTAT/releases/tag/v3.0.0) | [v3.0.0-rc7](https://github.com/CMTA/RuleEngine/releases/tag/v3.0.0-rc7) | [v0.7.0](https://github.com/CMTA/Rules/releases/tag/v0.7.0) | [v5.7.0](https://github.com/OpenZeppelin/openzeppelin-contracts/releases/tag/v5.7.0) |

It is also tested with a real ERC-3643 token (T-REX 4.2.0-beta1), behind a RuleEngine. The complete token of T-REX v5 is not compatible with a RuleEngine. See [ERC-3643](./doc/README.md#erc-3643).

The contracts are compiled with Solidity 0.8.39 and the EVM version *osaka*. Check that the target chain supports it. Otherwise, change `evm_version` in `foundry.toml` and `evmVersion` in `hardhat.config.js`.

## Quick start

The dependencies are git submodules. The submodules of the dependencies are not needed.

```shell
git submodule update --init
forge build
forge test
FOUNDRY_PROFILE=erc3643 forge test
```

The last command runs the tests with the ERC-3643 tokens, which require another version of Solidity.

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
| Full reference | [doc/README.md](./doc/README.md) |
| Comparison with the light rules of CMTA/Rules | [comparison-RuleConditionalTransferLight.md](./doc/comparison-RuleConditionalTransferLight.md) |
| Formal verification: properties, assumptions and limits | [formal-verification.md](./doc/formal-verification.md) |
| Restriction codes | [codelist.md](./doc/codelist.md) |
| Tools and commands | [TOOLCHAIN.md](./doc/TOOLCHAIN.md) |
| Release history | [CHANGELOG.md](./CHANGELOG.md) |
| Contributing | [CONTRIBUTING.md](./CONTRIBUTING.md) |

## Security

> **Note:** This project has not undergone an audit and is provided as-is without any warranties.

The static analysis of v0.3.0 gives no result which requires a change:

| **Tool** | **Results** | **Report** |
| :------- | :---------- | :--------- |
| [Slither](https://github.com/crytic/slither) 0.11.6 | 1 High (false positive), 1 Medium (false positive), 12 Low, 18 Informational | [Report](./doc/security/audits/tools/v0.3.0/slither-report.md), [assessment](./doc/security/audits/tools/v0.3.0/slither-report-feedback.md) |
| [Aderyn](https://github.com/Cyfrin/aderyn) 0.6.5 | 2 High (false positives), 7 Low | [Report](./doc/security/audits/tools/v0.3.0/aderyn-report.md), [assessment](./doc/security/audits/tools/v0.3.0/aderyn-report-feedback.md) |

A [code quality review](./doc/security/audits/tools/v0.3.0/CLAUDE_ANALYSIS.md) of v0.3.0 was made with Claude Code. It is not a security audit.

The tests cover 98% of the lines and all the branches, see the [coverage report](./doc/coverage/coverage/index.html).

The main properties of the rule are also proved with [Halmos](https://github.com/a16z/halmos), within the limits described in [Formal verification](./doc/formal-verification.md).

To report a vulnerability, follow the [security policy of the CMTAT](https://github.com/CMTA/CMTAT/blob/master/SECURITY.md).

## Development

Parts of this project were written with the help of AI coding assistants, principally **Claude Code** (Anthropic).

## Intellectual property

The code is released under the [Mozilla Public License 2.0](./LICENSE.md).
