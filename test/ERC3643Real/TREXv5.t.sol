// SPDX-License-Identifier: MPL-2.0
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {IAccessManaged} from "@openzeppelin/contracts/access/manager/IAccessManaged.sol";
import {AccessManager} from "@openzeppelin/contracts/access/manager/AccessManager.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
// T-REX v5
import {ERC3643ErrorsLib} from "TREXv5/ERC-3643/ERC3643ErrorsLib.sol";
import {IERC3643} from "TREXv5/ERC-3643/IERC3643.sol";
import {ERC3643Token} from "TREXv5/ERC-3643/base/ERC3643Token.sol";
import {IModularCompliance} from "TREXv5/compliance/modular/IModularCompliance.sol";
import {MovementKindLib} from "TREXv5/compliance/modular/MovementKindLib.sol";
import {ErrorsLib} from "TREXv5/libraries/ErrorsLib.sol";
import {Token} from "TREXv5/token/Token.sol";
// RuleEngine
import {RuleEngine} from "RuleEngine/deployment/accessControl/RuleEngine.sol";
import {IRule} from "RuleEngine/interfaces/IRule.sol";
import {TokenBindingModuleInvariantStorage} from "RuleEngine/modules/library/TokenBindingModuleInvariantStorage.sol";
// RuleConditionalTransfer
import {RuleConditionalTransferStorageTypes} from "src/abstract/RuleConditionalTransferStorageTypes.sol";
import {RuleConditionalTransfer} from "src/RuleConditionalTransfer.sol";

/// @notice Identity registry with the functions called by the tokens. No access control.
contract IdentityRegistryV5Mock {
    mapping(address wallet => address) public identity;

    function registerIdentity(address wallet, address identity_, uint16) external {
        identity[wallet] = identity_;
    }

    function deleteIdentity(address wallet) external {
        delete identity[wallet];
    }

    function contains(address wallet) public view returns (bool) {
        return identity[wallet] != address(0);
    }

    function isVerified(address wallet) external view returns (bool) {
        return contains(wallet);
    }

    function isLocallyRegistered(address wallet) external view returns (bool) {
        return contains(wallet);
    }

    function investorCountry(address) external pure returns (uint16) {
        return 0;
    }
}

/// @notice Token with only the ERC-3643 part of T-REX v5
contract ERC3643BaseToken is ERC3643Token {
    address private immutable OWNER = msg.sender;

    function init(address registry, address compliance_) external initializer {
        __ERC20_init("ERC-3643 Token", "TREX");
        __Pausable_init();
        _initERC3643(registry, compliance_, address(0));
    }

    function _checkTokenAdmin(bytes4) internal view override {
        require(msg.sender == OWNER);
    }

    function _version() internal pure override returns (string memory) {
        return "test";
    }
}

/// @notice RuleEngine with the same authority as the token, the first condition of `setCompliance`
contract RuleEngineWithAuthority is RuleEngine {
    address public immutable authority;

    constructor(address admin, address authority_) RuleEngine(admin, address(0)) {
        authority = authority_;
    }
}

/**
 * @title Behavior common to the complete token of T-REX v5 and to its ERC-3643 part
 * @dev Run with `FOUNDRY_PROFILE=erc3643 forge test`. This contract is the administrator of the token.
 */
