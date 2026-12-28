// SPDX-License-Identifier: MPL-2.0

pragma solidity ^0.8.27;

/* ==== OpenZeppelin === */
import {AccessControlEnumerable} from "@openzeppelin/contracts/access/extensions/AccessControlEnumerable.sol";
import {Context} from "@openzeppelin/contracts/utils/Context.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
/* ==== CMTAT === */
import {IRuleEngine} from "CMTAT/interfaces/engine/IRuleEngine.sol";
/* ==== RuleEngine === */
import {ERC3643ComplianceRolesStorage} from "RuleEngine/modules/library/ERC3643ComplianceRolesStorage.sol";
/* ==== Rules === */
import {AccessControlModuleStandalone} from "Rules/modules/AccessControlModuleStandalone.sol";
/* ==== Rule === */
import {RuleConditionalTransferBase} from "./abstract/RuleConditionalTransferBase.sol";

/**
 * @title RuleConditionalTransfer
 * @notice Conditional transfer rule with role-based access control. The default admin has all the roles.
 */
contract RuleConditionalTransfer is
    AccessControlModuleStandalone,
    RuleConditionalTransferBase,
    ERC3643ComplianceRolesStorage
{
    /// @notice Role allowed to manage the requests and the options
    bytes32 public constant RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE =
        keccak256("RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE");

    /**
     * @param admin Address of the contract (Access Control)
     * @param forwarderIrrevocable Address of the forwarder, required for the gasless support
     * @param ruleEngineContract RuleEngine to bind, or the zero address to bind it (or a token) later
     * @param options_ initial options
     */
    constructor(address admin, address forwarderIrrevocable, IRuleEngine ruleEngineContract, OPTION memory options_)
        AccessControlModuleStandalone(admin)
        RuleConditionalTransferBase(forwarderIrrevocable, ruleEngineContract, options_)
    {}

    /* ============ ERC-165 ============ */
    /**
     * @inheritdoc IERC165
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(AccessControlEnumerable, IERC165)
        returns (bool)
    {
        return _supportsRuleInterface(interfaceId) || AccessControlEnumerable.supportsInterface(interfaceId);
    }

    /* ============ ACCESS CONTROL ============ */
    function _authorizeRuleOperator()
        internal
        view
        virtual
        override
        onlyRole(RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE)
    {}

    function _onlyComplianceManager() internal view virtual override onlyRole(COMPLIANCE_MANAGER_ROLE) {}

    /* ============ ERC-2771 ============ */
    function _msgSender()
        internal
        view
        virtual
        override(Context, RuleConditionalTransferBase)
        returns (address sender)
    {
        return RuleConditionalTransferBase._msgSender();
    }

    function _msgData() internal view virtual override(Context, RuleConditionalTransferBase) returns (bytes calldata) {
        return RuleConditionalTransferBase._msgData();
    }

    function _contextSuffixLength()
        internal
        view
        virtual
        override(Context, RuleConditionalTransferBase)
        returns (uint256)
    {
        return RuleConditionalTransferBase._contextSuffixLength();
    }
}
