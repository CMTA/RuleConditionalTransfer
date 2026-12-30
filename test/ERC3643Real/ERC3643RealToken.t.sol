// SPDX-License-Identifier: MPL-2.0
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
// ERC-3643
import {EnforcedPause} from "ERC3643/errors/CommonErrors.sol";
import {ComplianceNotFollowed, FrozenWallet, Token, TransferNotPossible} from "ERC3643/token/Token.sol";
// RuleEngine
import {RuleEngine} from "RuleEngine/deployment/accessControl/RuleEngine.sol";
import {IRule} from "RuleEngine/interfaces/IRule.sol";
// Rules
import {IdentityRegistryWhitelist} from "Rules/registry/IdentityRegistryWhitelist.sol";
import {IAddressList} from "Rules/rules/interfaces/IAddressList.sol";
import {
    RuleWhitelistInvariantStorage
} from "Rules/rules/validation/abstract/RuleAddressSet/invariantStorage/RuleWhitelistInvariantStorage.sol";
import {RuleWhitelist} from "Rules/rules/validation/deployment/RuleWhitelist.sol";
// RuleConditionalTransfer
import {RuleConditionalTransferBase} from "src/abstract/RuleConditionalTransferBase.sol";
import {RuleConditionalTransferStorageTypes} from "src/abstract/RuleConditionalTransferStorageTypes.sol";
import {RuleConditionalTransfer} from "src/RuleConditionalTransfer.sol";
import {RuleConditionalTransferOwnable2Step} from "src/RuleConditionalTransferOwnable2Step.sol";

/**
 * @title Whitelist used as identity registry
 * @dev T-REX 4.2.0-beta1 calls `contains` during a wallet recovery. `IdentityRegistryWhitelist` of CMTA/Rules
 * v0.7.0 does not have this function.
 */
contract IdentityRegistryMock is IdentityRegistryWhitelist {
    constructor(address admin) IdentityRegistryWhitelist(admin) {}

    function contains(address wallet) external view returns (bool) {
        return isVerified(wallet);
    }
}

/**
 * @title Tests with the real ERC-3643 token (T-REX), behind a RuleEngine
 * @dev The token requires Solidity 0.8.30 exactly, so these tests have their own Foundry profile:
 *
 *     FOUNDRY_PROFILE=erc3643 forge test
 *
 * Every address used is verified by the identity registry, unless a test says otherwise: a refusal comes from
 * the rule.
 */
