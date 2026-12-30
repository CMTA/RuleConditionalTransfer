# Slither report - v0.3.0

```bash
slither . --checklist --filter-paths "node_modules,lib,test,forge-std,mocks"
```

Slither 0.11.6: 87 contracts analyzed with the dependencies, 102 detectors, 32 results. Run on 2026-12-30 with solc 0.8.39, EVM version *osaka*.

Scope: `src/`, without the dependencies and the tests.

**1 High, 1 Medium, 12 Low, 18 Informational**

| Detector | Impact | Results | Assessment |
|---|---|---|---|
| `arbitrary-send-erc20` | High | 1 | False positive |
| `incorrect-equality` | Medium | 1 | False positive |
| `calls-loop` | Low | 2 | By design |
| `timestamp` | Low | 10 | By design |
| `costly-loop` | Informational | 4 | By design |
| `dead-code` | Informational | 2 | False positive |
| `naming-convention` | Informational | 12 | Cosmetic |

**No result requires a change.** See the [assessment of each finding](./slither-report-feedback.md). The output of the tool follows.

---

**THIS CHECKLIST IS NOT COMPLETE**. Use `--show-ignored-findings` to show all the results.
Summary
 - [arbitrary-send-erc20](#arbitrary-send-erc20) (1 results) (High)
 - [incorrect-equality](#incorrect-equality) (1 results) (Medium)
 - [calls-loop](#calls-loop) (2 results) (Low)
 - [timestamp](#timestamp) (10 results) (Low)
 - [costly-loop](#costly-loop) (4 results) (Informational)
 - [dead-code](#dead-code) (2 results) (Informational)
 - [naming-convention](#naming-convention) (12 results) (Informational)
## arbitrary-send-erc20
Impact: High
Confidence: High
 - [ ] ID-0
[RuleConditionalTransferOperator._automaticTransfer(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L371-L389) uses arbitrary from in transferFrom: [token.safeTransferFrom(element.from,element.to,element.value)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L384)

src/abstract/RuleConditionalTransferOperator.sol#L371-L389


## incorrect-equality
Impact: Medium
Confidence: High
 - [ ] ID-1
[RuleConditionalTransferBase.getRequestByStatusInRange(RuleConditionalTransferStorageTypes.STATUS,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L260-L283) uses a dangerous strict equality:
	- [transferRequests[IdToKey[i]].status == _targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L269)

src/abstract/RuleConditionalTransferBase.sol#L260-L283


## calls-loop
Impact: Low
Confidence: Medium
 - [ ] ID-2
[RuleConditionalTransferOperator._automaticTransfer(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L371-L389) has external calls inside a loop: [element.to == address(0) || token.allowance(element.from,address(this)) < element.value || token.balanceOf(element.from) < element.value](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L379-L380)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.approveTransferRequestBatchWithId(uint256[],bool[])
		RuleConditionalTransferOperator._approveTransferRequestWithId(uint256,bool)
		RuleConditionalTransferOperator._approveRequest(bytes32,bool)

src/abstract/RuleConditionalTransferOperator.sol#L371-L389


 - [ ] ID-3
[RuleConditionalTransferOperator._automaticTransfer(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L371-L389) has external calls inside a loop: [element.to == address(0) || token.allowance(element.from,address(this)) < element.value || token.balanceOf(element.from) < element.value](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L379-L380)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.approveTransferRequestBatch(RuleConditionalTransferStorageTypes.TransferRequestKeyElement[],uint256[],bool[])
		RuleConditionalTransferOperator._approveTransferRequestKeyElement(RuleConditionalTransferStorageTypes.TransferRequestKeyElement,uint256,bool)
		RuleConditionalTransferOperator._approveRequest(bytes32,bool)

src/abstract/RuleConditionalTransferOperator.sol#L371-L389


## timestamp
Impact: Low
Confidence: Medium
 - [ ] ID-4
[RuleConditionalTransferBase._transferred(address,address,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L393-L409) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(_isApproved(request),revert RuleConditionalTransfer_InvalidTransfer(address,address,address,uint256,uint8)(address(this),from,to,value,CODE_TRANSFER_REQUEST_NOT_APPROVED))](../../../../../src/abstract/RuleConditionalTransferBase.sol#L404-L407)

src/abstract/RuleConditionalTransferBase.sol#L393-L409


 - [ ] ID-5
[RuleConditionalTransferBase.createTransferRequest(address,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L90-L100) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(request.status != STATUS.DENIED,revert RuleConditionalTransfer_TransferDenied()())](../../../../../src/abstract/RuleConditionalTransferBase.sol#L94)
	- [require(bool,error)(! _isLocked(request),revert RuleConditionalTransfer_RequestLocked(uint256)(request.id))](../../../../../src/abstract/RuleConditionalTransferBase.sol#L95)

src/abstract/RuleConditionalTransferBase.sol#L90-L100


 - [ ] ID-6
[RuleConditionalTransferBase.getRequestByStatusInRange(RuleConditionalTransferStorageTypes.STATUS,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L260-L283) uses timestamp for comparisons
	Dangerous comparisons:
	- [transferRequests[IdToKey[i]].status == _targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L269)

src/abstract/RuleConditionalTransferBase.sol#L260-L283


 - [ ] ID-7
[RuleConditionalTransferOperator._approveRequest(bytes32,bool)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L347-L364) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(block.timestamp <= Math.saturatingAdd(request.askTime,options.timeLimit.timeLimitToApprove),revert RuleConditionalTransfer_timeExceeded()())](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L351-L354)

src/abstract/RuleConditionalTransferOperator.sol#L347-L364


 - [ ] ID-8
[RuleConditionalTransferOperator._isLocked(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L418-L420) uses timestamp for comparisons
	Dangerous comparisons:
	- [request.status == STATUS.LOCKED && block.timestamp <= request.maxTime](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L419)

src/abstract/RuleConditionalTransferOperator.sol#L418-L420


 - [ ] ID-9
[RuleConditionalTransferBase.detectTransferRestriction(address,address,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L289-L304) uses timestamp for comparisons
	Dangerous comparisons:
	- [value == 0 || _isExempt(from,to) || _isApproved(transferRequests[_requestKey(from,to,value)])](../../../../../src/abstract/RuleConditionalTransferBase.sol#L300)

src/abstract/RuleConditionalTransferBase.sol#L289-L304


 - [ ] ID-10
[RuleConditionalTransferBase._isApproved(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L415-L420) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp <= request.maxTime](../../../../../src/abstract/RuleConditionalTransferBase.sol#L417)

src/abstract/RuleConditionalTransferBase.sol#L415-L420


 - [ ] ID-11
[RuleConditionalTransferOperator._createTransferRequestWithLockedApproval(RuleConditionalTransferStorageTypes.TransferRequestKeyElement,uint64)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L293-L306) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(deadline >= block.timestamp && deadline != type()(uint64).max,revert RuleConditionalTransfer_InvalidDeadline(uint64)(deadline))](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L297-L300)

src/abstract/RuleConditionalTransferOperator.sol#L293-L306


 - [ ] ID-12
[RuleConditionalTransferBase.cancelTransferRequest(uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L117-L125) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(request.keyElement.from == _msgSender(),revert RuleConditionalTransfer_InvalidSender()())](../../../../../src/abstract/RuleConditionalTransferBase.sol#L121)
	- [require(bool,error)(! _isLocked(request),revert RuleConditionalTransfer_RequestLocked(uint256)(requestId_))](../../../../../src/abstract/RuleConditionalTransferBase.sol#L122)
	- [require(bool,error)(_isOpen(request.status),revert RuleConditionalTransfer_Wrong_Status()())](../../../../../src/abstract/RuleConditionalTransferBase.sol#L123)

src/abstract/RuleConditionalTransferBase.sol#L117-L125


 - [ ] ID-13
[RuleConditionalTransferOperator._isAutomaticallyApproved(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L408-L413) uses timestamp for comparisons
	Dangerous comparisons:
	- [options.automaticApproval.isActivate && request.status == STATUS.WAIT && block.timestamp >= Math.saturatingAdd(request.askTime,options.automaticApproval.timeLimitBeforeAutomaticApproval)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L410-L412)

src/abstract/RuleConditionalTransferOperator.sol#L408-L413


## costly-loop
Impact: Informational
Confidence: Medium
 - [ ] ID-14
[RuleConditionalTransferOperator._registerRequest(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L311-L323) has costly operations inside a loop:
	- [++ requestId](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L321)
	Calls stack containing the loop:
		RuleConditionalTransferBase.createTransferRequestBatch(address[],uint256[])
		RuleConditionalTransferBase.createTransferRequest(address,uint256)

src/abstract/RuleConditionalTransferOperator.sol#L311-L323


 - [ ] ID-15
[RuleConditionalTransferOperator._registerRequest(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L311-L323) has costly operations inside a loop:
	- [++ requestId](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L321)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.createTransferRequestWithLockedApprovalBatch(RuleConditionalTransferStorageTypes.TransferRequestKeyElement[],uint64)
		RuleConditionalTransferOperator._createTransferRequestWithLockedApproval(RuleConditionalTransferStorageTypes.TransferRequestKeyElement,uint64)

src/abstract/RuleConditionalTransferOperator.sol#L311-L323


 - [ ] ID-16
[RuleConditionalTransferOperator._registerRequest(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L311-L323) has costly operations inside a loop:
	- [++ requestId](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L321)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.approveTransferRequestBatch(RuleConditionalTransferStorageTypes.TransferRequestKeyElement[],uint256[],bool[])
		RuleConditionalTransferOperator._approveTransferRequestKeyElement(RuleConditionalTransferStorageTypes.TransferRequestKeyElement,uint256,bool)
		RuleConditionalTransferOperator._createTransferRequestWithApproval(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)

src/abstract/RuleConditionalTransferOperator.sol#L311-L323


 - [ ] ID-17
[RuleConditionalTransferOperator._registerRequest(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L311-L323) has costly operations inside a loop:
	- [++ requestId](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L321)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.createTransferRequestWithApprovalBatch(RuleConditionalTransferStorageTypes.TransferRequestKeyElement[])
		RuleConditionalTransferOperator._createTransferRequestWithApproval(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)

src/abstract/RuleConditionalTransferOperator.sol#L311-L323


## dead-code
Impact: Informational
Confidence: Medium
 - [ ] ID-18
[RuleConditionalTransferOwnable2Step._msgData()](../../../../../src/RuleConditionalTransferOwnable2Step.sol#L63-L65) is never used and should be removed

src/RuleConditionalTransferOwnable2Step.sol#L63-L65


 - [ ] ID-19
[RuleConditionalTransfer._msgData()](../../../../../src/RuleConditionalTransfer.sol#L78-L80) is never used and should be removed

src/RuleConditionalTransfer.sol#L78-L80


## naming-convention
Impact: Informational
Confidence: High
 - [ ] ID-20
Event [RuleConditionalTransferStorageTypes.transferDenied(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L145) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L145


 - [ ] ID-21
Parameter [RuleConditionalTransferBase.getRequestByStatus(RuleConditionalTransferStorageTypes.STATUS)._targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L249) is not in mixedCase

src/abstract/RuleConditionalTransferBase.sol#L249


 - [ ] ID-22
Struct [RuleConditionalTransferStorageTypes.AUTOMATIC_APPROVAL](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L64-L71) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L64-L71


 - [ ] ID-23
Event [RuleConditionalTransferStorageTypes.transferLocked(bytes32,address,address,uint256,uint256,uint64)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L142-L144) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L142-L144


 - [ ] ID-24
Struct [RuleConditionalTransferStorageTypes.AUTOMATIC_TRANSFER](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L45-L48) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L45-L48


 - [ ] ID-25
Variable [RuleConditionalTransferOperator.IdToKey](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L27) is not in mixedCase

src/abstract/RuleConditionalTransferOperator.sol#L27


 - [ ] ID-26
Event [RuleConditionalTransferStorageTypes.transferApproved(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L141) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L141


 - [ ] ID-27
Event [RuleConditionalTransferStorageTypes.transferProcessed(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L139) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L139


 - [ ] ID-28
Event [RuleConditionalTransferStorageTypes.transferReset(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L146) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L146


 - [ ] ID-29
Event [RuleConditionalTransferStorageTypes.transferWaiting(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L140) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L140


 - [ ] ID-30
Parameter [RuleConditionalTransferBase.getRequestByStatusInRange(RuleConditionalTransferStorageTypes.STATUS,uint256,uint256)._targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L260) is not in mixedCase

src/abstract/RuleConditionalTransferBase.sol#L260


 - [ ] ID-31
Struct [RuleConditionalTransferStorageTypes.TIME_LIMIT](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L57-L62) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L57-L62
