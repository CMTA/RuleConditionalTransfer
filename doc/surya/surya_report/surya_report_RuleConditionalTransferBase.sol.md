## Sūrya's Description Report

### Files Description Table


|  File Name  |  SHA-1 Hash  |
|-------------|--------------|
| ./abstract/RuleConditionalTransferBase.sol | 48ef3de2ab4b32cc3e3ba1758a520d88260071da |


### Contracts Description Table


|  Contract  |         Type        |       Bases      |                  |                 |
|:----------:|:-------------------:|:----------------:|:----------------:|:---------------:|
|     └      |  **Function Name**  |  **Visibility**  |  **Mutability**  |  **Modifiers**  |
||||||
| **RuleConditionalTransferBase** | Implementation | VersionModule, MetaTxModuleStandalone, ERC3643ComplianceModule, RuleConditionalTransferOperator, IRuleEngineERC1404, IRule |||
| └ | <Constructor> | Public ❗️ | 🛑  | MetaTxModuleStandalone |
| └ | createTransferRequest | Public ❗️ | 🛑  |NO❗️ |
| └ | createTransferRequestBatch | Public ❗️ | 🛑  |NO❗️ |
| └ | cancelTransferRequest | Public ❗️ | 🛑  |NO❗️ |
| └ | cancelTransferRequestBatch | Public ❗️ | 🛑  |NO❗️ |
| └ | transferred | Public ❗️ | 🛑  | onlyTransferExecutor |
| └ | transferred | Public ❗️ | 🛑  | onlyTransferExecutor |
| └ | created | Public ❗️ | 🛑  | onlyTransferExecutor |
| └ | destroyed | Public ❗️ | 🛑  | onlyTransferExecutor |
| └ | bindToken | Public ❗️ | 🛑  | onlyTokenBindingManager |
| └ | bindRuleEngine | Public ❗️ | 🛑  | onlyTokenBindingManager |
| └ | unbindRuleEngine | Public ❗️ | 🛑  | onlyTokenBindingManager |
| └ | isTransferExecutor | Public ❗️ |   |NO❗️ |
| └ | getRequestTrade | Public ❗️ |   |NO❗️ |
| └ | getRequestByStatus | Public ❗️ |   |NO❗️ |
| └ | getRequestByStatusInRange | Public ❗️ |   |NO❗️ |
| └ | detectTransferRestriction | Public ❗️ |   |NO❗️ |
| └ | detectTransferRestrictionFrom | Public ❗️ |   |NO❗️ |
| └ | canTransfer | Public ❗️ |   |NO❗️ |
| └ | canTransferFrom | Public ❗️ |   |NO❗️ |
| └ | canReturnTransferRestrictionCode | Public ❗️ |   |NO❗️ |
| └ | messageForTransferRestriction | Public ❗️ |   |NO❗️ |
| └ | _transferred | Internal 🔒 | 🛑  | |
| └ | _isApproved | Internal 🔒 |   | |
| └ | _isOpen | Internal 🔒 |   | |
| └ | _bindRuleEngine | Internal 🔒 | 🛑  | |
| └ | _supportsRuleInterface | Internal 🔒 |   | |
| └ | _authorizeTransferExecution | Internal 🔒 |   | |
| └ | _msgSender | Internal 🔒 |   | |
| └ | _msgData | Internal 🔒 |   | |
| └ | _contextSuffixLength | Internal 🔒 |   | |


### Legend

|  Symbol  |  Meaning  |
|:--------:|-----------|
|    🛑    | Function can modify state |
|    💵    | Function is payable |
