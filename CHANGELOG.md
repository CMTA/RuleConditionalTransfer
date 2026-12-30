# CHANGELOG

Please follow [https://changelog.md/](https://changelog.md/) conventions.

## Checklist

> Before a new release, perform the following tasks

- Code: Update the version name, variable VERSION
- Format the code

> forge fmt

- Run the tests with both Foundry profiles

> forge test
>
> FOUNDRY_PROFILE=erc3643 forge test

- If the contracts or the compiler have changed, run the [formal verification](./doc/formal-verification.md#run-the-proofs) again

- Documentation
  - Perform a code coverage and update the files in the corresponding directory [./doc/coverage](./doc/coverage)
  - Perform an audit with several audit tools (Slither and Aderyn), add the reports and their assessment in a directory for the version in [./doc/security/audits/tools](./doc/security/audits/tools)
  - Update surya doc by running the 3 scripts in [./doc/script](./doc/script)
  - Update changelog
- After the tag is pushed, create the PDF specification, see [TOOLCHAIN.md](./doc/TOOLCHAIN.md#pdf-specification)

## v0.3.0

The operator can create an approval which the token holder can not cancel. The rule is not upgradeable: deploy a new one.

### Added

- `createTransferRequestWithLockedApproval` and `createTransferRequestWithLockedApprovalBatch`: until a deadline, the holder can not cancel the approval or create the request again. Meant for a burn, or the forced transfer of an ERC-3643 token
- `changeLockDeadline`: changes the deadline of a locked approval, and reverts if a transfer has already used the approval
- Status `LOCKED`, added at the end of the enum. The other statuses keep their value
- Event `transferLocked`, errors `RequestLocked` and `InvalidDeadline`
- Formal verification of the main properties of the rule, see [formal-verification.md](./doc/formal-verification.md)

### Changed

- An ordinary approval of a request reverts if it has a locked approval before its deadline
- `version()` returns `0.3.0`

## v0.2.0

Migration to RuleEngine v3.0.0-rc7 and CMTAT v3.3.0. The requests of a rule v0.1.0 are not migrated: deploy a new rule.

### Dependencies

- Solidity 0.8.39, EVM version *osaka*
- CMTAT v3.3.0 (v3.0.0 also tested), RuleEngine v3.0.0-rc7, Rules v0.7.0
- OpenZeppelin Contracts and Contracts Upgradeable v5.7.0, forge-std v1.18.0
- ERC-3643 4.2.0-beta1 and T-REX 5.0.2, for the tests only
- The dependencies are now git submodules, and the project can also be compiled with Hardhat

### Added

- `RuleConditionalTransferOwnable2Step`: same rule, with an owner instead of roles
- The rule can be set directly on a CMTAT, without RuleEngine
- Bindings: `bindToken`, `unbindToken`, `bindRuleEngine`, `unbindRuleEngine`, `ruleEngine`, `isTransferExecutor`, with the role `COMPLIANCE_MANAGER_ROLE`
- Interfaces of RuleEngine v3 and CMTAT v3: `transferred` with and without spender, `created`, `destroyed`, `canTransfer`, `canTransferFrom`, `detectTransferRestrictionFrom`, and ERC-165
- `getRequestByStatusInRange` to read a range of requests
- `version()`, and one event for each option changed

### Changed (breaking)

- The role `RULE_ENGINE_CONTRACT_ROLE` is removed. Only the bound RuleEngine and the bound token can call the transfer functions; one of each at most
- A refused transfer reverts with `RuleConditionalTransfer_InvalidTransfer` instead of returning false
- The restriction code is 46 instead of 51, which is used by another rule in CMTA/Rules. New code 85 if the rule is not bound
- A transfer of zero token is always authorized and does not change any request. Requests for an amount of zero are rejected
- A transfer without approval (whitelist, mint and burn options) sets the matching open request to `EXECUTED`
- Once the delay of the automatic approval has passed, the operator can no longer refuse the request. It can still be reset. An explicit approval of such a request does not add a deadline
- The automatic transfer is skipped if the balance is too low, instead of reverting. The approval reverts if the token does not call the rule back
- The abstract contract `RuleConditionalTransferInvariantStorage` is renamed `RuleConditionalTransferStorageTypes`: CMTA/Rules has a contract with the same name, which prevents Slither from analyzing the project
- `setConditionalWhitelist` takes a whitelist from CMTA/Rules and refuses a deny-list
- A constructor with the zero address as admin reverts with `AccessControlModuleStandalone_AddressZeroNotAllowed`

- The dates `askTime` and `maxTime` of a request are `uint64` and share one storage slot with its status: about 24,000 gas less for a new request, and as much for its approval. A request without deadline has a `maxTime` of `type(uint64).max`. The encoding of the returned data does not change, but the applications must update the ABI

### Removed

- The npm scripts and packages of Ethlint and Prettier, replaced by `forge fmt` and `forge lint`

### Fixed

- A time limit of `type(uint256).max` means no limit, instead of an overflow

### Testing

- Both versions, both topologies and two versions of CMTAT, meta-transactions, fuzzing and invariants
- Real ERC-3643 token (T-REX) behind a RuleEngine, for both versions, with the Foundry profile `erc3643`
- T-REX 5.0.2: the complete token is not compatible with a RuleEngine, its ERC-3643 part is
- Smoke test with Hardhat

### Documentation

- The schemas of the rule are now Mermaid diagrams, updated for v0.2.0, instead of images (except the Surya schemas). New diagrams: topologies, answer of the operator, check during a transfer
- The README is a summary. The full reference is `doc/README.md` (before: `doc/technical/RuleConditionalTransfer.md`), with new sections: deployment steps, compatibility with CMTAT and ERC-3643, functions, events and errors, trust model, gasless support, comparison with `RuleConditionalTransferLight`
- `doc/comparison-RuleConditionalTransferLight.md` compares the rule with the light rules of CMTA/Rules v0.7.0
- The code list is aligned with CMTA/Rules v0.7.0
- `doc/script/convert_links_for_pdf.sh` and `convert_links_for_pdf_root.sh` prepare `doc/README.md` and `README.md` to create a PDF specification
- Code quality review: `doc/security/audits/tools/v0.2.0/CLAUDE_ANALYSIS.md`
- New Slither and Aderyn reports with an assessment of each finding, new coverage report and Surya files. The Surya files of contracts which are not in this repository are removed

## v0.1.0

First version of the rule in its own repository, extracted from [CMTA/RuleEngine](https://github.com/CMTA/RuleEngine).

- `RuleConditionalTransfer`: transfers must be approved by an operator before they are executed (Swiss law *Vinkulierung*).
- Written for the operation-rule interface (`IRuleOperation`) of RuleEngine and for CMTAT v3.0.0.
- Known limitation: the sources import files that stayed in the RuleEngine repository and the dependencies are not pinned, so this version does not compile on its own.
