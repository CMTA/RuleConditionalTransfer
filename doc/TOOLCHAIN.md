# TOOLCHAIN

## Foundry

The project is built and tested with [Foundry](https://getfoundry.sh/), versions 1.5.0 and 1.11.0, with forge-std v1.18.0.

| **Command** | **Description** |
| :---------- | :-------------- |
| `forge build` | Compile the contracts |
| `forge test` | Run the tests: both versions of the rule, behind a RuleEngine and directly on the token, with CMTAT v3.3.0 and v3.0.0 |
| `FOUNDRY_PROFILE=erc3643 forge test` | Run the tests with the real ERC-3643 tokens (T-REX v4 and v5) |
| `forge coverage --no-match-coverage '(lib\|test)/'` | Code coverage |
| `forge fmt` | Format the code |
| `forge snapshot` | Gas snapshots |

The ERC-3643 tokens require Solidity 0.8.30 exactly. Their tests, in `test/ERC3643Real`, are therefore compiled with a separate profile, defined in `foundry.toml`, and are not run by `forge test`. This profile also compiles the rule with Solidity 0.8.30 and the EVM version *prague*.

## Halmos

[Halmos](https://github.com/a16z/halmos) v0.3.3 proves the properties of `test/Halmos`, with the settings of `halmos.toml`. They are not run by `forge test`. The commands and the way to read the results are in [Formal verification](./formal-verification.md#run-the-proofs).

## Hardhat

The contracts can also be compiled with Hardhat v2.30. It uses the same remappings, thanks to the plugin `hardhat-foundry`, which requires Foundry to be installed. The tests are written with Foundry, except a smoke test which deploys both contracts.

```shell
npm install
npm run hardhat:compile
npm run hardhat:test
```

## Node.JS  package

This part describe the list of libraries present in the file `package.json`.

### Dev

This section concerns the packages installed in the section `devDependencies` of package.json

[hardhat-foundry](https://hardhat.org/hardhat-runner/docs/advanced/hardhat-and-foundry)

[Hardhat](https://hardhat.org/) plugin for integration with Foundry

**[hardhat-toolbox](https://hardhat.org/hardhat-runner/plugins/nomicfoundation-hardhat-toolbox)**

Plugins used by the Hardhat smoke test (ethers, chai matchers)

#### Documentation

**[sol2uml](https://github.com/naddison36/sol2uml)**

Generate UML for smart contracts

**[solidity-docgen](https://github.com/OpenZeppelin/solidity-docgen)**

Program that extracts documentation for a Solidity project.

**[Surya](https://github.com/Consensys/surya)**

Utility tool for smart contract systems.



## Submodule

- [CMTAT](https://github.com/CMTA/CMTAT), in two versions: the current one, and v3.0.0 for the compatibility tests
- [RuleEngine](https://github.com/CMTA/RuleEngine)
- [Rules](https://github.com/CMTA/Rules): shared modules, whitelist and restriction codes
- [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts) and [Contracts Upgradeable](https://github.com/OpenZeppelin/openzeppelin-contracts-upgradeable)
- [ERC-3643](https://github.com/ERC-3643/ERC-3643): token (T-REX v4) used by the tests only
- [T-REX](https://github.com/T-REX-Network/T-REX): token (T-REX v5) used by the tests only, under GPL-3.0
- [forge-std](https://github.com/foundry-rs/forge-std)

The versions of the libraries used are available in the [README](../README.md)

Warning: 
- Submodules are not automatically updated when the host repository is updated.  
- Only update the module to a specific version, not an intermediary commit.



## Generate documentation

### [docgen](https://github.com/OpenZeppelin/solidity-docgen)

>Solidity-docgen is a program that extracts documentation for a Solidity project.

```
npx hardhat docgen 
```

### [sol2uml](https://github.com/naddison36/sol2uml)

>Generate UML for smart contracts

You can generate UML for smart contracts by running the following command:

```bash
npm run-script uml
npm run-script uml:test
```

Or only specified contracts

```
npx sol2uml class -i -c src/RuleConditionalTransfer.sol
```

The related component can be installed with `npm install` (see [package.json](../package.json)). 

### [Surya](https://github.com/ConsenSys/surya)

#### Graph

To generate  graphs with Surya, you can run the following command

```bash
npm run-script surya:graph
```

#### Report

```bash
npm run-script surya:report
```

#### All the contracts

The scripts in `doc/script` require [Graphviz](https://graphviz.org/) and write the files in the directory `docOut`. Run them from their directory:

```bash
./script_surya_graph.sh
./script_surya_inheritance.sh
./script_surya_report.sh
```

Then copy the files to update in [doc/surya](./surya).



### PDF specification

The PDF is created from a copy of the Markdown, `README_UPDATE.md`, where the links to the files of the repository are replaced by absolute links to the release on GitHub. The images stay relative, so the copy is written next to the original file. It is ignored by git.

Push the tag of the release first, otherwise the links do not work.

| **Command** | **Source** | **Output** |
| :---------- | :--------- | :--------- |
| `./doc/script/convert_links_for_pdf.sh v0.3.0` | [doc/README.md](./README.md), full specification | `doc/README_UPDATE.md` |
| `./doc/script/convert_links_for_pdf_root.sh v0.3.0` | [README.md](../README.md), summary | `README_UPDATE.md` |

Then export `README_UPDATE.md` to PDF with a Markdown editor which renders the Mermaid diagrams, such as [Typora](https://typora.io/).

### [Slither](https://github.com/crytic/slither)

>Slither is a Solidity static analysis framework written in Python3

```bash
slither . --checklist --filter-paths "node_modules,lib,test,forge-std,mocks" > slither-report.md
```

### [Aderyn](https://github.com/Cyfrin/aderyn)

>Aderyn is a Solidity static analyzer written in Rust

```bash
aderyn . --src src -o aderyn-report.md
```

The reports of each version are in [doc/security/audits/tools](./security/audits/tools).

### Coverage report

`genhtml` is part of [LCOV](https://github.com/linux-test-project/lcov).

```bash
forge coverage --no-match-coverage '(lib|test)/' --report lcov --report-file doc/coverage/lcov.info
genhtml doc/coverage/lcov.info --branch-coverage -o doc/coverage/coverage
```

## Code style guidelines

The code is formatted with `forge fmt`, which must be run before a release:

```bash
forge fmt
```

`forge lint` reports style and safety remarks:

```bash
forge lint src
```