abstract contract ERC3643RealTokenTest is Test, RuleConditionalTransferStorageTypes {
    address constant ADMIN = address(101);
    address constant AGENT = address(102);
    address constant ALICE = address(103);
    address constant BOB = address(104);
    address constant SPENDER = address(105);
    address constant UNVERIFIED = address(106);

    uint256 constant BALANCE = 100;
    uint256 constant VALUE = 10;

    IdentityRegistryMock internal registry;
    RuleEngine internal engine;
    RuleConditionalTransferBase internal rule;
    Token internal token;

    function _deployRule(RuleEngine engine_, OPTION memory options_)
        internal
        virtual
        returns (RuleConditionalTransferBase);

    /// @dev Error when `account` tries to change the bindings of the rule
    function _bindingError(address account) internal view virtual returns (bytes memory);

    function setUp() public {
        registry = new IdentityRegistryMock(ADMIN);
        engine = new RuleEngine(ADMIN, address(0));
        OPTION memory options;
        options.timeLimit = TIME_LIMIT({timeLimitToApprove: 7 days, timeLimitToTransfer: 30 days});
        rule = _deployRule(engine, options);

        token = new Token();
        vm.startPrank(ADMIN);
        engine.addRule(IRule(address(rule)));
        engine.setTokenSelfBindingApproval(address(token), true);
        registry.grantRole(registry.IDENTITY_REGISTRAR_ROLE(), ADMIN);
        // The token updates the registry during a wallet recovery
        registry.grantRole(registry.IDENTITY_REGISTRAR_ROLE(), address(token));
        registry.registerIdentity(ALICE, address(0), 0);
        registry.registerIdentity(BOB, address(0), 0);
        vm.stopPrank();

        // `init` binds the token to the engine. The token is paused, and this contract is its owner
        token.init(address(registry), address(engine), "ERC-3643 Token", "TREX", 0, address(0));
        token.addAgent(AGENT);
        vm.prank(AGENT);
        token.unpause();

        // Initial balance, through the rule
        _approvedRequest(address(0), ALICE, BALANCE);
        vm.prank(AGENT);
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

    function _request(address from, address to, uint256 value) internal {
        vm.prank(from);
        rule.createTransferRequest(to, value);
    }

    function _answer(address from, address to, uint256 value, bool isApproved) internal {
        vm.prank(ADMIN);
        rule.approveTransferRequest(_element(from, to, value), 0, isApproved);
    }

    function _setIssuance(bool mint, bool burn) internal {
        vm.prank(ADMIN);
        rule.setIssuanceOptions(ISSUANCE({authorizedMintWithoutApproval: mint, authorizedBurnWithoutApproval: burn}));
    }

    function _activateAutomaticTransfer() internal {
        vm.prank(ADMIN);
        rule.setAutomaticTransfer(AUTOMATIC_TRANSFER({isActivate: true, cmtat: IERC20(address(token))}));
    }

    /// @dev Every holder allows the rule to transfer their tokens, unless they opt out
    function _setDefaultAllowance() internal {
        address[] memory targets = new address[](1);
        targets[0] = address(rule);
        token.setAllowanceForAll(true, targets);
    }

    function _assertStatus(address from, address to, uint256 value, STATUS expected) internal view {
        assertEq(uint256(rule.getRequestTrade(from, to, value).status), uint256(expected), "status");
    }

    function _assertBalances(uint256 alice, uint256 bob) internal view {
        assertEq(token.balanceOf(ALICE), alice, "ALICE");
        assertEq(token.balanceOf(BOB), bob, "BOB");
    }

    /// @dev Refusal by the rule itself, once the tokens have been moved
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

    /// @dev Refusal by `canTransfer`, which the token calls first
    function _expectTransferRefused(address from, address to, uint256 value) internal {
        assertEq(engine.detectTransferRestriction(from, to, value), CODE_TRANSFER_REQUEST_NOT_APPROVED);
        vm.prank(from);
        vm.expectRevert(TransferNotPossible.selector);
        token.transfer(to, value);
    }

    /* ============ Binding ============ */
    function testInitBindsTheTokenToTheEngineOnly() public view {
        assertEq(address(token.compliance()), address(engine));
        assertTrue(engine.isTokenBound(address(token)));
        assertTrue(rule.isTransferExecutor(address(engine)));
        assertFalse(rule.isTransferExecutor(address(token)));
    }

    /// @notice The token binds itself to its compliance contract, which the rule does not allow by default
    function testCannotUseTheRuleDirectlyAsCompliance() public {
        bytes memory bindingError = _bindingError(address(token));
        vm.expectRevert(bindingError);
        token.setCompliance(address(rule));
        assertEq(address(token.compliance()), address(engine));
    }

    /// @notice Behind a new engine, the rule must be bound to it. The views can not detect a missing binding.
    function testChangeEngine() public {
        _approvedRequest(ALICE, BOB, VALUE);
        vm.startPrank(ADMIN);
        RuleEngine newEngine = new RuleEngine(ADMIN, address(0));
        newEngine.addRule(IRule(address(rule)));
        newEngine.setTokenSelfBindingApproval(address(token), true);
        vm.stopPrank();
        token.setCompliance(address(newEngine));
        assertFalse(engine.isTokenBound(address(token)));

        assertTrue(newEngine.canTransfer(ALICE, BOB, VALUE));
        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(RuleConditionalTransfer_TransferExecutorUnauthorized.selector, address(newEngine))
        );
        token.transfer(BOB, VALUE);

        vm.startPrank(ADMIN);
        rule.unbindRuleEngine();
        rule.bindRuleEngine(address(newEngine));
        vm.stopPrank();
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        _assertBalances(BALANCE - VALUE, VALUE);
    }

    /* ============ Mint ============ */
    function testCannotMintWithoutApproval() public {
        vm.prank(AGENT);
        vm.expectRevert(ComplianceNotFollowed.selector);
        token.mint(BOB, VALUE);
    }

    function testMintConsumesTheApproval() public {
        _approvedRequest(address(0), BOB, VALUE);
        vm.expectCall(address(engine), abi.encodeCall(engine.created, (BOB, VALUE)), 1);
        vm.prank(AGENT);
        token.mint(BOB, VALUE);
        _assertBalances(BALANCE, VALUE);
        _assertStatus(address(0), BOB, VALUE, STATUS.EXECUTED);

        vm.prank(AGENT);
        vm.expectRevert(ComplianceNotFollowed.selector);
        token.mint(BOB, VALUE);
    }

    function testMintOption() public {
        _setIssuance(true, false);
        vm.prank(AGENT);
        token.mint(BOB, VALUE);
        _assertBalances(BALANCE, VALUE);

        // The option does not apply to the burn
        vm.prank(AGENT);
        _expectRuleRefusal(BOB, address(0), VALUE);
        token.burn(BOB, VALUE);
    }

    /// @notice One recipient without approval cancels the whole batch
    function testBatchMintNeedsOneApprovalPerRecipient() public {
        address[] memory tos = new address[](2);
        tos[0] = ALICE;
        tos[1] = BOB;
        uint256[] memory values = new uint256[](2);
        values[0] = VALUE;
        values[1] = VALUE;

        _approvedRequest(address(0), ALICE, VALUE);
        vm.prank(AGENT);
        vm.expectRevert(ComplianceNotFollowed.selector);
        token.batchMint(tos, values);
        _assertStatus(address(0), ALICE, VALUE, STATUS.APPROVED);

        _approvedRequest(address(0), BOB, VALUE);
        vm.prank(AGENT);
        token.batchMint(tos, values);
        _assertBalances(BALANCE + VALUE, VALUE);
    }

    /* ============ Burn ============ */
    /// @notice The token does not call `canTransfer` for a burn: the rule refuses it after the tokens are burned
    function testCannotBurnWithoutApproval() public {
        vm.prank(AGENT);
        _expectRuleRefusal(ALICE, address(0), VALUE);
        token.burn(ALICE, VALUE);
        _assertBalances(BALANCE, 0);
        assertEq(token.totalSupply(), BALANCE);
    }

    function testBurnConsumesTheApproval() public {
        // The token holder can request the burn
        _request(ALICE, address(0), VALUE);
        _answer(ALICE, address(0), VALUE, true);
        vm.expectCall(address(engine), abi.encodeCall(engine.destroyed, (ALICE, VALUE)), 1);
        vm.prank(AGENT);
        token.burn(ALICE, VALUE);
        _assertBalances(BALANCE - VALUE, 0);
        assertEq(token.totalSupply(), BALANCE - VALUE);
        _assertStatus(ALICE, address(0), VALUE, STATUS.EXECUTED);
    }

    function testBurnOption() public {
        _setIssuance(false, true);
        vm.prank(AGENT);
        token.burn(ALICE, VALUE);
        _assertBalances(BALANCE - VALUE, 0);

        // The option does not apply to the mint
        vm.prank(AGENT);
        vm.expectRevert(ComplianceNotFollowed.selector);
        token.mint(ALICE, VALUE);
    }

    /* ============ Transfer ============ */
    function testTransferAfterARequestAndAnApproval() public {
        _expectTransferRefused(ALICE, BOB, VALUE);
        _request(ALICE, BOB, VALUE);
        _expectTransferRefused(ALICE, BOB, VALUE);
        _answer(ALICE, BOB, VALUE, true);
        assertTrue(engine.canTransfer(ALICE, BOB, VALUE));

        TransferRequest memory request = rule.getRequestTrade(ALICE, BOB, VALUE);
        vm.expectEmit(address(rule));
        emit transferProcessed(request.key, ALICE, BOB, VALUE, request.id);
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        _assertBalances(BALANCE - VALUE, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);

        // One approval, one transfer
        _expectTransferRefused(ALICE, BOB, VALUE);
    }

    function testCannotTransferIfDenied() public {
        _request(ALICE, BOB, VALUE);
        _answer(ALICE, BOB, VALUE, false);
        _expectTransferRefused(ALICE, BOB, VALUE);
    }

    function testApprovalIsForOneSenderRecipientAndValue() public {
        _approvedRequest(ALICE, BOB, VALUE);
        _expectTransferRefused(ALICE, BOB, VALUE - 1);
        _expectTransferRefused(ALICE, BOB, VALUE + 1);
        _expectTransferRefused(ALICE, ALICE, VALUE);
        _approvedRequest(address(0), BOB, VALUE);
        vm.prank(AGENT);
        token.mint(BOB, VALUE);
        _expectTransferRefused(BOB, ALICE, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);
    }

    function testTransferUntilTheDeadline() public {
        _approvedRequest(ALICE, BOB, VALUE);
        uint256 deadline = rule.getRequestTrade(ALICE, BOB, VALUE).maxTime;
        vm.warp(deadline + 1);
        _expectTransferRefused(ALICE, BOB, VALUE);
        vm.warp(deadline);
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        _assertBalances(BALANCE - VALUE, VALUE);
    }

    function testAutomaticApproval() public {
        vm.prank(ADMIN);
        rule.setAutomaticApproval(AUTOMATIC_APPROVAL({isActivate: true, timeLimitBeforeAutomaticApproval: 90 days}));
        _request(ALICE, BOB, VALUE);
        uint256 start = block.timestamp;
        vm.warp(start + 90 days - 1);
        _expectTransferRefused(ALICE, BOB, VALUE);
        vm.warp(start + 90 days);
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
    }

    /// @notice The token does not send the spender to the engine, and the rule does not need it
    function testTransferFrom() public {
        vm.prank(ALICE);
        token.approve(SPENDER, 2 * VALUE);
        vm.prank(SPENDER);
        vm.expectRevert(TransferNotPossible.selector);
        token.transferFrom(ALICE, BOB, VALUE);

        _approvedRequest(ALICE, BOB, VALUE);
        vm.expectCall(
            address(rule), abi.encodeWithSignature("transferred(address,address,uint256)", ALICE, BOB, VALUE), 1
        );
        vm.prank(SPENDER);
        token.transferFrom(ALICE, BOB, VALUE);
        _assertBalances(BALANCE - VALUE, VALUE);
        assertEq(token.allowance(ALICE, SPENDER), VALUE);

        vm.prank(SPENDER);
        vm.expectRevert(TransferNotPossible.selector);
        token.transferFrom(ALICE, BOB, VALUE);
    }

    function testSelfTransferNeedsAnApproval() public {
        _expectTransferRefused(ALICE, ALICE, VALUE);
        _approvedRequest(ALICE, ALICE, VALUE);
        vm.prank(ALICE);
        token.transfer(ALICE, VALUE);
        _assertBalances(BALANCE, 0);
        _assertStatus(ALICE, ALICE, VALUE, STATUS.EXECUTED);
    }

    /// @notice Anyone can send zero tokens on behalf of ALICE: this must not use her approvals
    function testZeroTransferByAnyoneChangesNoRequest() public {
        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(SPENDER);
        token.transferFrom(ALICE, BOB, 0);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);
        _assertStatus(ALICE, BOB, 0, STATUS.NONE);
    }

    function testBatchTransferIsCancelledByOneRefusal() public {
        address[] memory tos = new address[](2);
        tos[0] = BOB;
        tos[1] = BOB;
        uint256[] memory values = new uint256[](2);
        values[0] = VALUE;
        values[1] = VALUE;

        // Same recipient and amount twice: a single approval is not enough
        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(ALICE);
        vm.expectRevert(TransferNotPossible.selector);
        token.batchTransfer(tos, values);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);

        values[1] = VALUE + 1;
        _approvedRequest(ALICE, BOB, VALUE + 1);
        vm.prank(ALICE);
        token.batchTransfer(tos, values);
        _assertBalances(BALANCE - 2 * VALUE - 1, 2 * VALUE + 1);
    }

    function testConditionalWhitelist() public {
        vm.startPrank(ADMIN);
        RuleWhitelist list = new RuleWhitelist(ADMIN, address(0), false, false);
        list.addAddress(ALICE);
        rule.setConditionalWhitelist(IAddressList(address(list)));
        vm.stopPrank();
        _expectTransferRefused(ALICE, BOB, VALUE);

        vm.prank(ADMIN);
        list.addAddress(BOB);
        // The open request is closed by the transfer
        _request(ALICE, BOB, VALUE);
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
        // No request is needed
        vm.prank(ALICE);
        token.transfer(BOB, VALUE + 1);
        _assertStatus(ALICE, BOB, VALUE + 1, STATUS.NONE);
        _assertBalances(BALANCE - 2 * VALUE - 1, 2 * VALUE + 1);
    }

    function testFuzzOneApprovalOneTransfer(uint256 value, uint256 other) public {
        value = bound(value, 1, BALANCE / 2);
        other = bound(other, 1, BALANCE / 2);
        _approvedRequest(ALICE, BOB, value);
        if (other != value) {
            _expectTransferRefused(ALICE, BOB, other);
        }
        vm.prank(ALICE);
        token.transfer(BOB, value);
        _assertBalances(BALANCE - value, value);
        _expectTransferRefused(ALICE, BOB, value);
    }

    /* ============ Refusal by the token or another rule ============ */
    function testApprovalIsKeptIfTheTokenRefuses() public {
        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(AGENT);
        token.pause();
        vm.prank(ALICE);
        vm.expectRevert(EnforcedPause.selector);
        token.transfer(BOB, VALUE);

        vm.startPrank(AGENT);
        token.unpause();
        token.setAddressFrozen(BOB, true);
        vm.stopPrank();
        vm.prank(ALICE);
        vm.expectRevert(FrozenWallet.selector);
        token.transfer(BOB, VALUE);

        _approvedRequest(ALICE, UNVERIFIED, VALUE);
        // The refusal comes from the identity registry
        assertTrue(engine.canTransfer(ALICE, UNVERIFIED, VALUE));
        vm.prank(ALICE);
        vm.expectRevert(TransferNotPossible.selector);
        token.transfer(UNVERIFIED, VALUE);

        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);
        _assertStatus(ALICE, UNVERIFIED, VALUE, STATUS.APPROVED);

        vm.prank(AGENT);
        token.setAddressFrozen(BOB, false);
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        _assertBalances(BALANCE - VALUE, VALUE);
    }

    /// @notice A forced transfer is not checked before: this rule uses the request, then the second rule refuses
    function testApprovalIsRestoredIfTheNextRuleRefuses() public {
        vm.startPrank(ADMIN);
        RuleWhitelist list = new RuleWhitelist(ADMIN, address(0), false, true);
        list.addAddress(ALICE);
        engine.addRule(IRule(address(list)));
        vm.stopPrank();
        _approvedRequest(ALICE, BOB, VALUE);
        bytes memory call = abi.encodeWithSignature("transferred(address,address,uint256)", ALICE, BOB, VALUE);

        vm.expectCall(address(rule), call, 1);
        vm.expectCall(address(list), call, 1);
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleWhitelistInvariantStorage.RuleWhitelist_InvalidTransfer.selector,
                address(list),
                ALICE,
                BOB,
                VALUE,
                list.CODE_ADDRESS_TO_NOT_WHITELISTED()
            )
        );
        vm.prank(AGENT);
        token.forcedTransfer(ALICE, BOB, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);
        _assertBalances(BALANCE, 0);
    }

    /* ============ Forced transfer and recovery ============ */
    /// @notice Unlike CMTAT, the token notifies a forced transfer, which needs an approval
    function testForcedTransferNeedsAnApproval() public {
        vm.startPrank(AGENT);
        token.freezePartialTokens(ALICE, BALANCE);
        _expectRuleRefusal(ALICE, BOB, VALUE);
        token.forcedTransfer(ALICE, BOB, VALUE);
        vm.stopPrank();
        // The refusal also cancels the unfreeze
        assertEq(token.getFrozenTokens(ALICE), BALANCE);
        _assertBalances(BALANCE, 0);

        _approvedRequest(ALICE, BOB, VALUE);
        vm.prank(AGENT);
        token.forcedTransfer(ALICE, BOB, VALUE);
        assertEq(token.getFrozenTokens(ALICE), BALANCE - VALUE);
        _assertBalances(BALANCE - VALUE, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
    }

    /// @notice With a locked approval, the holder can not block the forced transfer or the burn
    function testHolderCannotBlockWithALockedApproval() public {
        vm.prank(AGENT);
        token.setAddressFrozen(ALICE, true);
        uint64 deadline = uint64(block.timestamp + 1 days);
        vm.startPrank(ADMIN);
        rule.createTransferRequestWithLockedApproval(_element(ALICE, BOB, VALUE), deadline);
        rule.createTransferRequestWithLockedApproval(_element(ALICE, address(0), VALUE), deadline);
        vm.stopPrank();

        address[2] memory tos = [BOB, address(0)];
        for (uint256 i = 0; i < 2; ++i) {
            uint256 id = rule.getRequestTrade(ALICE, tos[i], VALUE).id;
            bytes memory locked = abi.encodeWithSelector(RuleConditionalTransfer_RequestLocked.selector, id);
            vm.startPrank(ALICE);
            vm.expectRevert(locked);
            rule.cancelTransferRequest(id);
            vm.expectRevert(locked);
            rule.createTransferRequest(tos[i], VALUE);
            vm.stopPrank();
        }
        // The frozen holder can not use the approval either
        vm.prank(ALICE);
        vm.expectRevert(FrozenWallet.selector);
        token.transfer(BOB, VALUE);

        vm.startPrank(AGENT);
        token.forcedTransfer(ALICE, BOB, VALUE);
        token.burn(ALICE, VALUE);
        vm.stopPrank();
        _assertBalances(BALANCE - 2 * VALUE, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
        _assertStatus(ALICE, address(0), VALUE, STATUS.EXECUTED);
    }

    /// @notice The lock protects the approval, not the balance: a holder who is not frozen can spend it
    function testLockDoesNotProtectTheBalance() public {
        vm.prank(ADMIN);
        rule.createTransferRequestWithLockedApproval(_element(ALICE, BOB, VALUE), uint64(block.timestamp + 1 days));
        _approvedRequest(ALICE, BOB, BALANCE);
        vm.prank(ALICE);
        token.transfer(BOB, BALANCE);
        vm.prank(AGENT);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, 0, VALUE));
        token.forcedTransfer(ALICE, BOB, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.LOCKED);
    }

    /// @notice The request belongs to the holder, who can cancel it before the forced transfer or the burn
    function testHolderCanBlockAForcedTransferAndABurn() public {
        _approvedRequest(ALICE, BOB, VALUE);
        uint256 id = rule.getRequestTrade(ALICE, BOB, VALUE).id;
        vm.prank(ALICE);
        rule.cancelTransferRequest(id);
        vm.prank(AGENT);
        _expectRuleRefusal(ALICE, BOB, VALUE);
        token.forcedTransfer(ALICE, BOB, VALUE);

        // A new request also removes the approval, even if the address is frozen
        vm.prank(AGENT);
        token.setAddressFrozen(ALICE, true);
        _approvedRequest(ALICE, address(0), VALUE);
        _request(ALICE, address(0), VALUE);
        vm.prank(AGENT);
        _expectRuleRefusal(ALICE, address(0), VALUE);
        token.burn(ALICE, VALUE);

        // Without the need of a request, the holder can not block them
        vm.startPrank(ADMIN);
        RuleWhitelist list = new RuleWhitelist(ADMIN, address(0), false, false);
        list.addAddress(ALICE);
        list.addAddress(BOB);
        rule.setConditionalWhitelist(IAddressList(address(list)));
        vm.stopPrank();
        _setIssuance(false, true);
        vm.startPrank(AGENT);
        token.forcedTransfer(ALICE, BOB, VALUE);
        token.burn(ALICE, VALUE);
        vm.stopPrank();
        _assertBalances(BALANCE - 2 * VALUE, VALUE);

        // Meanwhile, the frozen holder can not use the whitelist
        vm.prank(ALICE);
        vm.expectRevert(FrozenWallet.selector);
        token.transfer(BOB, VALUE);
    }

    /// @notice A recovery moves the whole balance without calling the compliance contract, so without request
    function testRecoveryDoesNotCallTheRule() public {
        address newWallet = address(107);
        _approvedRequest(ALICE, newWallet, BALANCE);
        _approvedRequest(ALICE, BOB, VALUE);
        vm.expectCall(address(engine), "", 0);
        vm.prank(AGENT);
        token.recoveryAddress(ALICE, newWallet, address(0));
        assertEq(token.balanceOf(newWallet), BALANCE);
        assertEq(token.balanceOf(ALICE), 0);
        // The requests of the lost wallet stay open, and do not apply to the new one
        _assertStatus(ALICE, newWallet, BALANCE, STATUS.APPROVED);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);
        _assertStatus(newWallet, BOB, VALUE, STATUS.NONE);
    }

    /// @notice An approval of the lost wallet can be used if the wallet receives tokens again, unless it is reset
    function testRequestsOfALostWalletMustBeReset() public {
        _approvedRequest(ALICE, BOB, VALUE);
        _approvedRequest(ALICE, BOB, VALUE + 1);
        vm.prank(AGENT);
        token.recoveryAddress(ALICE, address(107), address(0));
        // The new wallet can not use them
        _expectTransferRefused(address(107), BOB, VALUE);

        vm.prank(ADMIN);
        registry.registerIdentity(ALICE, address(0), 0);
        _setIssuance(true, false);
        vm.prank(AGENT);
        token.mint(ALICE, BALANCE);

        uint256 id = rule.getRequestTrade(ALICE, BOB, VALUE + 1).id;
        vm.prank(ADMIN);
        rule.resetRequestStatus(id);
        _expectTransferRefused(ALICE, BOB, VALUE + 1);
        vm.prank(ALICE);
        token.transfer(BOB, VALUE);
        _assertBalances(BALANCE - VALUE, VALUE);
    }

    /* ============ Automatic transfer ============ */
    function testAutomaticTransfer() public {
        _activateAutomaticTransfer();
        vm.prank(ALICE);
        token.approve(address(rule), VALUE);
        _request(ALICE, BOB, VALUE);
        _answer(ALICE, BOB, VALUE, true);
        _assertBalances(BALANCE - VALUE, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.EXECUTED);
        assertEq(token.allowance(ALICE, address(rule)), 0);
    }

    function testAutomaticTransferIsSkippedWithoutAllowanceOrBalance() public {
        _activateAutomaticTransfer();
        _request(ALICE, BOB, VALUE);
        _answer(ALICE, BOB, VALUE, true);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);

        vm.prank(ALICE);
        token.approve(address(rule), BALANCE + 1);
        _request(ALICE, BOB, BALANCE + 1);
        _answer(ALICE, BOB, BALANCE + 1, true);
        _assertStatus(ALICE, BOB, BALANCE + 1, STATUS.APPROVED);
        _assertBalances(BALANCE, 0);
    }

    /// @notice The rule looks at the total balance: with frozen tokens, the token refuses the transfer
    function testApprovalRevertsIfTheTokenRefusesTheAutomaticTransfer() public {
        _activateAutomaticTransfer();
        vm.prank(ALICE);
        token.approve(address(rule), type(uint256).max);
        _request(ALICE, BOB, VALUE);
        _request(ALICE, UNVERIFIED, VALUE);

        vm.prank(ADMIN);
        vm.expectRevert(TransferNotPossible.selector);
        rule.approveTransferRequest(_element(ALICE, UNVERIFIED, VALUE), 0, true);
        _assertStatus(ALICE, UNVERIFIED, VALUE, STATUS.WAIT);

        vm.prank(AGENT);
        token.freezePartialTokens(ALICE, BALANCE);
        vm.prank(ADMIN);
        vm.expectRevert(abi.encodeWithSignature("ERC20InsufficientBalance(address,uint256,uint256)", ALICE, 0, VALUE));
        rule.approveTransferRequest(_element(ALICE, BOB, VALUE), 0, true);
        _assertStatus(ALICE, BOB, VALUE, STATUS.WAIT);
    }

    /**
     * @notice The owner of the token can give an unlimited allowance for all the holders to the rule: a request
     * is then enough to allow the automatic transfer, unless the holder opts out
     */
    function testAutomaticTransferWithTheDefaultAllowance() public {
        _activateAutomaticTransfer();
        _setDefaultAllowance();

        _request(ALICE, BOB, VALUE);
        _answer(ALICE, BOB, VALUE, true);
        _assertBalances(BALANCE - VALUE, VALUE);

        vm.prank(ALICE);
        token.disableDefaultAllowance();
        _request(ALICE, BOB, VALUE);
        _answer(ALICE, BOB, VALUE, true);
        _assertBalances(BALANCE - VALUE, VALUE);
        _assertStatus(ALICE, BOB, VALUE, STATUS.APPROVED);
    }

    /// @notice With the default allowance, the operator can not move the tokens of a holder who made no request
    function testOperatorCannotTransferWithoutARequestOfTheHolder() public {
        _activateAutomaticTransfer();
        _setDefaultAllowance();
        vm.startPrank(ADMIN);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        rule.approveTransferRequest(_element(ALICE, BOB, VALUE), 0, true);
        rule.createTransferRequestWithApproval(_element(ALICE, BOB, VALUE));
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        rule.approveTransferRequest(_element(ALICE, BOB, VALUE), 0, true);
        vm.stopPrank();

        // A partial approval does not perform the transfer either
        _request(ALICE, BOB, 2 * VALUE);
        vm.prank(ADMIN);
        rule.approveTransferRequest(_element(ALICE, BOB, 2 * VALUE), VALUE + 1, true);
        _assertStatus(ALICE, BOB, VALUE + 1, STATUS.APPROVED);
        _assertBalances(BALANCE, 0);
    }

    /// @notice A holder can request a transfer which the token refuses: it cancels the batch of the operator
    function testOneRefusedTransferCancelsABatchOfApprovals() public {
        _activateAutomaticTransfer();
        _setDefaultAllowance();
        _request(ALICE, BOB, VALUE);
        _request(ALICE, UNVERIFIED, VALUE);
        uint256[] memory ids = new uint256[](2);
        ids[0] = rule.getRequestTrade(ALICE, BOB, VALUE).id;
        ids[1] = rule.getRequestTrade(ALICE, UNVERIFIED, VALUE).id;
        bool[] memory answers = new bool[](2);
        answers[0] = true;
        answers[1] = true;

        vm.prank(ADMIN);
        vm.expectRevert(TransferNotPossible.selector);
        rule.approveTransferRequestBatchWithId(ids, answers);
        _assertBalances(BALANCE, 0);

        // The operator can refuse the request concerned
        answers[1] = false;
        vm.prank(ADMIN);
        rule.approveTransferRequestBatchWithId(ids, answers);
        _assertBalances(BALANCE - VALUE, VALUE);
        _assertStatus(ALICE, UNVERIFIED, VALUE, STATUS.DENIED);
    }
}

/// @notice Version with roles
contract ERC3643RealTokenAccessControlTest is ERC3643RealTokenTest {
    function _deployRule(RuleEngine engine_, OPTION memory options_)
        internal
        override
        returns (RuleConditionalTransferBase)
    {
        return new RuleConditionalTransfer(ADMIN, address(0), engine_, options_);
    }

    function _bindingError(address account) internal view override returns (bytes memory) {
        return abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector,
            account,
            RuleConditionalTransfer(address(rule)).COMPLIANCE_MANAGER_ROLE()
        );
    }
}

/// @notice Version with an owner
contract ERC3643RealTokenOwnable2StepTest is ERC3643RealTokenTest {
    function _deployRule(RuleEngine engine_, OPTION memory options_)
        internal
        override
        returns (RuleConditionalTransferBase)
    {
        return new RuleConditionalTransferOwnable2Step(ADMIN, address(0), engine_, options_);
    }

    function _bindingError(address account) internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, account);
    }
}
