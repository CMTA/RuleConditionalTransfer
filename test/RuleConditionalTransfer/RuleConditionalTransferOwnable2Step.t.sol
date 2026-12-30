// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {RuleInterfaceId} from "RuleEngine/modules/library/RuleInterfaceId.sol";
import {OwnableInterfaceId} from "RuleEngine/modules/library/OwnableInterfaceId.sol";
import {RuleConditionalTransferOwnable2Step} from "src/RuleConditionalTransferOwnable2Step.sol";
import "../HelperContract.sol";

/**
 * @title Access control of the Ownable2Step version. The behavior is tested in the topology suite.
 */
contract RuleConditionalTransferOwnable2StepTest is Test, HelperContract {
    address constant OWNER = address(0xA1);
    address constant NEW_OWNER = address(0xA2);
    address constant FORWARDER = address(0xF0);
    RuleConditionalTransferOwnable2Step rule;

    function setUp() public {
        rule = new RuleConditionalTransferOwnable2Step(OWNER, FORWARDER, IRuleEngine(ZERO_ADDRESS), _defaultOptions());
    }

    function testCannotDeployWithOwnerZero() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, ZERO_ADDRESS));
        new RuleConditionalTransferOwnable2Step(ZERO_ADDRESS, FORWARDER, IRuleEngine(ZERO_ADDRESS), _defaultOptions());
    }

    /// @dev Every restricted function, called by an account which is not the owner
    function testOnlyOwnerCanCallRestrictedFunctions() public {
        uint256[] memory ids = new uint256[](1);
        bool[] memory flags = new bool[](1);
        TransferRequestKeyElement[] memory keys = new TransferRequestKeyElement[](1);
        bytes[] memory calls = new bytes[](20);
        calls[0] = abi.encodeCall(rule.setConditionalWhitelist, (IAddressList(ZERO_ADDRESS)));
        calls[1] = abi.encodeCall(rule.setIssuanceOptions, (ISSUANCE(true, true)));
        calls[2] = abi.encodeCall(rule.setAutomaticTransfer, (AUTOMATIC_TRANSFER(true, IERC20(ATTACKER))));
        calls[3] = abi.encodeCall(rule.setTimeLimit, (TIME_LIMIT(0, 0)));
        calls[4] = abi.encodeCall(rule.setAutomaticApproval, (AUTOMATIC_APPROVAL(true, 0)));
        calls[5] = abi.encodeCall(rule.createTransferRequestWithApproval, (keys[0]));
        calls[6] = abi.encodeCall(rule.approveTransferRequest, (keys[0], 0, true));
        calls[7] = abi.encodeCall(rule.approveTransferRequestWithId, (0, true));
        calls[8] = abi.encodeCall(rule.resetRequestStatus, (0));
        calls[9] = abi.encodeCall(rule.approveTransferRequestBatchWithId, (ids, flags));
        calls[10] = abi.encodeCall(rule.approveTransferRequestBatch, (keys, ids, flags));
        calls[11] = abi.encodeCall(rule.createTransferRequestWithApprovalBatch, (keys));
        calls[12] = abi.encodeCall(rule.resetRequestStatusBatch, (ids));
        calls[13] = abi.encodeCall(rule.bindToken, (ATTACKER));
        calls[14] = abi.encodeCall(rule.unbindToken, (ATTACKER));
        calls[15] = abi.encodeCall(rule.bindRuleEngine, (ATTACKER));
        calls[16] = abi.encodeCall(rule.unbindRuleEngine, ());
        calls[17] = abi.encodeCall(rule.createTransferRequestWithLockedApproval, (keys[0], 1));
        calls[18] = abi.encodeCall(rule.createTransferRequestWithLockedApprovalBatch, (keys, 1));
        calls[19] = abi.encodeCall(rule.changeLockDeadline, (0, 1));
        for (uint256 i = 0; i < calls.length; ++i) {
            vm.prank(ATTACKER);
            (bool ok, bytes memory ret) = address(rule).call(calls[i]);
            assertFalse(ok);
            assertEq(ret, abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, ATTACKER));
        }
    }

    function testOwnershipTransferRequiresTwoSteps() public {
        vm.prank(OWNER);
        rule.transferOwnership(NEW_OWNER);
        assertEq(rule.owner(), OWNER);
        vm.prank(NEW_OWNER);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, NEW_OWNER));
        rule.bindToken(ADDRESS3);
        vm.startPrank(NEW_OWNER);
        rule.acceptOwnership();
        rule.bindToken(ADDRESS3);
        vm.stopPrank();
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, OWNER));
        rule.unbindToken(ADDRESS3);
    }

    function testOwnerCannotCallTheTransferHooks() public {
        vm.startPrank(OWNER);
        rule.bindToken(ADDRESS3);
        vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_TransferExecutorUnauthorized.selector, OWNER));
        rule.transferred(ADDRESS1, ADDRESS2, 1);
        vm.stopPrank();
    }

    function testOwnerCanUseTheForwarder() public {
        vm.prank(FORWARDER);
        (bool ok,) = address(rule).call(abi.encodePacked(abi.encodeCall(rule.bindToken, (ADDRESS3)), OWNER));
        assertTrue(ok);
        assertEq(rule.getTokenBound(), ADDRESS3);
    }

    function testInterfacesAndVersion() public view {
        assertTrue(rule.supportsInterface(RuleInterfaceId.IRULE_INTERFACE_ID));
        assertTrue(rule.supportsInterface(OwnableInterfaceId.IERC173_INTERFACE_ID));
        assertTrue(rule.supportsInterface(type(IERC165).interfaceId));
        assertFalse(rule.supportsInterface(type(IAccessControl).interfaceId));
        assertFalse(rule.supportsInterface(0xffffffff));
        assertEq(rule.version(), "0.3.0");
    }
}
