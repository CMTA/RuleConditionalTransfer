// SPDX-License-Identifier: MPL-2.0

pragma solidity ^0.8.27;

/* ==== OpenZeppelin === */
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Context} from "@openzeppelin/contracts/utils/Context.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
/* ==== CMTAT === */
import {IRuleEngine} from "CMTAT/interfaces/engine/IRuleEngine.sol";
/* ==== Rules === */
import {Ownable2StepERC165Module} from "Rules/modules/Ownable2StepERC165Module.sol";
/* ==== Rule === */
import {RuleConditionalTransferBase} from "./abstract/RuleConditionalTransferBase.sol";

/**
 * @title RuleConditionalTransferOwnable2Step
 * @notice Conditional transfer rule managed by a single owner, whose transfer requires two steps.
 */
contract RuleConditionalTransferOwnable2Step is RuleConditionalTransferBase, Ownable2Step, Ownable2StepERC165Module {
    /**
     * @param owner_ Address of the owner, which manages the requests, the options and the bindings
     * @param forwarderIrrevocable Address of the forwarder, required for the gasless support
     * @param ruleEngineContract RuleEngine to bind, or the zero address to bind it (or a token) later
     * @param options_ initial options
     */
    constructor(address owner_, address forwarderIrrevocable, IRuleEngine ruleEngineContract, OPTION memory options_)
        RuleConditionalTransferBase(forwarderIrrevocable, ruleEngineContract, options_)
        Ownable(owner_)
    {}

    /* ============ ERC-165 ============ */
    /**
     * @inheritdoc IERC165
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(Ownable2StepERC165Module, IERC165)
        returns (bool)
    {
        return _supportsRuleInterface(interfaceId) || Ownable2StepERC165Module.supportsInterface(interfaceId);
    }

    /* ============ ACCESS CONTROL ============ */
    function _authorizeRuleOperator() internal view virtual override onlyOwner {}

    function _onlyComplianceManager() internal view virtual override onlyOwner {}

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
