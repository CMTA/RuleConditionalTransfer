// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ICMTATConstructor, CMTATStandalone} from "CMTATv3.0.0/deployment/CMTATStandalone.sol";
import {IRuleEngine as IRuleEngineV300} from "CMTATv3.0.0/interfaces/engine/IRuleEngine.sol";
import {ISnapshotEngine} from "CMTATv3.0.0/interfaces/engine/ISnapshotEngine.sol";
import {IERC1643} from "CMTATv3.0.0/interfaces/engine/IDocumentEngine.sol";
import {IERC1643CMTAT} from "CMTATv3.0.0/interfaces/tokenization/draft-IERC1643CMTAT.sol";
import {RuleConditionalTransferLight} from "Rules/rules/operation/RuleConditionalTransferLight.sol";
import {RuleConditionalTransferBase} from "src/abstract/RuleConditionalTransferBase.sol";
import {RuleConditionalTransferOwnable2Step} from "src/RuleConditionalTransferOwnable2Step.sol";
import "../HelperContract.sol";

/// @notice Functions common to CMTAT v3.0.0 and v3.3.0
interface ICMTATCommon {
    function mint(address account, uint256 value) external;
    function burn(address account, uint256 value) external;
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
    function approve(address spender, uint256 value) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function setRuleEngine(address ruleEngine_) external;
    function batchTransfer(address[] calldata tos, uint256[] calldata values) external returns (bool);
    function canTransfer(address from, address to, uint256 value) external view returns (bool);
    function detectTransferRestriction(address from, address to, uint256 value) external view returns (uint8);
    function messageForTransferRestriction(uint8 code) external view returns (string memory);
}

/**
 * @title The same scenarios on both CMTAT versions, both topologies and both deployable contracts
 */