abstract contract TREXv5CommonTest is Test, RuleConditionalTransferStorageTypes {
    address constant ADMIN = address(101);
    address constant ALICE = address(103);
    address constant BOB = address(104);
    address constant SPENDER = address(105);
    address constant NEW_WALLET = address(107);
    address constant ALICE_ID = address(203);

    uint256 constant BALANCE = 100;
    uint256 constant VALUE = 10;

    IdentityRegistryV5Mock internal registry;
    RuleEngine internal engine;
    RuleConditionalTransfer internal rule;
    IERC3643 internal token;

    /// @dev Deploys the token, with the RuleEngine as compliance contract
    function _deployToken() internal virtual returns (IERC3643);

    function setUp() public {
        registry = new IdentityRegistryV5Mock();
        registry.registerIdentity(ALICE, ALICE_ID, 0);
        registry.registerIdentity(BOB, address(204), 0);
        engine = new RuleEngine(ADMIN, address(0));
        OPTION memory options;
        options.timeLimit = TIME_LIMIT({timeLimitToApprove: 7 days, timeLimitToTransfer: 30 days});
        rule = new RuleConditionalTransfer(ADMIN, address(0), engine, options);

        token = _deployToken();
        // Unlike v4, `init` does not bind the token
        assertFalse(engine.isTokenBound(address(token)));
        vm.startPrank(ADMIN);
        engine.addRule(IRule(address(rule)));
        engine.bindToken(address(token));
        vm.stopPrank();

        _approvedRequest(address(0), ALICE, BALANCE);
        token.mint(ALICE, BALANCE);
    }

    /* ============ Utils ============ */
    function _element(address from, address to, uint256 value)
        internal
        pure
        returns (TransferRequestKeyElement memory)
    {
        return TransferRequestKeyElement({from: from, to: to, value: value});
    }

    function _approvedRequest(address from, address to, uint256 value) internal {
        vm.prank(ADMIN);
        rule.createTransferRequestWithApproval(_element(from, to, value));
    }

    function _assertStatus(address from, address to, uint256 value, STATUS expected) internal view {
        assertEq(uint256(rule.getRequestTrade(from, to, value).status), uint256(expected), "status");
    }

    function _expectRuleRefusal(address from, address to, uint256 value) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_InvalidTransfer.selector,
                address(rule),
                from,
                to,
                value,
                CODE_TRANSFER_REQUEST_NOT_APPROVED
            )
        );
    }

    function _expectTransferRefused(address from, address to, uint256 value) internal {
        vm.prank(from);
        vm.expectRevert(ERC3643ErrorsLib.ComplianceNotFollowed.selector);
        token.transfer(to, value);
    }

    /// @dev Request of ALICE, with the automatic transfer active
    function _requestWithAutomaticTransfer() internal {
        vm.prank(ADMIN);
        rule.setAutomaticTransfer(AUTOMATIC_TRANSFER({isActivate: true, cmtat: IERC20(address(token))}));
        vm.startPrank(ALICE);
        token.approve(address(rule), VALUE);
        rule.createTransferRequest(BOB, VALUE);
        vm.stopPrank();
    }

    /* ============ Same behavior as T-REX v4 ============ */
    function testTransferNeedsAnApproval() public {
        _expectTransferRefused(ALICE, BOB, VALUE);
        vm.prank(ALICE);
        rule.createTransferRequest(BOB, VALUE);
        _expectTransferRefused(ALICE, BOB, VALUE);
        vm.prank(ADMIN);
        rule.approveTransferRequest(_element(ALICE, BOB, VALUE), 0, true);
        _expectTransferRefused(ALICE, BOB, VALUE + 1);

        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        assertEq(token.balanceOf(BOB), VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
        _expectTransferRefused(ALICE, BOB, VALUE);
    }

    function testMintNeedsAnApproval() public {
        vm.expectRevert(ERC3643ErrorsLib.ComplianceNotFollowed.selector);
        token.mint(BOB, VALUE);
        _approvedRequest(address(0), BOB, VALUE);
        vm.expectCall(address(engine), abi.encodeCall(engine.created, (BOB, VALUE)), 1);
        token.mint(BOB, VALUE);
        assertEq(token.balanceOf(BOB), VALUE);
        _assertStatus(address(0), BOB, VALUE, STATUS.EXECUTED);
    }

    function testBurnNeedsAnApproval() public {
        _expectRuleRefusal(ALICE, address(0), VALUE);
        token.burn(ALICE, VALUE);
        _approvedRequest(ALICE, address(0), VALUE);
        vm.expectCall(address(engine), abi.encodeCall(engine.destroyed, (ALICE, VALUE)), 1);
        token.burn(ALICE, VALUE);
        assertEq(token.balanceOf(ALICE), BALANCE - VALUE);
        _assertStatus(ALICE, address(0), VALUE, STATUS.EXECUTED);
    }

    function testMintAndBurnOptions() public {
        vm.prank(ADMIN);
        rule.setIssuanceOptions(ISSUANCE({authorizedMintWithoutApproval: true, authorizedBurnWithoutApproval: true}));
        token.mint(BOB, VALUE);
        token.burn(BOB, VALUE);
        assertEq(token.balanceOf(BOB), 0);
    }

    function testZeroTransferChangesNoRequest() public {
        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(ALICE);
        token.transfer(BOB, 0);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);
    }
}

