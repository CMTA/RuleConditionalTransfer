// SPDX-License-Identifier: MPL-2.0

pragma solidity ^0.8.27;

/* ==== OpenZeppelin === */
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
/* ==== Rules === */
import {IAddressList} from "Rules/rules/interfaces/IAddressList.sol";
import {RuleBindingInvariantStorage} from "Rules/rules/operation/abstract/RuleBindingInvariantStorage.sol";
import {
    RuleConditionalTransferInvariantStorage as RuleConditionalTransferCodeStorage
} from "Rules/rules/operation/abstract/RuleConditionalTransferInvariantStorage.sol";
import {RuleSharedInvariantStorage} from "Rules/rules/validation/abstract/invariant/RuleSharedInvariantStorage.sol";

/**
 * @title RuleConditionalTransferStorageTypes
 * @notice Types, events and errors of the rule.
 * @dev The restriction codes and their messages come from CMTA/Rules, because a RuleEngine answers
 * `messageForTransferRestriction` from the first rule claiming a code:
 * - 46 `CODE_TRANSFER_REQUEST_NOT_APPROVED`, shared with `RuleConditionalTransferLight`;
 * - 85 `CODE_RULE_NOT_BOUND`, shared with the other stateful rules.
 */
abstract contract RuleConditionalTransferStorageTypes is
    RuleSharedInvariantStorage,
    RuleBindingInvariantStorage,
    RuleConditionalTransferCodeStorage
{
    /* ============ Enum ============ */
    enum STATUS {
        NONE,
        WAIT,
        APPROVED,
        DENIED,
        EXECUTED,
        // Approved by the operator, and protected from the token holder until `maxTime`
        LOCKED
    }

    /* ============ Struct ============ */
    /**
     * @dev Performs the transfer automatically when the operator approves a request.
     * The token holder must first approve the rule to spend their tokens (standard ERC-20 approval).
     * If the allowance or the balance is not sufficient, the request is approved without performing the transfer.
     */
    struct AUTOMATIC_TRANSFER {
        bool isActivate;
        IERC20 cmtat;
    }

    struct ISSUANCE {
        // Authorize mint without the need of approval
        bool authorizedMintWithoutApproval;
        // Authorize burn without the need of approval
        bool authorizedBurnWithoutApproval;
    }

    struct TIME_LIMIT {
        // time limit for an operator to approve a request
        uint256 timeLimitToApprove;
        // once a request is approved, time limit for the token holder to perform the transfer
        uint256 timeLimitToTransfer;
    }

    struct AUTOMATIC_APPROVAL {
        bool isActivate;
        /**
         * If the transfer is not approved or denied within {timeLimitBeforeAutomaticApproval},
         * the request is considered as approved during a transfer.
         */
        uint256 timeLimitBeforeAutomaticApproval;
    }

    struct OPTION {
        ISSUANCE issuance;
        TIME_LIMIT timeLimit;
        AUTOMATIC_APPROVAL automaticApproval;
        AUTOMATIC_TRANSFER automaticTransfer;
    }

    struct TransferRequestKeyElement {
        address from;
        address to;
        uint256 value;
    }

    /**
     * @dev `askTime`, `maxTime` and `status` share one storage slot, which is written by each change of status.
     * A `maxTime` of type(uint64).max means no limit.
     */
    struct TransferRequest {
        bytes32 key;
        uint256 id;
        TransferRequestKeyElement keyElement;
        uint64 askTime;
        uint64 maxTime;
        STATUS status;
    }

    /* ============ Custom error ============ */
    /* ==== Requests === */
    error RuleConditionalTransfer_Wrong_Status();
    error RuleConditionalTransfer_timeExceeded();
    error RuleConditionalTransfer_TransferDenied();
    error RuleConditionalTransfer_InvalidId();
    error RuleConditionalTransfer_InvalidSender();
    error RuleConditionalTransfer_InvalidValueApproved();
    error RuleConditionalTransfer_CannotDeniedPartially();
    error RuleConditionalTransfer_InvalidLengthArray();
    error RuleConditionalTransfer_EmptyArray();
    /// @notice A transfer of zero tokens never needs an approval, so a request for it is meaningless.
    error RuleConditionalTransfer_ZeroValueNotAllowed();
    /// @notice The automatic approval delay has passed without an answer: the request can no longer be refused.
    error RuleConditionalTransfer_AlreadyApprovedAutomatically();
    /// @notice The approval is locked by the operator until its deadline. The holder can not change it before.
    error RuleConditionalTransfer_RequestLocked(uint256 id);
    /// @notice The deadline of a locked approval is in the past, or type(uint64).max which means no limit.
    error RuleConditionalTransfer_InvalidDeadline(uint64 deadline);
    /* ==== Transfer === */
    /// @notice The transfer has no valid approved request.
    error RuleConditionalTransfer_InvalidTransfer(address rule, address from, address to, uint256 value, uint8 code);
    /// @notice The caller is neither the bound token nor the bound RuleEngine.
    error RuleConditionalTransfer_TransferExecutorUnauthorized(address account);
    /**
     * @notice The automatic transfer succeeded, but this rule was not called back.
     * @dev The configured token does not use this rule, or a binding is missing. Without this check, the
     * approval would survive the transfer and allow a second one.
     */
    error RuleConditionalTransfer_ApprovalNotConsumed(address token, address from, address to, uint256 value);
    /* ==== Configuration === */
    error RuleConditionalTransfer_TokenAlreadyBound();
    error RuleConditionalTransfer_RuleEngineAddressZeroNotAllowed();
    error RuleConditionalTransfer_RuleEngineAlreadyBound();
    error RuleConditionalTransfer_RuleEngineNotBound();
    /// @notice The address is not an allow-list from CMTA/Rules (a deny-list would invert its meaning).
    error RuleConditionalTransfer_InvalidWhitelist(address whitelist);

    /* ============ Events ============ */
    /* ==== Requests === */
    event transferProcessed(bytes32 indexed key, address indexed from, address indexed to, uint256 value, uint256 id);
    event transferWaiting(bytes32 indexed key, address indexed from, address indexed to, uint256 value, uint256 id);
    event transferApproved(bytes32 indexed key, address indexed from, address indexed to, uint256 value, uint256 id);
    event transferLocked(
        bytes32 indexed key, address indexed from, address indexed to, uint256 value, uint256 id, uint64 deadline
    );
    event transferDenied(bytes32 indexed key, address indexed from, address indexed to, uint256 value, uint256 id);
    event transferReset(bytes32 indexed key, address indexed from, address indexed to, uint256 value, uint256 id);
    /* ==== Configuration === */
    event WhitelistConditionalTransfer(IAddressList indexed whitelistConditionalTransfer);
    event RuleEngineBound(address indexed ruleEngine);
    event RuleEngineUnbound(address indexed ruleEngine);
    event IssuanceOptionsUpdated(ISSUANCE issuance);
    event TimeLimitUpdated(TIME_LIMIT timeLimit);
    event AutomaticApprovalUpdated(AUTOMATIC_APPROVAL automaticApproval);
    event AutomaticTransferUpdated(AUTOMATIC_TRANSFER automaticTransfer);
}