abstract contract TopologyTest is Test, HelperContract {
    uint256 constant VALUE = 10;
    ICMTATCommon internal token;
    RuleConditionalTransferBase internal rule;

    function _isV300() internal pure virtual returns (bool);
    function _viaEngine() internal pure virtual returns (bool);
    function _isOwnable() internal pure virtual returns (bool);

    function _deployV300() private returns (address) {
        return address(
            new CMTATStandalone(
                ZERO_ADDRESS,
                DEFAULT_ADMIN_ADDRESS,
                ICMTATConstructor.ERC20Attributes("CMTA Token", "CMTAT", 0),
                ICMTATConstructor.ExtraInformationAttributes(
                    "CMTAT_ISIN", IERC1643CMTAT.DocumentInfo("Terms", "https://cmta.ch", bytes32(0)), "CMTAT_info"
                ),
                ICMTATConstructor.Engine(
                    IRuleEngineV300(ZERO_ADDRESS), ISnapshotEngine(ZERO_ADDRESS), IERC1643(ZERO_ADDRESS)
                )
            )
        );
    }

    function setUp() public {
        token = ICMTATCommon(_isV300() ? _deployV300() : address(new CMTATDeployment().cmtat()));
        rule = _isOwnable()
            ? RuleConditionalTransferBase(
                new RuleConditionalTransferOwnable2Step(
                    DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, IRuleEngine(ZERO_ADDRESS), _defaultOptions()
                )
            )
            : new RuleConditionalTransfer(
                DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, IRuleEngine(ZERO_ADDRESS), _defaultOptions()
            );
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        token.mint(ADDRESS1, 100);
        if (_viaEngine()) {
            ruleEngineMock = new RuleEngine(DEFAULT_ADMIN_ADDRESS, address(token));
            ruleEngineMock.addRule(rule);
            rule.bindRuleEngine(address(ruleEngineMock));
            token.setRuleEngine(address(ruleEngineMock));
        } else {
            rule.bindToken(address(token));
            token.setRuleEngine(address(rule));
        }
        vm.stopPrank();
    }

    function _expectNotApproved(address from, address to) internal {
        vm.expectRevert(
            abi.encodeWithSelector(RuleConditionalTransfer_InvalidTransfer.selector, address(rule), from, to, VALUE, 46)
        );
    }

    function _approveRequest(address from, address to) internal {
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        rule.createTransferRequestWithApproval(TransferRequestKeyElement({from: from, to: to, value: VALUE}));
    }

    function _executed() internal view returns (uint256) {
        return rule.getRequestByStatus(STATUS.EXECUTED).length;
    }

    function testRequestApproveTransfer() public {
        assertEq(token.detectTransferRestriction(ADDRESS1, ADDRESS2, VALUE), 46);
        assertEq(token.messageForTransferRestriction(46), TEXT_TRANSFER_REQUEST_NOT_APPROVED);
        assertFalse(token.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        vm.startPrank(ADDRESS1);
        _expectNotApproved(ADDRESS1, ADDRESS2);
        token.transfer(ADDRESS2, VALUE);
        rule.createTransferRequest(ADDRESS2, VALUE);
        _expectNotApproved(ADDRESS1, ADDRESS2);
        token.transfer(ADDRESS2, VALUE);
        vm.stopPrank();
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        rule.approveTransferRequestWithId(0, true);
        assertTrue(token.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        vm.startPrank(ADDRESS1);
        token.transfer(ADDRESS2, VALUE);
        _expectNotApproved(ADDRESS1, ADDRESS2);
        token.transfer(ADDRESS2, VALUE);
        vm.stopPrank();
        assertEq(token.balanceOf(ADDRESS2), VALUE);
    }

    function testTransferFrom() public {
        vm.prank(ADDRESS1);
        token.approve(ADDRESS3, 2 * VALUE);
        _approveRequest(ADDRESS1, ADDRESS2);
        vm.startPrank(ADDRESS3);
        token.transferFrom(ADDRESS1, ADDRESS2, VALUE);
        _expectNotApproved(ADDRESS1, ADDRESS2);
        token.transferFrom(ADDRESS1, ADDRESS2, VALUE);
        vm.stopPrank();
        assertEq(_executed(), 1);
    }

    function testMintAndBurn() public {
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        _expectNotApproved(ZERO_ADDRESS, ADDRESS1);
        token.mint(ADDRESS1, VALUE);
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        _expectNotApproved(ADDRESS1, ZERO_ADDRESS);
        token.burn(ADDRESS1, VALUE);
        // With a request
        _approveRequest(ZERO_ADDRESS, ADDRESS1);
        _approveRequest(ADDRESS1, ZERO_ADDRESS);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        token.mint(ADDRESS1, VALUE);
        token.burn(ADDRESS1, VALUE);
        assertEq(_executed(), 2);
        // With the options
        rule.setIssuanceOptions(ISSUANCE(true, true));
        token.mint(ADDRESS1, VALUE);
        token.burn(ADDRESS1, VALUE);
        vm.stopPrank();
        assertEq(token.balanceOf(ADDRESS1), 100);
    }

    function testMinterBatchTransferConsumesEachRequest() public {
        // The minter is the holder of the tokens
        _approveRequest(ZERO_ADDRESS, DEFAULT_ADMIN_ADDRESS);
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        token.mint(DEFAULT_ADMIN_ADDRESS, VALUE);
        address[] memory tos = new address[](2);
        tos[0] = ADDRESS1;
        tos[1] = ADDRESS2;
        uint256[] memory values = new uint256[](2);
        values[0] = 4;
        values[1] = 6;
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        rule.createTransferRequestWithApproval(TransferRequestKeyElement(DEFAULT_ADMIN_ADDRESS, ADDRESS1, 4));
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_InvalidTransfer.selector, address(rule), DEFAULT_ADMIN_ADDRESS, ADDRESS2, 6, 46
            )
        );
        token.batchTransfer(tos, values);
        rule.createTransferRequestWithApproval(TransferRequestKeyElement(DEFAULT_ADMIN_ADDRESS, ADDRESS2, 6));
        token.batchTransfer(tos, values);
        vm.stopPrank();
        assertEq(_executed(), 3);
    }

    function testAutomaticTransfer() public {
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        rule.setAutomaticTransfer(AUTOMATIC_TRANSFER(true, IERC20(address(token))));
        vm.startPrank(ADDRESS1);
        token.approve(address(rule), VALUE);
        rule.createTransferRequest(ADDRESS2, VALUE);
        vm.stopPrank();
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        rule.approveTransferRequestWithId(0, true);
        assertEq(token.balanceOf(ADDRESS2), VALUE);
        assertEq(_executed(), 1);
    }

    function testWhitelistedTransferFromExecutesTheRequest() public {
        _approveRequest(ADDRESS1, ADDRESS2);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleWhitelist = new RuleWhitelist(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, false, true);
        ruleWhitelist.addAddress(ADDRESS1);
        ruleWhitelist.addAddress(ADDRESS2);
        rule.setConditionalWhitelist(ruleWhitelist);
        vm.stopPrank();
        vm.prank(ADDRESS1);
        token.approve(ADDRESS3, 2 * VALUE);
        vm.startPrank(ADDRESS3);
        token.transferFrom(ADDRESS1, ADDRESS2, VALUE);
        assertEq(_executed(), 1);
        token.transferFrom(ADDRESS1, ADDRESS2, VALUE);
        vm.stopPrank();
        assertEq(token.balanceOf(ADDRESS2), 2 * VALUE);
    }

    function testZeroValueTransferFromByAnyone() public {
        _approveRequest(ADDRESS1, ADDRESS2);
        vm.prank(ATTACKER);
        token.transferFrom(ADDRESS1, ADDRESS2, 0);
        assertEq(_executed(), 0);
    }

    function testUnboundRuleBlocksTransfers() public {
        _approveRequest(ADDRESS1, ADDRESS2);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        if (_viaEngine()) {
            rule.unbindRuleEngine();
        } else {
            rule.unbindToken(address(token));
        }
        vm.stopPrank();
        assertEq(token.detectTransferRestriction(ADDRESS1, ADDRESS2, VALUE), 85);
        vm.prank(ADDRESS1);
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_TransferExecutorUnauthorized.selector,
                _viaEngine() ? address(ruleEngineMock) : address(token)
            )
        );
        token.transfer(ADDRESS2, VALUE);
    }
}