/**
 * @title Complete token of T-REX v5: not compatible with a RuleEngine
 * @dev The token calls `canSpenderCall` and `agentTransferred`, which only the compliance contract of T-REX v5
 * has. The calls to a RuleEngine revert without data.
 */
contract TREXv5TokenTest is TREXv5CommonTest {
    /// @dev Required by `init`, only used for the transfers between chains
    address constant GATEWAY_REGISTRY = address(301);
    AccessManager internal manager;

    function _deployToken() internal override returns (IERC3643) {
        manager = new AccessManager(address(this));
        bytes memory init = abi.encodeCall(
            Token.init,
            ("T-REX v5", "TREX", 0, address(registry), address(engine), GATEWAY_REGISTRY, address(0), address(manager))
        );
        Token deployed = Token(address(new ERC1967Proxy(address(new Token()), init)));
        deployed.unpause();
        return IERC3643(address(deployed));
    }

    function _expectMissingFunction(bytes memory call) internal {
        vm.expectCall(address(engine), call, 1);
        vm.expectRevert(bytes(""));
    }

    /// @notice `init` accepts a RuleEngine, but `setCompliance` refuses it, even with the authority of the token
    function testSetComplianceRefusesARuleEngine() public {
        // A compliance contract can not be replaced once tokens exist
        token = _deployToken();
        RuleEngine other = new RuleEngine(ADMIN, address(0));
        vm.expectCall(address(other), abi.encodeCall(IAccessManaged.authority, ()), 1);
        vm.expectRevert(bytes(""));
        token.setCompliance(address(other));

        other = new RuleEngineWithAuthority(ADMIN, address(manager));
        vm.expectRevert(ErrorsLib.InvalidCompliance.selector);
        token.setCompliance(address(other));
    }

    /// @notice The compliance contract can only be replaced once the whole supply is burned
    function testCannotReplaceTheRuleEngineOnceTokensExist() public {
        RuleEngine other = new RuleEngineWithAuthority(ADMIN, address(manager));
        vm.expectRevert(ErrorsLib.TokenCirculating.selector);
        token.setCompliance(address(other));

        _approvedRequest(ALICE, address(0), BALANCE);
        token.burn(ALICE, BALANCE);
        vm.expectRevert(ErrorsLib.InvalidCompliance.selector);
        token.setCompliance(address(other));
    }

    /// @notice Transfer made by the identity contract of the holder
    function testIdentityTransferNeedsAnApproval() public {
        vm.prank(ALICE_ID);
        vm.expectRevert(ERC3643ErrorsLib.ComplianceNotFollowed.selector);
        Token(address(token)).identityTransfer(ALICE, BOB, VALUE);
        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(ALICE_ID);
        Token(address(token)).identityTransfer(ALICE, BOB, VALUE);
        assertEq(token.balanceOf(BOB), VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
    }

    function testTransferFromIsImpossible() public {
        vm.prank(ALICE);
        token.approve(SPENDER, VALUE);
        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(SPENDER);
        _expectMissingFunction(abi.encodeCall(IModularCompliance.canSpenderCall, (SPENDER, ALICE, BOB, VALUE)));
        token.transferFrom(ALICE, BOB, VALUE);
    }

    /// @notice The automatic transfer uses `transferFrom`: the operator can not approve the request
    function testApprovalWithAutomaticTransferIsImpossible() public {
        _requestWithAutomaticTransfer();
        vm.prank(ADMIN);
        _expectMissingFunction(abi.encodeCall(IModularCompliance.canSpenderCall, (address(rule), ALICE, BOB, VALUE)));
        rule.approveTransferRequest(_element(ALICE, BOB, VALUE), 0, true);
        _assertStatus(ALICE, BOB, VALUE, STATUS.WAIT);
    }

    function testForcedTransferIsImpossible() public {
        _approvedRequest(ALICE, BOB, VALUE);
        _expectMissingFunction(
            abi.encodeCall(IModularCompliance.agentTransferred, (ALICE, BOB, VALUE, MovementKindLib.FORCED_TRANSFER))
        );
        token.forcedTransfer(ALICE, BOB, VALUE);
    }

    function testRecoveryIsImpossible() public {
        _approvedRequest(ALICE, NEW_WALLET, BALANCE);
        _expectMissingFunction(
            abi.encodeCall(IModularCompliance.agentTransferred, (ALICE, NEW_WALLET, BALANCE, MovementKindLib.RECOVERY))
        );
        token.recoveryAddress(ALICE, NEW_WALLET, ALICE_ID);
    }
}

/// @title ERC-3643 part of T-REX v5: compatible with a RuleEngine
contract TREXv5BaseTokenTest is TREXv5CommonTest {
    function _deployToken() internal override returns (IERC3643) {
        ERC3643BaseToken deployed = new ERC3643BaseToken();
        deployed.init(address(registry), address(engine));
        return deployed;
    }

    /// @notice The transfers are blocked until the token is bound to the new RuleEngine
    function testReplaceTheRuleEngine() public {
        RuleEngine other = new RuleEngine(ADMIN, address(0));
        token.setCompliance(address(other));
        vm.prank(ALICE);
        vm.expectRevert(TokenBindingModuleInvariantStorage.TokenBinding_UnauthorizedCaller.selector);
        token.transfer(BOB, VALUE);

        vm.prank(ADMIN);
        other.bindToken(address(token));
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        // The new RuleEngine has no rule
        assertEq(token.balanceOf(BOB), VALUE);
    }

    function testTransferFromNeedsAnApproval() public {
        vm.prank(ALICE);
        token.approve(SPENDER, VALUE);
        vm.prank(SPENDER);
        vm.expectRevert(ERC3643ErrorsLib.ComplianceNotFollowed.selector);
        token.transferFrom(ALICE, BOB, VALUE);
        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(SPENDER);
        token.transferFrom(ALICE, BOB, VALUE);
        assertEq(token.balanceOf(BOB), VALUE);
    }

    function testAutomaticTransfer() public {
        _requestWithAutomaticTransfer();
        vm.prank(ADMIN);
        rule.approveTransferRequest(_element(ALICE, BOB, VALUE), 0, true);
        assertEq(token.balanceOf(BOB), VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
    }

    function testForcedTransferNeedsAnApproval() public {
        _expectRuleRefusal(ALICE, BOB, VALUE);
        token.forcedTransfer(ALICE, BOB, VALUE);
        _approvedRequest(ALICE, BOB, VALUE);
        token.forcedTransfer(ALICE, BOB, VALUE);
        assertEq(token.balanceOf(BOB), VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
    }

    /// @notice As with T-REX 4.1.3, but unlike 4.2.0-beta1, a recovery needs an approval
    function testRecoveryNeedsAnApproval() public {
        _expectRuleRefusal(ALICE, NEW_WALLET, BALANCE);
        token.recoveryAddress(ALICE, NEW_WALLET, ALICE_ID);
        _approvedRequest(ALICE, NEW_WALLET, BALANCE);
        token.recoveryAddress(ALICE, NEW_WALLET, ALICE_ID);
        assertEq(token.balanceOf(NEW_WALLET), BALANCE);
        _assertStatus(ALICE, NEW_WALLET, BALANCE, STATUS.EXECUTED);
    }
}
