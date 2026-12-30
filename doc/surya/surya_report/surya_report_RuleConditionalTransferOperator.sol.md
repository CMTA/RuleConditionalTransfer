## Sūrya's Description Report

### Files Description Table


|  File Name  |  SHA-1 Hash  |
|-------------|--------------|
| ./abstract/RuleConditionalTransferOperator.sol | 9f5138185d20bf0aec4242b52148b5901b588abe |


### Contracts Description Table


|  Contract  |         Type        |       Bases      |                  |                 |
|:----------:|:-------------------:|:----------------:|:----------------:|:---------------:|
|     └      |  **Function Name**  |  **Visibility**  |  **Mutability**  |  **Modifiers**  |
||||||
| **RuleConditionalTransferOperator** | Implementation | RuleConditionalTransferStorageTypes |||
| └ | setConditionalWhitelist | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | setIssuanceOptions | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | setAutomaticTransfer | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | setTimeLimit | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | setAutomaticApproval | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | createTransferRequestWithApproval | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | createTransferRequestWithLockedApproval | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | changeLockDeadline | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | approveTransferRequest | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | approveTransferRequestWithId | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | resetRequestStatus | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | approveTransferRequestBatchWithId | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | approveTransferRequestBatch | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | createTransferRequestWithApprovalBatch | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | createTransferRequestWithLockedApprovalBatch | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | resetRequestStatusBatch | Public ❗️ | 🛑  | onlyRuleOperator |
| └ | _approveTransferRequestWithId | Internal 🔒 | 🛑  | |
| └ | _resetRequestStatusWithId | Internal 🔒 | 🛑  | |
| └ | _approveTransferRequestKeyElement | Internal 🔒 | 🛑  | |
| └ | _createTransferRequestWithApproval | Internal 🔒 | 🛑  | |
| └ | _createTransferRequestWithLockedApproval | Internal 🔒 | 🛑  | |
| └ | _setLocked | Internal 🔒 | 🛑  | |
| └ | _registerRequest | Internal 🔒 | 🛑  | |
| └ | _setApproved | Internal 🔒 | 🛑  | |
| └ | _resetRequestStatus | Internal 🔒 | 🛑  | |
| └ | _approveRequest | Internal 🔒 | 🛑  | |
| └ | _automaticTransfer | Internal 🔒 | 🛑  | |
| └ | _updateProcessedTransfer | Internal 🔒 | 🛑  | |
| └ | _isAutomaticallyApproved | Internal 🔒 |   | |
| └ | _isLocked | Internal 🔒 |   | |
| └ | _isExempt | Internal 🔒 |   | |
| └ | _checkRequestId | Internal 🔒 |   | |
| └ | _requestKey | Internal 🔒 |   | |
| └ | _authorizeRuleOperator | Internal 🔒 |   | |


### Legend

|  Symbol  |  Meaning  |
|:--------:|-----------|
|    🛑    | Function can modify state |
|    💵    | Function is payable |
