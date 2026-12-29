# Slither report - v0.2.0

```bash
slither . --checklist --filter-paths "node_modules,lib,test,forge-std,mocks"
```

Slither 0.11.6: 87 contracts analyzed with the dependencies, 102 detectors, 28 results. Run on 2026-12-29 with solc 0.8.39, EVM version *osaka*.

Scope: `src/`, without the dependencies and the tests.

**1 High, 1 Medium, 10 Low, 16 Informational**

| Detector | Impact | Results | Assessment |
|---|---|---|---|
| `arbitrary-send-erc20` | High | 1 | False positive |
| `incorrect-equality` | Medium | 1 | False positive |
| `calls-loop` | Low | 2 | By design |
| `timestamp` | Low | 8 | By design |
| `costly-loop` | Informational | 3 | By design |
| `dead-code` | Informational | 2 | False positive |
| `naming-convention` | Informational | 11 | Cosmetic |

**No result requires a change.** See the [assessment of each finding](./slither-report-feedback.md). The output of the tool follows.

---

**THIS CHECKLIST IS NOT COMPLETE**. Use `--show-ignored-findings` to show all the results.
Summary
 - [arbitrary-send-erc20](#arbitrary-send-erc20) (1 results) (High)
 - [incorrect-equality](#incorrect-equality) (1 results) (Medium)
 - [calls-loop](#calls-loop) (2 results) (Low)
 - [timestamp](#timestamp) (8 results) (Low)
 - [costly-loop](#costly-loop) (3 results) (Informational)
 - [dead-code](#dead-code) (2 results) (Informational)
 - [naming-convention](#naming-convention) (11 results) (Informational)
## arbitrary-send-erc20
Impact: High
Confidence: High
 - [ ] ID-0
[RuleConditionalTransferOperator._automaticTransfer(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L303-L321) uses arbitrary from in transferFrom: [token.safeTransferFrom(element.from,element.to,element.value)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L316)

src/abstract/RuleConditionalTransferOperator.sol#L303-L321


## incorrect-equality
Impact: Medium
Confidence: High
 - [ ] ID-1
[RuleConditionalTransferBase.getRequestByStatusInRange(RuleConditionalTransferStorageTypes.STATUS,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L258-L281) uses a dangerous strict equality:
	- [transferRequests[IdToKey[i]].status == _targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L267)

src/abstract/RuleConditionalTransferBase.sol#L258-L281


## calls-loop
Impact: Low
Confidence: Medium
 - [ ] ID-2
[RuleConditionalTransferOperator._automaticTransfer(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L303-L321) has external calls inside a loop: [element.to == address(0) || token.allowance(element.from,address(this)) < element.value || token.balanceOf(element.from) < element.value](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L311-L312)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.approveTransferRequestBatchWithId(uint256[],bool[])
		RuleConditionalTransferOperator.approveTransferRequestWithId(uint256,bool)
		RuleConditionalTransferOperator._approveRequest(bytes32,bool)

src/abstract/RuleConditionalTransferOperator.sol#L303-L321


 - [ ] ID-3
[RuleConditionalTransferOperator._automaticTransfer(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L303-L321) has external calls inside a loop: [element.to == address(0) || token.allowance(element.from,address(this)) < element.value || token.balanceOf(element.from) < element.value](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L311-L312)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.approveTransferRequestBatch(RuleConditionalTransferStorageTypes.TransferRequestKeyElement[],uint256[],bool[])
		RuleConditionalTransferOperator._approveTransferRequestKeyElement(RuleConditionalTransferStorageTypes.TransferRequestKeyElement,uint256,bool)
		RuleConditionalTransferOperator._approveRequest(bytes32,bool)

src/abstract/RuleConditionalTransferOperator.sol#L303-L321


## timestamp
Impact: Low
Confidence: Medium
 - [ ] ID-4
[RuleConditionalTransferOperator._approveRequest(bytes32,bool)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L279-L296) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(block.timestamp <= Math.saturatingAdd(request.askTime,options.timeLimit.timeLimitToApprove),revert RuleConditionalTransfer_timeExceeded()())](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L283-L286)

src/abstract/RuleConditionalTransferOperator.sol#L279-L296


 - [ ] ID-5
[RuleConditionalTransferOperator._isAutomaticallyApproved(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L340-L345) uses timestamp for comparisons
	Dangerous comparisons:
	- [options.automaticApproval.isActivate && request.status == STATUS.WAIT && block.timestamp >= Math.saturatingAdd(request.askTime,options.automaticApproval.timeLimitBeforeAutomaticApproval)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L342-L344)

src/abstract/RuleConditionalTransferOperator.sol#L340-L345


 - [ ] ID-6
[RuleConditionalTransferBase.getRequestByStatusInRange(RuleConditionalTransferStorageTypes.STATUS,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L258-L281) uses timestamp for comparisons
	Dangerous comparisons:
	- [transferRequests[IdToKey[i]].status == _targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L267)

src/abstract/RuleConditionalTransferBase.sol#L258-L281


 - [ ] ID-7
[RuleConditionalTransferBase._isApproved(RuleConditionalTransferStorageTypes.TransferRequest)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L414-L419) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp <= request.maxTime](../../../../../src/abstract/RuleConditionalTransferBase.sol#L416)

src/abstract/RuleConditionalTransferBase.sol#L414-L419


 - [ ] ID-8
[RuleConditionalTransferBase.detectTransferRestriction(address,address,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L287-L302) uses timestamp for comparisons
	Dangerous comparisons:
	- [value == 0 || _isExempt(from,to) || _isApproved(transferRequests[_requestKey(from,to,value)])](../../../../../src/abstract/RuleConditionalTransferBase.sol#L298)

src/abstract/RuleConditionalTransferBase.sol#L287-L302


 - [ ] ID-9
[RuleConditionalTransferBase.cancelTransferRequest(uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L114-L123) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(request.keyElement.from == _msgSender(),revert RuleConditionalTransfer_InvalidSender()())](../../../../../src/abstract/RuleConditionalTransferBase.sol#L118)
	- [require(bool,error)(request.status == STATUS.WAIT || request.status == STATUS.APPROVED,revert RuleConditionalTransfer_Wrong_Status()())](../../../../../src/abstract/RuleConditionalTransferBase.sol#L119-L121)

src/abstract/RuleConditionalTransferBase.sol#L114-L123


 - [ ] ID-10
[RuleConditionalTransferBase.createTransferRequest(address,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L89-L98) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(request.status != STATUS.DENIED,revert RuleConditionalTransfer_TransferDenied()())](../../../../../src/abstract/RuleConditionalTransferBase.sol#L93)

src/abstract/RuleConditionalTransferBase.sol#L89-L98


 - [ ] ID-11
[RuleConditionalTransferBase._transferred(address,address,uint256)](../../../../../src/abstract/RuleConditionalTransferBase.sol#L391-L408) uses timestamp for comparisons
	Dangerous comparisons:
	- [require(bool,error)(_isApproved(request),revert RuleConditionalTransfer_InvalidTransfer(address,address,address,uint256,uint8)(address(this),from,to,value,CODE_TRANSFER_REQUEST_NOT_APPROVED))](../../../../../src/abstract/RuleConditionalTransferBase.sol#L403-L406)

src/abstract/RuleConditionalTransferBase.sol#L391-L408


## costly-loop
Impact: Informational
Confidence: Medium
 - [ ] ID-12
[RuleConditionalTransferOperator._registerRequest(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L245-L257) has costly operations inside a loop:
	- [++ requestId](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L255)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.createTransferRequestWithApprovalBatch(RuleConditionalTransferStorageTypes.TransferRequestKeyElement[])
		RuleConditionalTransferOperator._createTransferRequestWithApproval(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)

src/abstract/RuleConditionalTransferOperator.sol#L245-L257


 - [ ] ID-13
[RuleConditionalTransferOperator._registerRequest(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L245-L257) has costly operations inside a loop:
	- [++ requestId](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L255)
	Calls stack containing the loop:
		RuleConditionalTransferOperator.approveTransferRequestBatch(RuleConditionalTransferStorageTypes.TransferRequestKeyElement[],uint256[],bool[])
		RuleConditionalTransferOperator._approveTransferRequestKeyElement(RuleConditionalTransferStorageTypes.TransferRequestKeyElement,uint256,bool)
		RuleConditionalTransferOperator._createTransferRequestWithApproval(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)

src/abstract/RuleConditionalTransferOperator.sol#L245-L257


 - [ ] ID-14
[RuleConditionalTransferOperator._registerRequest(RuleConditionalTransferStorageTypes.TransferRequestKeyElement)](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L245-L257) has costly operations inside a loop:
	- [++ requestId](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L255)
	Calls stack containing the loop:
		RuleConditionalTransferBase.createTransferRequestBatch(address[],uint256[])
		RuleConditionalTransferBase.createTransferRequest(address,uint256)

src/abstract/RuleConditionalTransferOperator.sol#L245-L257


## dead-code
Impact: Informational
Confidence: Medium
 - [ ] ID-15
[RuleConditionalTransferOwnable2Step._msgData()](../../../../../src/RuleConditionalTransferOwnable2Step.sol#L63-L65) is never used and should be removed

src/RuleConditionalTransferOwnable2Step.sol#L63-L65


 - [ ] ID-16
[RuleConditionalTransfer._msgData()](../../../../../src/RuleConditionalTransfer.sol#L78-L80) is never used and should be removed

src/RuleConditionalTransfer.sol#L78-L80


## naming-convention
Impact: Informational
Confidence: High
 - [ ] ID-17
Event [RuleConditionalTransferStorageTypes.transferDenied(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L132) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L132


 - [ ] ID-18
Parameter [RuleConditionalTransferBase.getRequestByStatus(RuleConditionalTransferStorageTypes.STATUS)._targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L247) is not in mixedCase

src/abstract/RuleConditionalTransferBase.sol#L247


 - [ ] ID-19
Struct [RuleConditionalTransferStorageTypes.AUTOMATIC_APPROVAL](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L62-L69) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L62-L69


 - [ ] ID-20
Struct [RuleConditionalTransferStorageTypes.AUTOMATIC_TRANSFER](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L43-L46) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L43-L46


 - [ ] ID-21
Variable [RuleConditionalTransferOperator.IdToKey](../../../../../src/abstract/RuleConditionalTransferOperator.sol#L27) is not in mixedCase

src/abstract/RuleConditionalTransferOperator.sol#L27


 - [ ] ID-22
Event [RuleConditionalTransferStorageTypes.transferApproved(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L131) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L131


 - [ ] ID-23
Event [RuleConditionalTransferStorageTypes.transferProcessed(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L129) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L129


 - [ ] ID-24
Event [RuleConditionalTransferStorageTypes.transferReset(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L133) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L133


 - [ ] ID-25
Event [RuleConditionalTransferStorageTypes.transferWaiting(bytes32,address,address,uint256,uint256)](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L130) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L130


 - [ ] ID-26
Parameter [RuleConditionalTransferBase.getRequestByStatusInRange(RuleConditionalTransferStorageTypes.STATUS,uint256,uint256)._targetStatus](../../../../../src/abstract/RuleConditionalTransferBase.sol#L258) is not in mixedCase

src/abstract/RuleConditionalTransferBase.sol#L258


 - [ ] ID-27
Struct [RuleConditionalTransferStorageTypes.TIME_LIMIT](../../../../../src/abstract/RuleConditionalTransferStorageTypes.sol#L55-L60) is not in CapWords

src/abstract/RuleConditionalTransferStorageTypes.sol#L55-L60


