// SPDX-License-Identifier: MPL-2.0

pragma solidity ^0.8.27;

/* ==== OpenZeppelin === */
import {ERC2771Context} from "@openzeppelin/contracts/metatx/ERC2771Context.sol";
import {Context} from "@openzeppelin/contracts/utils/Context.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
/* ==== CMTAT === */
import {IRuleEngine, IRuleEngineERC1404} from "CMTAT/interfaces/engine/IRuleEngine.sol";
import {IERC1404, IERC1404Extend} from "CMTAT/interfaces/tokenization/draft-IERC1404.sol";
import {IERC3643ComplianceRead, IERC3643IComplianceContract} from "CMTAT/interfaces/tokenization/IERC3643Partial.sol";
import {IERC7551Compliance} from "CMTAT/interfaces/tokenization/draft-IERC7551.sol";
import {ERC1404ExtendInterfaceId} from "CMTAT/library/ERC1404ExtendInterfaceId.sol";
import {RuleEngineInterfaceId} from "CMTAT/library/RuleEngineInterfaceId.sol";
/* ==== RuleEngine === */
import {IRule} from "RuleEngine/interfaces/IRule.sol";
import {ITokenBinding} from "RuleEngine/interfaces/ITokenBinding.sol";
import {ERC3643ComplianceModule} from "RuleEngine/modules/ERC3643ComplianceModule.sol";
import {TokenBindingModule} from "RuleEngine/modules/TokenBindingModule.sol";
import {ComplianceInterfaceId} from "RuleEngine/modules/library/ComplianceInterfaceId.sol";
import {RuleInterfaceId} from "RuleEngine/modules/library/RuleInterfaceId.sol";
/* ==== Rules === */
import {MetaTxModuleStandalone} from "Rules/modules/MetaTxModuleStandalone.sol";
/* ==== Rule === */
import {VersionModule} from "../modules/VersionModule.sol";
import {RuleConditionalTransferOperator} from "./RuleConditionalTransferOperator.sol";

/**
 * @title RuleConditionalTransferBase
 * @notice Transfers must be requested by the token holder and approved by an operator before being executed.
 * @dev Access control is left to the deployable contracts. The rule works in two topologies:
 * - behind a RuleEngine: {bindRuleEngine}, the engine calls `transferred`. {bindToken} is not needed;
 * - directly on a token (`token.setRuleEngine(rule)`): {bindToken}, the token calls `transferred`.
 * With the wrong binding, every transfer reverts, but the views can not detect it. After a deployment, check
 * that {isTransferExecutor} returns true for the engine, or for the token in the second case.
 *
 * WARNING: a request is identified by `(from, to, value)`, without the token. Bind only one token, or a
 * RuleEngine which serves only one token; otherwise a request approved for a token can be consumed by another.
 * For the same reason, prefer a new rule to a rebinding. To rebind anyway: reset the requests which are WAIT
 * (they can be approved automatically), APPROVED and LOCKED, remove both bindings and update the automatic transfer.
 */
