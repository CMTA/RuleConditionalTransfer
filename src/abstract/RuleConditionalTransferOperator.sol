// SPDX-License-Identifier: MPL-2.0

pragma solidity ^0.8.27;

/* ==== OpenZeppelin === */
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ERC165Checker} from "@openzeppelin/contracts/utils/introspection/ERC165Checker.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
/* ==== Rules === */
import {IAddressList, IAddressListPolarity} from "Rules/rules/interfaces/IAddressList.sol";
import {AddressListInterfaceId} from "Rules/rules/interfaces/library/AddressListInterfaceId.sol";
/* ==== Rule === */
import {RuleConditionalTransferStorageTypes} from "./RuleConditionalTransferStorageTypes.sol";

/**
 * @title RuleConditionalTransferOperator
 * @notice Request storage, and the functions restricted to the rule operator.
 */
abstract contract RuleConditionalTransferOperator is RuleConditionalTransferStorageTypes {
    using SafeERC20 for IERC20;

    /* ============ State Variables ============ */
    OPTION public options;
    /// @notice Id of the next request, equal to the number of requests created.
    uint256 public requestId;
    mapping(uint256 => bytes32) public IdToKey;
    mapping(bytes32 => TransferRequest) public transferRequests;
    /// @notice A transfer needs no request if `from` and `to` are both in this list.
    IAddressList public whitelistConditionalTransfer;

    /* ============ Modifier ============ */
    modifier onlyRuleOperator() {
        _authorizeRuleOperator();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                            PUBLIC/EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /* ============ Options ============ */
    /**
     * @notice Set a whitelist. A transfer does not need an approved request if from and to are in the whitelist
     * @dev Meant for `RuleWhitelist` from CMTA/Rules. ERC-165 is used to refuse the deny-lists, but can not
     * detect an allow-list with another purpose, such as `RuleReceiverWhitelist`.
     * Whoever manages the whitelist can remove the need of an approval: trust them like the rule operator.
     * @param newWhitelistConditionalTransfer the whitelist, or the zero address to remove it
     */
    function setConditionalWhitelist(IAddressList newWhitelistConditionalTransfer) public virtual onlyRuleOperator {
        address list = address(newWhitelistConditionalTransfer);
        if (list != address(0)) {
            require(
                ERC165Checker.supportsInterface(list, AddressListInterfaceId.IADDRESS_LIST_INTERFACE_ID)
                    && ERC165Checker.supportsInterface(list, AddressListInterfaceId.IADDRESS_LIST_POLARITY_INTERFACE_ID)
                    && IAddressListPolarity(list).isAllowList(),
                RuleConditionalTransfer_InvalidWhitelist(list)
            );
        }
        whitelistConditionalTransfer = newWhitelistConditionalTransfer;
        emit WhitelistConditionalTransfer(newWhitelistConditionalTransfer);
    }

    /**
     * @notice set/unset the issuance options (mint & burn)
     */
    function setIssuanceOptions(ISSUANCE calldata issuance_) public virtual onlyRuleOperator {
        options.issuance = issuance_;
        emit IssuanceOptionsUpdated(issuance_);
    }

    /**
     * @notice set/unset the option to perform the transfer if the request is approved by the rule operator.
     * To perform the transfer, the token holder has to approve the rule to spend tokens on his behalf (standard ERC-20 approval).
     * If the allowance or the balance is not sufficient, the request will be approved, but without performing the transfer.
     * @dev `cmtat` must be the token which uses this rule: an approval reverts if its transfer does not
     * call the rule back. An approval, and the batch which contains it, also reverts if the token refuses the
     * transfer for another reason (token paused, address frozen, other rule).
     */
    function setAutomaticTransfer(AUTOMATIC_TRANSFER calldata automaticTransfer_) public virtual onlyRuleOperator {
        options.automaticTransfer = automaticTransfer_;
        emit AutomaticTransferUpdated(automaticTransfer_);
    }

    /**
     * @notice set the time limits (approval and transfer)
     * timeLimitToApprove: time limit for an operator to approve a request, applies also to waiting requests
     * timeLimitToTransfer: once a request is approved, time limit for the token holder to perform the transfer.
     * Requests already approved keep their deadline.
     */
    function setTimeLimit(TIME_LIMIT calldata timeLimit_) public virtual onlyRuleOperator {
        options.timeLimit = timeLimit_;
        emit TimeLimitUpdated(timeLimit_);
    }

    /**
     * @notice  If the transfer is not approved or denied within {timeLimitBeforeAutomaticApproval},
     * the request is considered as approved during a transfer.
     * @dev Once the delay has passed, the operator can no longer refuse the request, totally or partially.
     * {resetRequestStatus} stays possible, for exceptional cases. An explicit approval of such a request keeps it
     * without deadline. A change of this option applies also to the existing requests.
     */
    function setAutomaticApproval(AUTOMATIC_APPROVAL calldata automaticApproval_) public virtual onlyRuleOperator {
        options.automaticApproval = automaticApproval_;
        emit AutomaticApprovalUpdated(automaticApproval_);
    }

    /* ============ Requests ============ */
    /**
     * @notice create a transfer request directly approved
     * @dev The token holder can cancel or replace it, see {createTransferRequestWithLockedApproval}.
     * Reverts if the request has a locked approval, until its deadline.
     */
    function createTransferRequestWithApproval(TransferRequestKeyElement calldata keyElement)
        public
        virtual
        onlyRuleOperator
    {
        _createTransferRequestWithApproval(keyElement);
    }

    /**
     * @notice create a transfer request directly approved, which the token holder can not cancel or replace
     * until the deadline
     * @dev Meant for an operation imposed on the holder, if the token asks this rule: a burn, or the forced
     * transfer of an ERC-3643 token. Replaces any previous status, a locked approval included.
     * WARNING: only the approval is protected. A holder who is not frozen can still make this exact transfer
     * themselves, or spend their balance with another authorized transfer: freeze the address before.
     * WARNING: do not call it again to change a deadline, use {changeLockDeadline}: if the transfer has been made in
     * the meantime, it would authorize a second one. It also replaces a refusal: after the deadline, the holder
     * can create the request again.
     * @param keyElement contains from, to, value
     * @param deadline last timestamp at which the transfer is possible. The option `timeLimitToTransfer` does
     * not apply.
     */
    function createTransferRequestWithLockedApproval(TransferRequestKeyElement calldata keyElement, uint64 deadline)
        public
        virtual
        onlyRuleOperator
    {
        _createTransferRequestWithLockedApproval(keyElement, deadline);
    }

    /**
     * @notice change the deadline of a locked approval
     * @dev Reverts if the request is no longer LOCKED, for example because a transfer has used the approval in the
     * meantime. Possible after the deadline, as long as the token holder has not cancelled or replaced the request.
     * WARNING: a forced transfer or burn which does not call the rule, as with a CMTAT, does not use the approval:
     * reset the request instead.
     * @param requestId_ id of the request
     * @param deadline see {createTransferRequestWithLockedApproval}
     */
    function changeLockDeadline(uint256 requestId_, uint64 deadline) public virtual onlyRuleOperator {
        _checkRequestId(requestId_);
        bytes32 key = IdToKey[requestId_];
        require(transferRequests[key].status == STATUS.LOCKED, RuleConditionalTransfer_Wrong_Status());
        _setLocked(key, transferRequests[key].keyElement, deadline);
    }

    /**
     * @notice approve a transferRequest
     * @param keyElement contains from, to, value
     * @param partialValue amount approved. Put 0 if all the amount specified by value is approved.
     * @param isApproved approved (true) or refused (false). Put true if you use partialApproval
     * @dev With a partial approval, the initial request is refused and a new request is created, already
     * approved. {TIME_LIMIT} `timeLimitToApprove` and the automatic transfer do not apply to it.
     */
    function approveTransferRequest(
        TransferRequestKeyElement calldata keyElement,
        uint256 partialValue,
        bool isApproved
    ) public virtual onlyRuleOperator {
        _approveTransferRequestKeyElement(keyElement, partialValue, isApproved);
    }

    /**
     * @notice approve a transferRequest by using its id
     */
    function approveTransferRequestWithId(uint256 requestId_, bool isApproved) public virtual onlyRuleOperator {
        _approveTransferRequestWithId(requestId_, isApproved);
    }

    /**
     * @notice reset to None the status of a request, a locked approval included
     */
    function resetRequestStatus(uint256 requestId_) public virtual onlyRuleOperator {
        _resetRequestStatusWithId(requestId_);
    }

    /* ============ Batch function ============ */
    /**
     * @notice Batch version of {approveTransferRequestWithId}. Override {_approveTransferRequestWithId} to change both
     */
    function approveTransferRequestBatchWithId(uint256[] calldata requestIds, bool[] calldata isApproved)
        public
        virtual
        onlyRuleOperator
    {
        require(requestIds.length != 0, RuleConditionalTransfer_EmptyArray());
        require(requestIds.length == isApproved.length, RuleConditionalTransfer_InvalidLengthArray());
        for (uint256 i = 0; i < requestIds.length; ++i) {
            _approveTransferRequestWithId(requestIds[i], isApproved[i]);
        }
    }

    /**
     * @notice Batch version of {approveTransferRequest}
     */
    function approveTransferRequestBatch(
        TransferRequestKeyElement[] calldata keyElements,
        uint256[] calldata partialValues,
        bool[] calldata isApproved
    ) public virtual onlyRuleOperator {
        require(keyElements.length != 0, RuleConditionalTransfer_EmptyArray());
        require(
            keyElements.length == partialValues.length && partialValues.length == isApproved.length,
            RuleConditionalTransfer_InvalidLengthArray()
        );
        for (uint256 i = 0; i < keyElements.length; ++i) {
            _approveTransferRequestKeyElement(keyElements[i], partialValues[i], isApproved[i]);
        }
    }

    /**
     * @notice Batch version of {createTransferRequestWithApproval}
     */
    function createTransferRequestWithApprovalBatch(TransferRequestKeyElement[] calldata keyElements)
        public
        virtual
        onlyRuleOperator
    {
        require(keyElements.length != 0, RuleConditionalTransfer_EmptyArray());
        for (uint256 i = 0; i < keyElements.length; ++i) {
            _createTransferRequestWithApproval(keyElements[i]);
        }
    }

    /**
     * @notice Batch version of {createTransferRequestWithLockedApproval}, with the same deadline for all
     */
    function createTransferRequestWithLockedApprovalBatch(
        TransferRequestKeyElement[] calldata keyElements,
        uint64 deadline
    ) public virtual onlyRuleOperator {
        require(keyElements.length != 0, RuleConditionalTransfer_EmptyArray());
        for (uint256 i = 0; i < keyElements.length; ++i) {
            _createTransferRequestWithLockedApproval(keyElements[i], deadline);
        }
    }

    /**
     * @notice Batch version of {resetRequestStatus}. Override {_resetRequestStatusWithId} to change both
     */
    function resetRequestStatusBatch(uint256[] calldata requestIds) public virtual onlyRuleOperator {
        require(requestIds.length != 0, RuleConditionalTransfer_EmptyArray());
        for (uint256 i = 0; i < requestIds.length; ++i) {
            _resetRequestStatusWithId(requestIds[i]);
        }
    }

    /*//////////////////////////////////////////////////////////////
                            INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function _approveTransferRequestWithId(uint256 requestId_, bool isApproved) internal virtual {
        _checkRequestId(requestId_);
        _approveRequest(IdToKey[requestId_], isApproved);
    }

    function _resetRequestStatusWithId(uint256 requestId_) internal virtual {
        _checkRequestId(requestId_);
        _resetRequestStatus(IdToKey[requestId_]);
    }

    function _approveTransferRequestKeyElement(
        TransferRequestKeyElement calldata keyElement,
        uint256 partialValue,
        bool isApproved
    ) internal virtual {
        require(partialValue <= keyElement.value, RuleConditionalTransfer_InvalidValueApproved());
        bytes32 key = _requestKey(keyElement.from, keyElement.to, keyElement.value);
        if (partialValue > 0) {
            require(isApproved, RuleConditionalTransfer_CannotDeniedPartially());
            // Deny the initial request
            _approveRequest(key, false);
            // Create a new request, already approved, for the partial value
            _createTransferRequestWithApproval(
                TransferRequestKeyElement({from: keyElement.from, to: keyElement.to, value: partialValue})
            );
        } else {
            _approveRequest(key, isApproved);
        }
    }

    /**
     * @dev Overwrites the previous status of the request with a new time limit, except a locked approval.
     */
    function _createTransferRequestWithApproval(TransferRequestKeyElement memory keyElement_) internal virtual {
        bytes32 key = _registerRequest(keyElement_);
        TransferRequest storage request = transferRequests[key];
        require(!_isLocked(request), RuleConditionalTransfer_RequestLocked(request.id));
        _setApproved(request);
    }

    /**
     * @dev Overwrites the previous status of the request, whatever it is.
     */
    function _createTransferRequestWithLockedApproval(TransferRequestKeyElement memory keyElement_, uint64 deadline)
        internal
        virtual
    {
        _setLocked(_registerRequest(keyElement_), keyElement_, deadline);
    }

    /**
     * @dev Only function which writes the deadline of a lock. The caller must check the previous status, and that
     * `key` is registered for `keyElement_`. A deadline without limit is refused, because the holder could never use
     * this request again without the operator.
     */
    function _setLocked(bytes32 key, TransferRequestKeyElement memory keyElement_, uint64 deadline) internal virtual {
        require(
            deadline >= block.timestamp && deadline != type(uint64).max,
            RuleConditionalTransfer_InvalidDeadline(deadline)
        );
        TransferRequest storage request = transferRequests[key];
        request.maxTime = deadline;
        request.status = STATUS.LOCKED;
        emit transferLocked(key, keyElement_.from, keyElement_.to, keyElement_.value, request.id, deadline);
    }

    /**
     * @dev Returns the key of the request, after having created it if it does not exist yet.
     */
    function _registerRequest(TransferRequestKeyElement memory keyElement_) internal virtual returns (bytes32 key) {
        require(keyElement_.value != 0, RuleConditionalTransfer_ZeroValueNotAllowed());
        key = _requestKey(keyElement_.from, keyElement_.to, keyElement_.value);
        TransferRequest storage request = transferRequests[key];
        // The status NONE does not mean that the request is new, because it can have been reset
        if (request.key == bytes32(0)) {
            request.key = key;
            request.id = requestId;
            request.keyElement = keyElement_;
            IdToKey[requestId] = key;
            ++requestId;
        }
    }

    /**
     * @dev A request already approved automatically has no deadline: an explicit approval does not add one.
     */
    function _setApproved(TransferRequest storage request) internal virtual {
        // Saturates: type(uint64).max means no limit
        request.maxTime = _isAutomaticallyApproved(request)
            ? type(uint64).max
            : uint64(
                Math.min(Math.saturatingAdd(block.timestamp, options.timeLimit.timeLimitToTransfer), type(uint64).max)
            );
        request.status = STATUS.APPROVED;
        emit transferApproved(
            request.key, request.keyElement.from, request.keyElement.to, request.keyElement.value, request.id
        );
    }

    function _resetRequestStatus(bytes32 key) internal virtual {
        TransferRequest storage request = transferRequests[key];
        request.status = STATUS.NONE;
        emit transferReset(key, request.keyElement.from, request.keyElement.to, request.keyElement.value, request.id);
    }

    function _approveRequest(bytes32 key, bool isApproved) internal virtual {
        TransferRequest storage request = transferRequests[key];
        require(request.status == STATUS.WAIT, RuleConditionalTransfer_Wrong_Status());
        if (isApproved) {
            require(
                block.timestamp <= Math.saturatingAdd(request.askTime, options.timeLimit.timeLimitToApprove),
                RuleConditionalTransfer_timeExceeded()
            );
            _setApproved(request);
            _automaticTransfer(request);
        } else {
            require(!_isAutomaticallyApproved(request), RuleConditionalTransfer_AlreadyApprovedAutomatically());
            request.status = STATUS.DENIED;
            emit transferDenied(
                key, request.keyElement.from, request.keyElement.to, request.keyElement.value, request.id
            );
        }
    }

    /**
     * @dev Performs the approved transfer if the option is active, and the allowance and the balance sufficient.
     * The request must be approved before the external call: the token calls back this rule, through the
     * RuleEngine or directly, which consumes the approval.
     */
    function _automaticTransfer(TransferRequest storage request) internal virtual {
        IERC20 token = options.automaticTransfer.cmtat;
        if (!options.automaticTransfer.isActivate || address(token) == address(0)) {
            return;
        }
        TransferRequestKeyElement memory element = request.keyElement;
        // A burn can not be performed with transferFrom
        if (
            element.to == address(0) || token.allowance(element.from, address(this)) < element.value
                || token.balanceOf(element.from) < element.value
        ) {
            return;
        }
        token.safeTransferFrom(element.from, element.to, element.value);
        require(
            request.status == STATUS.EXECUTED,
            RuleConditionalTransfer_ApprovalNotConsumed(address(token), element.from, element.to, element.value)
        );
    }

    /**
     * @notice update the request during a transfer
     */
    function _updateProcessedTransfer(TransferRequest storage request) internal virtual {
        // Reset to zero
        request.maxTime = 0;
        request.askTime = 0;
        // Change status
        request.status = STATUS.EXECUTED;
        emit transferProcessed(
            request.key, request.keyElement.from, request.keyElement.to, request.keyElement.value, request.id
        );
    }

    /**
     * @dev Returns true if the option is active and the request waiting for longer than the delay
     */
    function _isAutomaticallyApproved(TransferRequest storage request) internal view virtual returns (bool) {
        // Saturates: a delay of type(uint256).max means never
        return options.automaticApproval.isActivate && request.status == STATUS.WAIT
            && block.timestamp
                >= Math.saturatingAdd(request.askTime, options.automaticApproval.timeLimitBeforeAutomaticApproval);
    }

    /**
     * @dev Returns true if the operator has locked the approval and its deadline has not passed
     */
    function _isLocked(TransferRequest storage request) internal view virtual returns (bool) {
        return request.status == STATUS.LOCKED && block.timestamp <= request.maxTime;
    }

    /**
     * @dev Returns true if a transfer between these addresses does not need an approved request:
     * whitelisted addresses, and mint or burn if authorized by the options
     */
    function _isExempt(address from, address to) internal view virtual returns (bool) {
        if (from == address(0) && options.issuance.authorizedMintWithoutApproval) {
            return true;
        }
        if (to == address(0) && options.issuance.authorizedBurnWithoutApproval) {
            return true;
        }
        IAddressList whitelist = whitelistConditionalTransfer;
        return address(whitelist) != address(0) && whitelist.isAddressListed(from) && whitelist.isAddressListed(to);
    }

    function _checkRequestId(uint256 requestId_) internal view virtual {
        require(requestId_ < requestId, RuleConditionalTransfer_InvalidId());
    }

    function _requestKey(address from, address to, uint256 value) internal pure virtual returns (bytes32) {
        return keccak256(abi.encode(from, to, value));
    }

    /* ============ ACCESS CONTROL ============ */
    /**
     * @dev Reverts if the caller is not allowed to manage the requests and the options
     */
    function _authorizeRuleOperator() internal view virtual;
}