contract V330EngineTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return false;
    }

    function _viaEngine() internal pure override returns (bool) {
        return true;
    }

    function _isOwnable() internal pure override returns (bool) {
        return false;
    }

    /// @dev Code 46 is shared: the message must be the same, whichever rule answers
    function testSharedCodeHasTheSameMessageAsTheLightRule() public {
        RuleConditionalTransferLight light = new RuleConditionalTransferLight(DEFAULT_ADMIN_ADDRESS);
        assertEq(light.CODE_TRANSFER_REQUEST_NOT_APPROVED(), rule.CODE_TRANSFER_REQUEST_NOT_APPROVED());
        assertEq(light.messageForTransferRestriction(46), rule.messageForTransferRestriction(46));
        assertEq(light.messageForTransferRestriction(85), rule.messageForTransferRestriction(85));
    }
}

contract V330DirectTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return false;
    }

    function _viaEngine() internal pure override returns (bool) {
        return false;
    }

    function _isOwnable() internal pure override returns (bool) {
        return false;
    }
}

contract V300EngineTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return true;
    }

    function _viaEngine() internal pure override returns (bool) {
        return true;
    }

    function _isOwnable() internal pure override returns (bool) {
        return false;
    }
}

contract V300DirectTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return true;
    }

    function _viaEngine() internal pure override returns (bool) {
        return false;
    }

    function _isOwnable() internal pure override returns (bool) {
        return false;
    }
}

contract V330EngineOwnableTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return false;
    }

    function _viaEngine() internal pure override returns (bool) {
        return true;
    }

    function _isOwnable() internal pure override returns (bool) {
        return true;
    }
}

contract V330DirectOwnableTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return false;
    }

    function _viaEngine() internal pure override returns (bool) {
        return false;
    }

    function _isOwnable() internal pure override returns (bool) {
        return true;
    }
}

contract V300EngineOwnableTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return true;
    }

    function _viaEngine() internal pure override returns (bool) {
        return true;
    }

    function _isOwnable() internal pure override returns (bool) {
        return true;
    }
}

contract V300DirectOwnableTest is TopologyTest {
    function _isV300() internal pure override returns (bool) {
        return true;
    }

    function _viaEngine() internal pure override returns (bool) {
        return false;
    }

    function _isOwnable() internal pure override returns (bool) {
        return true;
    }
}