abstract contract RuleConditionalTransferBase is
    VersionModule,
    MetaTxModuleStandalone,
    ERC3643ComplianceModule,
    RuleConditionalTransferOperator,
    IRuleEngineERC1404,
    IRule
{
    /* ============ State Variables ============ */
    /// @notice RuleEngine allowed to call the transfer hooks, in addition to the bound token
    address public ruleEngine;

    /* ============ Modifier ============ */
    modifier onlyTransferExecutor() {
        _authorizeTransferExecution();
        _;
    }

    /**
     * @param forwarderIrrevocable Address of the forwarder, required for the gasless support
     * @param ruleEngineContract RuleEngine to bind, or the zero address
     * @param options_ initial options
     */
    constructor(address forwarderIrrevocable, IRuleEngine ruleEngineContract, OPTION memory options_)
        MetaTxModuleStandalone(forwarderIrrevocable)
    {
        if (address(ruleEngineContract) != address(0)) {
            _bindRuleEngine(address(ruleEngineContract));
        }
        options = options_;
        emit IssuanceOptionsUpdated(options_.issuance);
        emit TimeLimitUpdated(options_.timeLimit);
        emit AutomaticApprovalUpdated(options_.automaticApproval);
        emit AutomaticTransferUpdated(options_.automaticTransfer);
    }

    /*//////////////////////////////////////////////////////////////
                            TOKEN HOLDER FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    /**
     * @notice Create a request of transfer for yourself
     * @dev Depending on the status of an existing request with the same recipient and value:
     * WAIT => sets a new delay to approve; APPROVED => the approval is lost; DENIED => reverts;
     * LOCKED => reverts until the deadline
     * @param to recipient of tokens
     * @param value amount of tokens to transfer
     */
    function createTransferRequest(address to, uint256 value) public virtual {
        address from = _msgSender();
        bytes32 key = _registerRequest(TransferRequestKeyElement({from: from, to: to, value: value}));
        TransferRequest storage request = transferRequests[key];
        require(request.status != STATUS.DENIED, RuleConditionalTransfer_TransferDenied());
        require(!_isLocked(request), RuleConditionalTransfer_RequestLocked(request.id));
        request.askTime = uint64(block.timestamp);
        request.maxTime = 0;
        request.status = STATUS.WAIT;
        emit transferWaiting(key, from, to, value, request.id);
    }

    /**
     * @notice Batch version of {createTransferRequest}
     */
    function createTransferRequestBatch(address[] calldata tos, uint256[] calldata values) public virtual {
        require(tos.length != 0, RuleConditionalTransfer_EmptyArray());
        require(tos.length == values.length, RuleConditionalTransfer_InvalidLengthArray());
        for (uint256 i = 0; i < tos.length; ++i) {
            createTransferRequest(tos[i], values[i]);
        }
    }

    /**
     * @notice allow a token holder to cancel/reset his own request
     * @dev Reverts if the operator has locked the approval, until its deadline
     */
    function cancelTransferRequest(uint256 requestId_) public virtual {
        _checkRequestId(requestId_);
        bytes32 key = IdToKey[requestId_];
        TransferRequest storage request = transferRequests[key];
        require(request.keyElement.from == _msgSender(), RuleConditionalTransfer_InvalidSender());
        require(!_isLocked(request), RuleConditionalTransfer_RequestLocked(requestId_));
        require(_isOpen(request.status), RuleConditionalTransfer_Wrong_Status());
        _resetRequestStatus(key);
    }

    /**
     * @notice Batch version of {cancelTransferRequest}
     */
    function cancelTransferRequestBatch(uint256[] calldata requestIds) public virtual {
        require(requestIds.length != 0, RuleConditionalTransfer_EmptyArray());
        for (uint256 i = 0; i < requestIds.length; ++i) {
            cancelTransferRequest(requestIds[i]);
        }
    }

    /*//////////////////////////////////////////////////////////////
                            TRANSFER HOOKS
    //////////////////////////////////////////////////////////////*/
    /**
     * @inheritdoc IERC3643IComplianceContract
     */
    function transferred(address from, address to, uint256 value)
        public
        virtual
        override(IERC3643IComplianceContract)
        onlyTransferExecutor
    {
        _transferred(from, to, value);
    }

    /**
     * @inheritdoc IRuleEngine
     * @dev The spender is not part of the request, so it is ignored
     */
    function transferred(
        address,
        /* spender */
        address from,
        address to,
        uint256 value
    )
        public
        virtual
        override(IRule, IRuleEngine)
        onlyTransferExecutor
    {
        _transferred(from, to, value);
    }

    /**
     * @notice ERC-3643 hook called when tokens are minted
     */
    function created(address to, uint256 value) public virtual onlyTransferExecutor {
        _transferred(address(0), to, value);
    }

    /**
     * @notice ERC-3643 hook called when tokens are burned
     */
    function destroyed(address from, uint256 value) public virtual onlyTransferExecutor {
        _transferred(from, address(0), value);
    }

    /*//////////////////////////////////////////////////////////////
                            BINDING
    //////////////////////////////////////////////////////////////*/
    /**
     * @notice Binds the token which uses this rule directly, without a RuleEngine
     * @dev Only one token can be bound. {unbindToken} does not clear the requests, see the warning at the top
     * of this contract.
     * @param token address of the token
     */
    function bindToken(address token)
        public
        virtual
        override(ITokenBinding, TokenBindingModule)
        onlyTokenBindingManager
    {
        require(getTokenBound() == address(0), RuleConditionalTransfer_TokenAlreadyBound());
        _bindToken(token);
    }

    /**
     * @notice Allows a RuleEngine to call the transfer hooks
     * @dev Bind only an engine which serves a single token, see the warning at the top of this contract.
     * @param ruleEngine_ address of the RuleEngine
     */
    function bindRuleEngine(address ruleEngine_) public virtual onlyTokenBindingManager {
        _bindRuleEngine(ruleEngine_);
    }

    /**
     * @notice Revokes the authorization of the bound RuleEngine. Does not clear the requests.
     */
    function unbindRuleEngine() public virtual onlyTokenBindingManager {
        address previous = ruleEngine;
        require(previous != address(0), RuleConditionalTransfer_RuleEngineNotBound());
        ruleEngine = address(0);
        emit RuleEngineUnbound(previous);
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    /**
     * @notice Returns true if `caller` can call the transfer hooks: the bound token or the bound RuleEngine
     */
    function isTransferExecutor(address caller) public view virtual returns (bool) {
        return isTokenBound(caller) || (caller != address(0) && caller == ruleEngine);
    }

    function getRequestTrade(address from, address to, uint256 value)
        public
        view
        virtual
        returns (TransferRequest memory)
    {
        return transferRequests[_requestKey(from, to, value)];
    }

    /**
     * @notice get Trade by status
     * @dev Loops over all the requests, which anyone can create: meant to be called off-chain. Use
     * {getRequestByStatusInRange} if there are too many requests.
     * @param  _targetStatus The status of the transactions you want to retrieve
     * @return array with corresponding transactions
     */
    function getRequestByStatus(STATUS _targetStatus) public view virtual returns (TransferRequest[] memory) {
        return getRequestByStatusInRange(_targetStatus, 0, requestId);
    }

    /**
     * @notice get Trade by status, among the requests whose id is in [start, end)
     * @param  _targetStatus The status of the transactions you want to retrieve
     * @param  start first id
     * @param  end last id, excluded. Limited to the number of requests.
     * @return requests array with corresponding transactions
     */
    function getRequestByStatusInRange(STATUS _targetStatus, uint256 start, uint256 end)
        public
        view
        virtual
        returns (TransferRequest[] memory requests)
    {
        end = Math.min(end, requestId);
        uint256 requestCount = 0;
        for (uint256 i = start; i < end; ++i) {
            if (transferRequests[IdToKey[i]].status == _targetStatus) {
                ++requestCount;
            }
        }

        requests = new TransferRequest[](requestCount);
        uint256 currentIndex = 0;
        for (uint256 i = start; i < end; ++i) {
            TransferRequest storage request = transferRequests[IdToKey[i]];
            if (request.status == _targetStatus) {
                requests[currentIndex] = request;
                ++currentIndex;
            }
        }
    }

    /**
     * @notice Check if the transfer is valid
     * @return The restriction code or REJECTED_CODE_BASE.TRANSFER_OK
     */
    function detectTransferRestriction(address from, address to, uint256 value)
        public
        view
        virtual
        override(IERC1404)
        returns (uint8)
    {
        // Without a bound caller, every transfer reverts
        if (ruleEngine == address(0) && getTokenBound() == address(0)) {
            return CODE_RULE_NOT_BOUND;
        }
        if (value == 0 || _isExempt(from, to) || _isApproved(transferRequests[_requestKey(from, to, value)])) {
            return uint8(IERC1404Extend.REJECTED_CODE_BASE.TRANSFER_OK);
        }
        return CODE_TRANSFER_REQUEST_NOT_APPROVED;
    }

    /**
     * @inheritdoc IERC1404Extend
     * @dev The spender is not part of the request, so it is ignored
     */
    function detectTransferRestrictionFrom(
        address,
        /* spender */
        address from,
        address to,
        uint256 value
    )
        public
        view
        virtual
        override(IERC1404Extend)
        returns (uint8)
    {
        return detectTransferRestriction(from, to, value);
    }

    /**
     * @inheritdoc IERC3643ComplianceRead
     */
    function canTransfer(address from, address to, uint256 value)
        public
        view
        virtual
        override(IERC3643ComplianceRead)
        returns (bool)
    {
        return detectTransferRestriction(from, to, value) == uint8(IERC1404Extend.REJECTED_CODE_BASE.TRANSFER_OK);
    }

    /**
     * @inheritdoc IERC7551Compliance
     */
    function canTransferFrom(address spender, address from, address to, uint256 value)
        public
        view
        virtual
        override(IERC7551Compliance)
        returns (bool)
    {
        return detectTransferRestrictionFrom(spender, from, to, value)
            == uint8(IERC1404Extend.REJECTED_CODE_BASE.TRANSFER_OK);
    }

    /**
     * @inheritdoc IRule
     */
    function canReturnTransferRestrictionCode(uint8 restrictionCode)
        public
        pure
        virtual
        override(IRule)
        returns (bool)
    {
        return restrictionCode == CODE_TRANSFER_REQUEST_NOT_APPROVED || restrictionCode == CODE_RULE_NOT_BOUND;
    }

    /**
     * @inheritdoc IERC1404
     */
    function messageForTransferRestriction(uint8 restrictionCode)
        public
        pure
        virtual
        override(IERC1404)
        returns (string memory)
    {
        if (restrictionCode == CODE_TRANSFER_REQUEST_NOT_APPROVED) {
            return TEXT_TRANSFER_REQUEST_NOT_APPROVED;
        } else if (restrictionCode == CODE_RULE_NOT_BOUND) {
            return TEXT_RULE_NOT_BOUND;
        }
        return TEXT_CODE_NOT_FOUND;
    }

    /*//////////////////////////////////////////////////////////////
                            INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    /**
     * @dev Consumes the approved request, or reverts. No effect for:
     * - a zero value: anyone can perform such a transferFrom without allowance, see CMTAT's {IRuleEngine};
     * - an exempt transfer without open request. An open request (WAIT, APPROVED or LOCKED) is executed,
     * otherwise it could be used for a second transfer.
     */
    function _transferred(address from, address to, uint256 value) internal virtual {
        if (value == 0) {
            return;
        }
        TransferRequest storage request = transferRequests[_requestKey(from, to, value)];
        if (_isExempt(from, to)) {
            if (_isOpen(request.status)) {
                _updateProcessedTransfer(request);
            }
            return;
        }
        require(
            _isApproved(request),
            RuleConditionalTransfer_InvalidTransfer(address(this), from, to, value, CODE_TRANSFER_REQUEST_NOT_APPROVED)
        );
        _updateProcessedTransfer(request);
    }

    /**
     * @dev Returns true if the request can be executed now: approved by the operator and not expired, or
     * waiting for longer than the automatic approval delay, if this option is active
     */
    function _isApproved(TransferRequest storage request) internal view virtual returns (bool) {
        if (request.status == STATUS.APPROVED || request.status == STATUS.LOCKED) {
            return block.timestamp <= request.maxTime;
        }
        return _isAutomaticallyApproved(request);
    }

    /**
     * @dev Returns true if the request can still lead to a transfer, now or after an approval
     */
    function _isOpen(STATUS status) internal pure virtual returns (bool) {
        return status == STATUS.WAIT || status == STATUS.APPROVED || status == STATUS.LOCKED;
    }

    function _bindRuleEngine(address ruleEngine_) internal virtual {
        require(ruleEngine_ != address(0), RuleConditionalTransfer_RuleEngineAddressZeroNotAllowed());
        require(ruleEngine == address(0), RuleConditionalTransfer_RuleEngineAlreadyBound());
        ruleEngine = ruleEngine_;
        emit RuleEngineBound(ruleEngine_);
    }

    /**
     * @dev ERC-165 interfaces common to the deployable contracts
     */
    function _supportsRuleInterface(bytes4 interfaceId) internal pure virtual returns (bool) {
        return interfaceId == RuleInterfaceId.IRULE_INTERFACE_ID
            || interfaceId == RuleInterfaceId.IRULE_LEGACY_INTERFACE_ID
            || interfaceId == RuleEngineInterfaceId.RULE_ENGINE_INTERFACE_ID
            || interfaceId == ERC1404ExtendInterfaceId.ERC1404EXTEND_INTERFACE_ID
            || interfaceId == ComplianceInterfaceId.ERC3643_COMPLIANCE_INTERFACE_ID
            || interfaceId == type(IERC7551Compliance).interfaceId;
    }

    /* ============ ACCESS CONTROL ============ */
    /**
     * @dev Uses `msg.sender` and not `_msgSender()`: a token or an engine never calls through the forwarder,
     * which could otherwise consume requests on their behalf without any transfer.
     */
    function _authorizeTransferExecution() internal view virtual {
        require(isTransferExecutor(msg.sender), RuleConditionalTransfer_TransferExecutorUnauthorized(msg.sender));
    }

    /* ============ ERC-2771 ============ */
    function _msgSender() internal view virtual override(ERC2771Context, Context) returns (address sender) {
        return ERC2771Context._msgSender();
    }

    function _msgData() internal view virtual override(ERC2771Context, Context) returns (bytes calldata) {
        return ERC2771Context._msgData();
    }

    function _contextSuffixLength() internal view virtual override(ERC2771Context, Context) returns (uint256) {
        return ERC2771Context._contextSuffixLength();
    }
}
