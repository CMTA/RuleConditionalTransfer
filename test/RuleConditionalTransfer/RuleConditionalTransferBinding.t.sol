// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {ITokenBinding} from "RuleEngine/interfaces/ITokenBinding.sol";
import {TokenBindingModuleInvariantStorage} from "RuleEngine/modules/library/TokenBindingModuleInvariantStorage.sol";
import {RuleInterfaceId} from "RuleEngine/modules/library/RuleInterfaceId.sol";
import {ComplianceInterfaceId} from "RuleEngine/modules/library/ComplianceInterfaceId.sol";
import {RuleEngineInterfaceId} from "CMTAT/library/RuleEngineInterfaceId.sol";
import {ERC1404ExtendInterfaceId} from "CMTAT/library/ERC1404ExtendInterfaceId.sol";
import {IERC7551Compliance} from "CMTAT/interfaces/tokenization/draft-IERC7551.sol";
import "../HelperContract.sol";

/**
 * @title Bindings, authorization of the transfer hooks, ERC-165 and version
 */
contract RuleConditionalTransferBindingTest is Test, HelperContract {
    address constant ENGINE = address(0xE1);
    address constant TOKEN = address(0x70);
    address constant FORWARDER = address(0xF0);
    uint256 constant VALUE = 10;

    function setUp() public {
        ruleConditionalTransfer =
            new RuleConditionalTransfer(DEFAULT_ADMIN_ADDRESS, FORWARDER, IRuleEngine(ZERO_ADDRESS), _defaultOptions());
    }

    function _approve() internal {
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(
            TransferRequestKeyElement({from: ADDRESS1, to: ADDRESS2, value: VALUE})
        );
    }

    function _status() internal view returns (STATUS) {
        return ruleConditionalTransfer.getRequestTrade(ADDRESS1, ADDRESS2, VALUE).status;
    }

    function _bindEngine() internal {
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.bindRuleEngine(ENGINE);
    }

    function _bindToken() internal {
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.bindToken(TOKEN);
    }

    function _expectUnauthorized(address caller) internal {
        vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_TransferExecutorUnauthorized.selector, caller));
    }

    /* ============ Binding ============ */
    function testConstructorBindsTheRuleEngine() public {
        vm.expectEmit(true, true, true, true);
        emit RuleEngineBound(ENGINE);
        RuleConditionalTransfer rule =
            new RuleConditionalTransfer(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, IRuleEngine(ENGINE), _defaultOptions());
        assertEq(rule.ruleEngine(), ENGINE);
        assertTrue(rule.isTransferExecutor(ENGINE));
        assertEq(rule.getTokenBound(), ZERO_ADDRESS);
    }

    function testConstructorEmitsTheOptions() public {
        OPTION memory o = _defaultOptions();
        o.issuance.authorizedMintWithoutApproval = true;
        vm.expectEmit();
        emit IssuanceOptionsUpdated(o.issuance);
        vm.expectEmit();
        emit TimeLimitUpdated(o.timeLimit);
        vm.expectEmit();
        emit AutomaticApprovalUpdated(o.automaticApproval);
        vm.expectEmit();
        emit AutomaticTransferUpdated(o.automaticTransfer);
        new RuleConditionalTransfer(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, IRuleEngine(ZERO_ADDRESS), o);
    }

    function testCanBindAndUnbindRuleEngine() public {
        vm.expectEmit(true, true, true, true, address(ruleConditionalTransfer));
        emit RuleEngineBound(ENGINE);
        _bindEngine();
        assertTrue(ruleConditionalTransfer.isTransferExecutor(ENGINE));

        vm.prank(DEFAULT_ADMIN_ADDRESS);
        vm.expectEmit(true, true, true, true, address(ruleConditionalTransfer));
        emit RuleEngineUnbound(ENGINE);
        ruleConditionalTransfer.unbindRuleEngine();
        assertEq(ruleConditionalTransfer.ruleEngine(), ZERO_ADDRESS);
        assertFalse(ruleConditionalTransfer.isTransferExecutor(ENGINE));
    }

    function testCannotBindRuleEngineZeroTwiceOrUnbindNone() public {
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_RuleEngineNotBound.selector);
        ruleConditionalTransfer.unbindRuleEngine();
        vm.expectRevert(RuleConditionalTransfer_RuleEngineAddressZeroNotAllowed.selector);
        ruleConditionalTransfer.bindRuleEngine(ZERO_ADDRESS);
        ruleConditionalTransfer.bindRuleEngine(ENGINE);
        vm.expectRevert(RuleConditionalTransfer_RuleEngineAlreadyBound.selector);
        ruleConditionalTransfer.bindRuleEngine(address(0xE2));
        vm.stopPrank();
    }

    function testCanBindOnlyOneToken() public {
        vm.expectEmit(true, true, true, true, address(ruleConditionalTransfer));
        emit ITokenBinding.TokenBound(TOKEN);
        _bindToken();
        assertEq(ruleConditionalTransfer.getTokenBound(), TOKEN);

        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_TokenAlreadyBound.selector);
        ruleConditionalTransfer.bindToken(address(0x71));
        ruleConditionalTransfer.unbindToken(TOKEN);
        assertFalse(ruleConditionalTransfer.isTransferExecutor(TOKEN));
        ruleConditionalTransfer.bindToken(address(0x71));
        vm.stopPrank();
        assertEq(ruleConditionalTransfer.getTokenBound(), address(0x71));
    }

    function testCannotBindTokenZero() public {
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        vm.expectRevert(TokenBindingModuleInvariantStorage.TokenBinding_InvalidTokenAddress.selector);
        ruleConditionalTransfer.bindToken(ZERO_ADDRESS);
    }

    function testOnlyComplianceManagerCanManageBindings() public {
        bytes memory err = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, ATTACKER, COMPLIANCE_MANAGER_ROLE
        );
        vm.startPrank(ATTACKER);
        vm.expectRevert(err);
        ruleConditionalTransfer.bindRuleEngine(ATTACKER);
        vm.expectRevert(err);
        ruleConditionalTransfer.unbindRuleEngine();
        vm.expectRevert(err);
        ruleConditionalTransfer.bindToken(ATTACKER);
        vm.expectRevert(err);
        ruleConditionalTransfer.unbindToken(TOKEN);
        vm.stopPrank();
    }

    function testRolesAreSeparated() public {
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.grantRole(COMPLIANCE_MANAGER_ROLE, ADDRESS3);
        ruleConditionalTransfer.grantRole(
            RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE, CONDITIONAL_TRANSFER_OPERATOR_ADDRESS
        );
        vm.stopPrank();
        // The compliance manager can bind, but not approve
        vm.startPrank(ADDRESS3);
        ruleConditionalTransfer.bindToken(TOKEN);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector,
                ADDRESS3,
                RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE
            )
        );
        ruleConditionalTransfer.createTransferRequestWithApproval(
            TransferRequestKeyElement({from: ADDRESS1, to: ADDRESS2, value: VALUE})
        );
        vm.stopPrank();
        // The operator can approve, but not bind
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector,
                CONDITIONAL_TRANSFER_OPERATOR_ADDRESS,
                COMPLIANCE_MANAGER_ROLE
            )
        );
        ruleConditionalTransfer.bindRuleEngine(ENGINE);
    }

    /* ============ Transfer hooks ============ */
    function testOnlyBoundCallersCanCallTheHooks() public {
        _bindEngine();
        _bindToken();
        _approve();
        address[3] memory callers = [ATTACKER, DEFAULT_ADMIN_ADDRESS, ADDRESS1];
        for (uint256 i = 0; i < callers.length; ++i) {
            vm.startPrank(callers[i]);
            _expectUnauthorized(callers[i]);
            ruleConditionalTransfer.transferred(ADDRESS1, ADDRESS2, VALUE);
            _expectUnauthorized(callers[i]);
            ruleConditionalTransfer.transferred(callers[i], ADDRESS1, ADDRESS2, VALUE);
            _expectUnauthorized(callers[i]);
            ruleConditionalTransfer.created(ADDRESS1, VALUE);
            _expectUnauthorized(callers[i]);
            ruleConditionalTransfer.destroyed(ADDRESS1, VALUE);
            vm.stopPrank();
        }
        assertEq(uint256(_status()), uint256(STATUS.APPROVED));
    }

    function testUnauthorizedCallerRevertsEvenForZeroValue() public {
        _bindEngine();
        vm.prank(ATTACKER);
        _expectUnauthorized(ATTACKER);
        ruleConditionalTransfer.transferred(ADDRESS1, ADDRESS2, 0);
    }

    function testForwarderCannotImpersonateABoundCaller() public {
        _bindEngine();
        _bindToken();
        _approve();
        address[2] memory victims = [ENGINE, TOKEN];
        for (uint256 i = 0; i < 2; ++i) {
            vm.prank(FORWARDER);
            (bool ok, bytes memory ret) = address(ruleConditionalTransfer)
                .call(
                    abi.encodePacked(
                        abi.encodeWithSignature("transferred(address,address,uint256)", ADDRESS1, ADDRESS2, VALUE),
                        victims[i]
                    )
                );
            assertFalse(ok);
            assertEq(
                ret, abi.encodeWithSelector(RuleConditionalTransfer_TransferExecutorUnauthorized.selector, FORWARDER)
            );
        }
        assertEq(uint256(_status()), uint256(STATUS.APPROVED));
    }

    function testBothTransferredOverloadsConsumeTheRequest() public {
        _bindEngine();
        _bindToken();
        _approve();
        vm.prank(ENGINE);
        ruleConditionalTransfer.transferred(ADDRESS1, ADDRESS2, VALUE);
        assertEq(uint256(_status()), uint256(STATUS.EXECUTED));
        _approve();
        vm.prank(TOKEN);
        ruleConditionalTransfer.transferred(ATTACKER, ADDRESS1, ADDRESS2, VALUE);
        assertEq(uint256(_status()), uint256(STATUS.EXECUTED));
    }

    function testCreatedAndDestroyedConsumeMintAndBurnRequests() public {
        _bindToken();
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(
            TransferRequestKeyElement({from: ZERO_ADDRESS, to: ADDRESS1, value: VALUE})
        );
        ruleConditionalTransfer.createTransferRequestWithApproval(
            TransferRequestKeyElement({from: ADDRESS1, to: ZERO_ADDRESS, value: VALUE})
        );
        vm.stopPrank();
        vm.startPrank(TOKEN);
        ruleConditionalTransfer.created(ADDRESS1, VALUE);
        ruleConditionalTransfer.destroyed(ADDRESS1, VALUE);
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_InvalidTransfer.selector,
                address(ruleConditionalTransfer),
                ZERO_ADDRESS,
                ADDRESS1,
                VALUE,
                46
            )
        );
        ruleConditionalTransfer.created(ADDRESS1, VALUE);
        vm.stopPrank();
        assertEq(ruleConditionalTransfer.getRequestByStatus(STATUS.EXECUTED).length, 2);
    }

    function testRequestsSurviveUnbinding() public {
        _bindEngine();
        _approve();
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.unbindRuleEngine();
        ruleConditionalTransfer.bindToken(TOKEN);
        vm.stopPrank();
        vm.prank(ENGINE);
        _expectUnauthorized(ENGINE);
        ruleConditionalTransfer.transferred(ADDRESS1, ADDRESS2, VALUE);
        vm.prank(TOKEN);
        ruleConditionalTransfer.transferred(ADDRESS1, ADDRESS2, VALUE);
        assertEq(uint256(_status()), uint256(STATUS.EXECUTED));
    }

    /* ============ Views ============ */
    function testUnboundRuleReportsNotBound() public {
        _approve();
        uint256[2] memory values = [uint256(0), VALUE];
        for (uint256 i = 0; i < 2; ++i) {
            assertEq(ruleConditionalTransfer.detectTransferRestriction(ADDRESS1, ADDRESS2, values[i]), 85);
            assertEq(ruleConditionalTransfer.detectTransferRestrictionFrom(ADDRESS3, ADDRESS1, ADDRESS2, values[i]), 85);
            assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, values[i]));
            assertFalse(ruleConditionalTransfer.canTransferFrom(ADDRESS3, ADDRESS1, ADDRESS2, values[i]));
        }
        // Either binding is enough
        _bindToken();
        assertTrue(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.unbindToken(TOKEN);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        _bindEngine();
        assertTrue(ruleConditionalTransfer.canTransferFrom(ADDRESS3, ADDRESS1, ADDRESS2, VALUE));
    }

    function testZeroAddressIsNeverATransferExecutor() public view {
        assertFalse(ruleConditionalTransfer.isTransferExecutor(ZERO_ADDRESS));
    }

    function testRestrictionCodesAndMessages() public view {
        assertEq(CODE_TRANSFER_REQUEST_NOT_APPROVED, 46);
        for (uint256 code = 0; code <= type(uint8).max; ++code) {
            // forge-lint: disable-next-line(unsafe-typecast)
            uint8 c = uint8(code);
            string memory message = ruleConditionalTransfer.messageForTransferRestriction(c);
            assertEq(ruleConditionalTransfer.canReturnTransferRestrictionCode(c), c == 46 || c == 85);
            if (c == 46) {
                assertEq(message, "ConditionalTransfer: The request is not approved");
            } else if (c == 85) {
                assertEq(message, "Rule not bound to a token or RuleEngine");
            } else {
                assertEq(message, "Unknown restriction code");
            }
        }
    }

    function testVersion() public view {
        assertEq(ruleConditionalTransfer.version(), "0.2.0");
    }

    function testSupportsInterface() public view {
        assertTrue(ruleConditionalTransfer.supportsInterface(RuleInterfaceId.IRULE_INTERFACE_ID));
        assertTrue(ruleConditionalTransfer.supportsInterface(RuleInterfaceId.IRULE_LEGACY_INTERFACE_ID));
        assertTrue(ruleConditionalTransfer.supportsInterface(RuleEngineInterfaceId.RULE_ENGINE_INTERFACE_ID));
        assertTrue(ruleConditionalTransfer.supportsInterface(ERC1404ExtendInterfaceId.ERC1404EXTEND_INTERFACE_ID));
        assertTrue(ruleConditionalTransfer.supportsInterface(ComplianceInterfaceId.ERC3643_COMPLIANCE_INTERFACE_ID));
        assertTrue(ruleConditionalTransfer.supportsInterface(type(IERC7551Compliance).interfaceId));
        assertTrue(ruleConditionalTransfer.supportsInterface(type(IAccessControl).interfaceId));
        assertTrue(ruleConditionalTransfer.supportsInterface(type(IERC165).interfaceId));
        assertFalse(ruleConditionalTransfer.supportsInterface(0xffffffff));
    }
}
