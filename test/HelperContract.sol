//SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
// CMTAT
import {CMTATStandardStandalone} from "CMTAT/deployment/CMTATStandardStandalone.sol";
import {IRuleEngine} from "CMTAT/interfaces/engine/IRuleEngine.sol";
// RuleEngine
import {RuleEngine} from "RuleEngine/deployment/accessControl/RuleEngine.sol";
import {IRule} from "RuleEngine/interfaces/IRule.sol";
// Rules
import {IAddressList} from "Rules/rules/interfaces/IAddressList.sol";
import {RuleWhitelist} from "Rules/rules/validation/deployment/RuleWhitelist.sol";
// RuleConditionalTransfer
import {RuleConditionalTransfer} from "src/RuleConditionalTransfer.sol";
import {RuleConditionalTransferInvariantStorage} from "src/abstract/RuleConditionalTransferInvariantStorage.sol";
// utils
import {CMTATDeployment} from "./utils/CMTATDeployment.sol";

/**
 * @title Constants used by the tests
 */
abstract contract HelperContract is RuleConditionalTransferInvariantStorage {
    // Test result
    uint256 internal resUint256;
    uint8 internal resUint8;
    bool internal resBool;
    string internal resString;
    // EOA to perform tests
    address constant ZERO_ADDRESS = address(0);
    // address(1) to address(9) are precompiles: harmless here, no call is made to them
    address constant DEFAULT_ADMIN_ADDRESS = address(1);
    address constant RULE_ENGINE_OPERATOR_ADDRESS = address(3);
    address constant CONDITIONAL_TRANSFER_OPERATOR_ADDRESS = address(9);
    address constant ATTACKER = address(4);
    address constant ADDRESS1 = address(5);
    address constant ADDRESS2 = address(6);
    address constant ADDRESS3 = address(7);
    // Roles
    bytes32 constant RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE = keccak256("RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE");
    bytes32 constant COMPLIANCE_MANAGER_ROLE = keccak256("COMPLIANCE_MANAGER_ROLE");

    uint256 DEFAULT_TIME_LIMIT_TO_APPROVE = 7 days;
    uint256 DEFAULT_TIME_LIMIT_TO_TRANSFER = 7 days;
    uint8 constant TRANSFER_OK = 0;

    // contract
    RuleWhitelist public ruleWhitelist;
    RuleConditionalTransfer public ruleConditionalTransfer;

    // CMTAT
    CMTATDeployment cmtatDeployment;
    CMTATStandardStandalone CMTAT_CONTRACT;

    // RuleEngine
    RuleEngine public ruleEngineMock;

    /**
     * @dev mint and burn need an approval, no automatic approval, no automatic transfer
     */
    function _defaultOptions() internal pure returns (OPTION memory options_) {
        options_.timeLimit = TIME_LIMIT({timeLimitToApprove: 7 days, timeLimitToTransfer: 30 days});
    }
}
