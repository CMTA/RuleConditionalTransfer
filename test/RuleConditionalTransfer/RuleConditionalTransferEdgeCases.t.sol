// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {
    IERC7943FungibleEnforcementEventAndError,
    IERC7943FungibleSendReceiveError
} from "CMTAT/interfaces/tokenization/draft-IERC7943.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IAddressListPolarity} from "Rules/rules/interfaces/IAddressList.sol";
import {AddressListInterfaceId} from "Rules/rules/interfaces/library/AddressListInterfaceId.sol";
import {RuleBlacklist} from "Rules/rules/validation/deployment/RuleBlacklist.sol";
import {
    RuleBlacklistInvariantStorage
} from "Rules/rules/validation/abstract/RuleAddressSet/invariantStorage/RuleBlacklistInvariantStorage.sol";
import "../HelperContract.sol";

contract PlainERC20 is ERC20("Plain", "PLN") {
    function mint(address to, uint256 value) external {
        _mint(to, value);
    }
}

/// @dev Token bound directly to a rule, which calls its sender once the rule has consumed the approval
contract TokenWithSenderHook is ERC20("Hook", "HOOK") {
    IRuleEngine public rule;

    constructor(IRuleEngine rule_, address holder) {
        _mint(holder, 100);
        rule = rule_;
    }

    function _update(address from, address to, uint256 value) internal override {
        if (address(rule) != address(0)) {
            rule.transferred(from, to, value);
        }
        super._update(from, to, value);
        if (from.code.length != 0) {
            ReentrantHolder(from).onSent();
        }
    }
}

/// @dev Token holder which asks for the same transfer again while the first one is executed
contract ReentrantHolder {
    RuleConditionalTransfer private immutable RULE;
    address private immutable RECIPIENT;
    uint256 private immutable VALUE;

    constructor(RuleConditionalTransfer rule, address recipient, uint256 value) {
        RULE = rule;
        RECIPIENT = recipient;
        VALUE = value;
    }

    function start(ERC20 token) external {
        token.approve(address(RULE), type(uint256).max);
        RULE.createTransferRequest(RECIPIENT, VALUE);
    }

    function onSent() external {
        RULE.createTransferRequest(RECIPIENT, VALUE);
    }
}

/// @dev Declares the polarity of a list, but not the list
contract PolarityOnly is IAddressListPolarity, IERC165 {
    function isAllowList() external pure returns (bool) {
        return true;
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == type(IERC165).interfaceId || id == AddressListInterfaceId.IADDRESS_LIST_POLARITY_INTERFACE_ID;
    }
}

/// @dev Declares a list, but not its polarity, although the function exists
contract ListWithoutPolarity is IAddressListPolarity, IERC165 {
    function isAllowList() external pure returns (bool) {
        return true;
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == type(IERC165).interfaceId || id == AddressListInterfaceId.IADDRESS_LIST_INTERFACE_ID;
    }
}

/**
 * @title Edge cases, with a real CMTAT v3.3.0 and a real RuleEngine
 */
contract RuleConditionalTransferEdgeCasesTest is Test, HelperContract {
    uint256 constant VALUE = 10;
    uint256 constant START = 1_800_000_000;

    function setUp() public {
        vm.warp(START);
        CMTAT_CONTRACT = new CMTATDeployment().cmtat();
        ruleEngineMock = new RuleEngine(DEFAULT_ADMIN_ADDRESS, address(CMTAT_CONTRACT));
        ruleConditionalTransfer =
            new RuleConditionalTransfer(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, ruleEngineMock, _defaultOptions());
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.mint(ADDRESS1, 100);
        CMTAT_CONTRACT.mint(ADDRESS2, 100);
        ruleEngineMock.addRule(ruleConditionalTransfer);
        CMTAT_CONTRACT.setRuleEngine(ruleEngineMock);
        ruleConditionalTransfer.grantRole(
            RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE, CONDITIONAL_TRANSFER_OPERATOR_ADDRESS
        );
        vm.stopPrank();
    }

    /* ============ Helpers ============ */
    function _key(uint256 value) internal pure returns (TransferRequestKeyElement memory) {
        return TransferRequestKeyElement({from: ADDRESS1, to: ADDRESS2, value: value});
    }

    function _request(uint256 value) internal {
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ADDRESS2, value);
    }

    function _decide(uint256 value, uint256 partialValue, bool approved) internal {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(_key(value), partialValue, approved);
    }

    function _get(uint256 value) internal view returns (TransferRequest memory) {
        return ruleConditionalTransfer.getRequestTrade(ADDRESS1, ADDRESS2, value);
    }

    function _assertStatus(uint256 value, STATUS status) internal view {
        assertEq(uint256(_get(value).status), uint256(status));
    }

    function _transfer(uint256 value) internal {
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.transfer(ADDRESS2, value);
    }

    function _expectNotApproved(address from, address to, uint256 value) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_InvalidTransfer.selector, address(ruleConditionalTransfer), from, to, value, 46
            )
        );
    }

    function _setTimeLimit(uint256 toApprove, uint256 toTransfer) internal {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setTimeLimit(TIME_LIMIT(toApprove, toTransfer));
    }

    function _setAutomaticTransfer(bool active, address token) internal {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setAutomaticTransfer(AUTOMATIC_TRANSFER(active, IERC20(token)));
    }

    function _setAutomaticApproval(bool active, uint256 delay) internal {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setAutomaticApproval(AUTOMATIC_APPROVAL(active, delay));
    }

    function _allow(uint256 value) internal {
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.approve(address(ruleConditionalTransfer), value);
    }

    function _whitelistBoth() internal {
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleWhitelist = new RuleWhitelist(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, false, true);
        ruleWhitelist.addAddress(ADDRESS1);
        ruleWhitelist.addAddress(ADDRESS2);
        ruleConditionalTransfer.setConditionalWhitelist(ruleWhitelist);
        vm.stopPrank();
    }

    /* ============ Consumption ============ */
    function testAnApprovalIsConsumedOnlyOnce() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        _transfer(VALUE);
        TransferRequest memory r = _get(VALUE);
        assertEq(uint256(r.status), uint256(STATUS.EXECUTED));
        assertEq(r.askTime, 0);
        assertEq(r.maxTime, 0);
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
        // A new request reuses the id
        _request(VALUE);
        assertEq(_get(VALUE).id, 0);
        assertEq(ruleConditionalTransfer.requestId(), 1);
    }

    function testAnApprovalIsBoundToFromToAndValue() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE - 1);
        _transfer(VALUE - 1);
        _expectNotApproved(ADDRESS1, ADDRESS3, VALUE);
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.transfer(ADDRESS3, VALUE);
        // Reverse direction
        _expectNotApproved(ADDRESS2, ADDRESS1, VALUE);
        vm.prank(ADDRESS2);
        CMTAT_CONTRACT.transfer(ADDRESS1, VALUE);
        _assertStatus(VALUE, STATUS.APPROVED);
    }

    function testTransferFromConsumesTheRequestOfTheHolder() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.approve(ADDRESS3, VALUE);
        vm.prank(ADDRESS3);
        CMTAT_CONTRACT.transferFrom(ADDRESS1, ADDRESS2, VALUE);
        _assertStatus(VALUE, STATUS.EXECUTED);
    }

    function testAFailedTransferDoesNotConsumeTheRequest() public {
        _request(1000);
        _decide(1000, 0, true);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ADDRESS1, 100, 1000));
        _transfer(1000);
        _assertStatus(1000, STATUS.APPROVED);
    }

    function testSelfTransferNeedsAnApproval() public {
        _expectNotApproved(ADDRESS1, ADDRESS1, VALUE);
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.transfer(ADDRESS1, VALUE);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ADDRESS1, VALUE);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequestWithId(0, true);
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.transfer(ADDRESS1, VALUE);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS1), 100);
    }

    /* ============ Zero value ============ */
    function testZeroValueTransferIsAllowedWithoutStateChange() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        assertEq(ruleConditionalTransfer.detectTransferRestriction(ADDRESS1, ADDRESS2, 0), TRANSFER_OK);
        // Anyone can do it, without allowance
        vm.prank(ATTACKER);
        CMTAT_CONTRACT.transferFrom(ADDRESS1, ADDRESS2, 0);
        _transfer(0);
        _assertStatus(VALUE, STATUS.APPROVED);
        assertEq(ruleConditionalTransfer.getRequestByStatus(STATUS.EXECUTED).length, 0);
    }

    function testCannotCreateAZeroValueRequest() public {
        vm.expectRevert(RuleConditionalTransfer_ZeroValueNotAllowed.selector);
        _request(0);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_ZeroValueNotAllowed.selector);
        ruleConditionalTransfer.createTransferRequestWithApproval(_key(0));
        assertEq(ruleConditionalTransfer.requestId(), 0);
    }

    /* ============ Status machine ============ */
    function testARequestAgainLosesTheApproval() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        _request(VALUE);
        _assertStatus(VALUE, STATUS.WAIT);
        assertEq(_get(VALUE).maxTime, 0);
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testCannotDecideTwice() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        _decide(VALUE, 0, true);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        _decide(VALUE, 0, false);
    }

    function testCannotDecideTheSameRequestTwiceInABatch() public {
        _request(VALUE);
        uint256[] memory ids = new uint256[](2);
        bool[] memory approved = new bool[](2);
        // Approved, then refused
        approved[0] = true;
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        ruleConditionalTransfer.approveTransferRequestBatchWithId(ids, approved);
        _assertStatus(VALUE, STATUS.WAIT);
    }

    function testReentrantHolderCannotKeepARequestOpenDuringAnAutomaticTransfer() public {
        RuleConditionalTransfer rule =
            new RuleConditionalTransfer(address(this), ZERO_ADDRESS, IRuleEngine(ZERO_ADDRESS), _defaultOptions());
        ReentrantHolder holder = new ReentrantHolder(rule, ADDRESS2, VALUE);
        TokenWithSenderHook token = new TokenWithSenderHook(rule, address(holder));
        rule.bindToken(address(token));
        rule.setAutomaticTransfer(AUTOMATIC_TRANSFER(true, token));
        holder.start(token);

        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_ApprovalNotConsumed.selector, address(token), address(holder), ADDRESS2, VALUE
            )
        );
        rule.approveTransferRequestWithId(0, true);
        assertEq(token.balanceOf(ADDRESS2), 0);
    }

    function testOperatorCanRevokeAnApprovalWithReset() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(0);
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testHolderCannotCancelAnExecutedOrCancelledRequest() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        _transfer(VALUE);
        vm.prank(ADDRESS1);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _request(VALUE);
        vm.startPrank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        ruleConditionalTransfer.cancelTransferRequest(0);
        vm.stopPrank();
    }

    function testOperatorCanApproveADeniedRequestDirectly() public {
        _request(VALUE);
        _decide(VALUE, 0, false);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(_key(VALUE));
        _transfer(VALUE);
        _assertStatus(VALUE, STATUS.EXECUTED);
    }

    function testMaxIdIsInvalid() public {
        vm.startPrank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_InvalidId.selector);
        ruleConditionalTransfer.approveTransferRequestWithId(type(uint256).max, true);
        vm.expectRevert(RuleConditionalTransfer_InvalidId.selector);
        ruleConditionalTransfer.resetRequestStatus(type(uint256).max);
        vm.expectRevert(RuleConditionalTransfer_InvalidId.selector);
        ruleConditionalTransfer.cancelTransferRequest(type(uint256).max);
        vm.stopPrank();
    }

    function testBatchIsAtomic() public {
        _request(1);
        _request(2);
        uint256[] memory ids = new uint256[](3);
        ids[1] = 1;
        ids[2] = 0; // duplicate: already decided by the first item
        bool[] memory approved = new bool[](3);
        approved[0] = true;
        approved[1] = true;
        approved[2] = true;
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        ruleConditionalTransfer.approveTransferRequestBatchWithId(ids, approved);
        _assertStatus(1, STATUS.WAIT);
        _assertStatus(2, STATUS.WAIT);
    }

    /* ============ Partial approval ============ */
    function testPartialApprovalDeniesTheInitialRequest() public {
        _request(VALUE);
        _decide(VALUE, 4, true);
        _assertStatus(VALUE, STATUS.DENIED);
        _assertStatus(4, STATUS.APPROVED);
        _transfer(4);
        vm.expectRevert(RuleConditionalTransfer_TransferDenied.selector);
        _request(VALUE);
    }

    function testPartialApprovalOfTheWholeValue() public {
        _request(VALUE);
        _decide(VALUE, VALUE, true);
        _assertStatus(VALUE, STATUS.APPROVED);
        assertEq(ruleConditionalTransfer.requestId(), 1);
        _transfer(VALUE);
    }

    function testPartialApprovalOverwritesTheSmallerRequest() public {
        // The request for the partial value is WAIT, DENIED or EXECUTED
        _request(1);
        _request(2);
        _decide(2, 0, false);
        _request(3);
        _decide(3, 0, true);
        _transfer(3);
        for (uint256 smaller = 1; smaller <= 3; ++smaller) {
            _request(VALUE + smaller);
            _decide(VALUE + smaller, smaller, true);
            _assertStatus(VALUE + smaller, STATUS.DENIED);
            _assertStatus(smaller, STATUS.APPROVED);
            assertEq(_get(smaller).id, smaller - 1);
        }
    }

    function testPartialApprovalNeedsAWaitingRequest() public {
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        _decide(VALUE, 4, true);
    }

    /* ============ Time limits ============ */
    function testApproveAndTransferAtTheExactDeadlines() public {
        _request(VALUE);
        vm.warp(START + 7 days);
        _decide(VALUE, 0, true);
        assertEq(_get(VALUE).maxTime, START + 37 days);
        vm.warp(START + 37 days);
        assertTrue(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        uint256 snapshot = vm.snapshotState();
        _transfer(VALUE);
        vm.revertToState(snapshot);
        vm.warp(START + 37 days + 1);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testAnExpiredRequestCanStillBeDenied() public {
        _request(VALUE);
        vm.warp(START + 365 days);
        _decide(VALUE, 0, false);
        _assertStatus(VALUE, STATUS.DENIED);
    }

    function testMaxTimeLimitsMeanNoLimit() public {
        _setTimeLimit(type(uint256).max, type(uint256).max);
        _request(VALUE);
        vm.warp(START + 10_000 days);
        _decide(VALUE, 0, true);
        assertEq(_get(VALUE).maxTime, type(uint64).max);
        vm.warp(START + 20_000 days);
        _transfer(VALUE);
        _assertStatus(VALUE, STATUS.EXECUTED);
    }

    function testDeadlineIsCappedToUint64() public {
        uint256 max = type(uint64).max;
        uint256[4] memory limits = [max - START - 1, max - START, max - START + 1, max + 1];
        uint256[4] memory deadlines = [max - 1, max, max, max];
        for (uint256 i = 0; i < limits.length; ++i) {
            _setTimeLimit(7 days, limits[i]);
            _request(i + 1);
            _decide(i + 1, 0, true);
            assertEq(_get(i + 1).maxTime, deadlines[i]);
            assertTrue(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, i + 1));
        }
    }

    /// @dev Reduced to uint64, this limit would be zero: the approval would be refused after one second
    function testTimeLimitToApproveAboveUint64() public {
        _setTimeLimit(uint256(type(uint64).max) + 1, 30 days);
        _request(VALUE);
        vm.warp(START + 3650 days);
        _decide(VALUE, 0, true);
        _assertStatus(VALUE, STATUS.APPROVED);
    }

    /// @dev Reduced to uint64, this delay would be zero: each request would be approved immediately
    function testAutomaticApprovalDelayAboveUint64() public {
        _setAutomaticApproval(true, uint256(type(uint64).max) + 1);
        _request(VALUE);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        vm.warp(START + 3650 days);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
    }

    /// @dev The dates are stored as uint64, but are encoded as uint256 for the callers
    function testRequestIsReturnedWithTheSameEncodingAsUint256() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        (bool ok, bytes memory ret) = address(ruleConditionalTransfer)
            .staticcall(abi.encodeCall(ruleConditionalTransfer.getRequestTrade, (ADDRESS1, ADDRESS2, VALUE)));
        assertTrue(ok);
        bytes32 key = keccak256(abi.encode(ADDRESS1, ADDRESS2, VALUE));
        assertEq(ret, abi.encode(key, 0, ADDRESS1, ADDRESS2, VALUE, START, START + 30 days, uint256(STATUS.APPROVED)));
    }

    /// @dev The slot 6 of a request contains its two dates and its status
    function testDatesAndStatusShareOneSlot() public {
        _request(VALUE);
        vm.record();
        _decide(VALUE, 0, true);
        (, bytes32[] memory writes) = vm.accesses(address(ruleConditionalTransfer));
        for (uint256 i = 0; i < writes.length; ++i) {
            assertEq(writes[i], writes[0]);
        }
        uint256 slot = uint256(vm.load(address(ruleConditionalTransfer), writes[0]));
        assertEq(slot, START | (START + 30 days) << 64 | uint256(STATUS.APPROVED) << 128);
    }

    function testZeroTimeLimitsAllowTheSameBlockOnly() public {
        _setTimeLimit(0, 0);
        _request(VALUE);
        _decide(VALUE, 0, true);
        vm.warp(START + 1);
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testNewTimeLimitDoesNotChangeAnApprovedDeadline() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        _setTimeLimit(1, 1);
        vm.warp(START + 30 days);
        _transfer(VALUE);
    }

    /* ============ Automatic approval ============ */
    function testAutomaticApprovalMaxDelayMeansNever() public {
        _setAutomaticApproval(true, type(uint256).max);
        _request(VALUE);
        vm.warp(START + 10_000 days);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testAutomaticApprovalDoesNotReviveOtherStatus() public {
        _setAutomaticApproval(true, 90 days);
        // No request, denied, cancelled, expired approval, executed
        _request(1);
        _decide(1, 0, false);
        _request(2);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(1);
        _request(3);
        _decide(3, 0, true);
        _request(4);
        _decide(4, 0, true);
        _transfer(4);
        vm.warp(START + 365 days);
        for (uint256 value = 1; value <= 5; ++value) {
            assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, value));
            _expectNotApproved(ADDRESS1, ADDRESS2, value);
            _transfer(value);
        }
    }

    function testAskingAgainRestartsTheAutomaticApprovalDelay() public {
        _setAutomaticApproval(true, 90 days);
        _request(VALUE);
        vm.warp(START + 89 days);
        _request(VALUE);
        vm.warp(START + 90 days);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        vm.warp(START + 179 days);
        assertTrue(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
    }

    function testOperatorCannotRefuseAnAutomaticallyApprovedRequest() public {
        _setAutomaticApproval(true, 90 days);
        _request(VALUE);
        vm.warp(START + 90 days - 1);
        uint256 snapshot = vm.snapshotState();
        _decide(VALUE, 0, false);
        _assertStatus(VALUE, STATUS.DENIED);
        vm.revertToState(snapshot);

        vm.warp(START + 90 days);
        vm.expectRevert(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
        _decide(VALUE, 0, false);
        // A partial approval refuses the initial request
        vm.expectRevert(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
        _decide(VALUE, 4, true);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
        ruleConditionalTransfer.approveTransferRequestWithId(0, false);
        _transfer(VALUE);
        _assertStatus(VALUE, STATUS.EXECUTED);
    }

    function testOperatorCanResetAnAutomaticallyApprovedRequest() public {
        _setAutomaticApproval(true, 90 days);
        _request(VALUE);
        vm.warp(START + 91 days);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(0);
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testLateApprovalDoesNotAddADeadline() public {
        _setTimeLimit(type(uint256).max, 0);
        _setAutomaticApproval(true, 90 days);
        _request(1);
        _request(2);
        vm.warp(START + 90 days - 1);
        _decide(1, 0, true);
        assertEq(_get(1).maxTime, START + 90 days - 1);
        vm.warp(START + 90 days);
        _decide(2, 0, true);
        assertEq(_get(2).maxTime, type(uint64).max);
        vm.warp(START + 10_000 days);
        _transfer(2);
        _expectNotApproved(ADDRESS1, ADDRESS2, 1);
        _transfer(1);
    }

    function testDirectApprovalDoesNotAddADeadlineAfterTheDelay() public {
        _setAutomaticApproval(true, 90 days);
        _request(VALUE);
        vm.warp(START + 90 days);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(_key(VALUE));
        assertEq(_get(VALUE).maxTime, type(uint64).max);
        // Without request waiting, the usual deadline applies
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(_key(1));
        assertEq(_get(1).maxTime, START + 120 days);
    }

    function testAChangeOfTheOptionAppliesToExistingRequests() public {
        _request(VALUE);
        vm.warp(START + 90 days);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        _setAutomaticApproval(true, 90 days);
        assertTrue(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        _setAutomaticApproval(false, 90 days);
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        _decide(VALUE, 0, false);
        _assertStatus(VALUE, STATUS.DENIED);
    }

    function testARefusalBatchRevertsIfOneRequestIsTooLate() public {
        _setAutomaticApproval(true, 90 days);
        _request(1);
        vm.warp(START + 1);
        _request(2);
        vm.warp(START + 90 days);
        uint256[] memory ids = new uint256[](2);
        ids[0] = 1;
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
        ruleConditionalTransfer.approveTransferRequestBatchWithId(ids, new bool[](2));
        _assertStatus(2, STATUS.WAIT);
    }

    function testLateRefusalIsPossibleIfTheOptionIsInactive() public {
        _setAutomaticApproval(false, 90 days);
        _request(VALUE);
        vm.warp(START + 91 days);
        _decide(VALUE, 0, false);
        _assertStatus(VALUE, STATUS.DENIED);
    }

    /* ============ Automatic transfer ============ */
    function testAutomaticTransferConsumesTheApproval() public {
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(2 * VALUE);
        _request(VALUE);
        _decide(VALUE, 0, true);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 110);
        _assertStatus(VALUE, STATUS.EXECUTED);
        // The remaining allowance does not allow anybody to perform a second transfer
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testAutomaticTransferSkippedIfNotPossible() public {
        // Insufficient allowance
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(VALUE - 1);
        _request(VALUE);
        _decide(VALUE, 0, true);
        _assertStatus(VALUE, STATUS.APPROVED);
        // Deactivated
        _allow(100);
        _setAutomaticTransfer(false, address(CMTAT_CONTRACT));
        _request(VALUE);
        _decide(VALUE, 0, true);
        _assertStatus(VALUE, STATUS.APPROVED);
        // No token
        _setAutomaticTransfer(true, ZERO_ADDRESS);
        _request(VALUE);
        _decide(VALUE, 0, true);
        _assertStatus(VALUE, STATUS.APPROVED);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 100);
        // The holder can still transfer
        _transfer(VALUE);
    }

    function testAutomaticTransferSkippedWithoutBalance() public {
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(type(uint256).max);
        _request(101); // balance + 1
        _request(VALUE);
        uint256[] memory ids = new uint256[](2);
        ids[1] = 1;
        bool[] memory approved = new bool[](2);
        approved[0] = true;
        approved[1] = true;
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequestBatchWithId(ids, approved);
        // The first request does not block the second one
        _assertStatus(101, STATUS.APPROVED);
        _assertStatus(VALUE, STATUS.EXECUTED);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 100 + VALUE);
    }

    function testAutomaticTransferOfTheWholeBalance() public {
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(100);
        _request(100);
        _decide(100, 0, true);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS1), 0);
        _assertStatus(100, STATUS.EXECUTED);
    }

    function testAutomaticTransferRevertsIfTheTokenRefusesIt() public {
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(VALUE);
        _request(VALUE);
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.pause();
        vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
        _decide(VALUE, 0, true);
        _assertStatus(VALUE, STATUS.WAIT);
    }

    /// @dev Known limit: the approval, and its batch, revert if the token refuses the transfer
    function testAutomaticTransferBatchRevertsIfFrozen() public {
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(type(uint256).max);
        _request(1);
        _request(VALUE);
        uint256[] memory ids = new uint256[](2);
        ids[1] = 1;
        bool[] memory approved = new bool[](2);
        approved[0] = true;
        approved[1] = true;

        // Balance partially frozen: enough for the first request only
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.freezePartialTokens(ADDRESS1, 95);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectPartialRevert(IERC7943FungibleEnforcementEventAndError.ERC7943InsufficientUnfrozenBalance.selector);
        ruleConditionalTransfer.approveTransferRequestBatchWithId(ids, approved);

        // Recipient frozen
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.setAddressFrozen(ADDRESS2, true);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(
            abi.encodeWithSelector(IERC7943FungibleSendReceiveError.ERC7943CannotReceive.selector, ADDRESS2)
        );
        ruleConditionalTransfer.approveTransferRequestBatchWithId(ids, approved);
        _assertStatus(1, STATUS.WAIT);
        _assertStatus(VALUE, STATUS.WAIT);
    }

    /// @dev The refusal of a rule placed after this one cancels the consumption
    function testRefusalOfAnotherRuleKeepsTheRequest() public {
        RuleBlacklist blacklist = new RuleBlacklist(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        blacklist.addAddress(ADDRESS2);
        ruleEngineMock.addRule(blacklist);
        vm.stopPrank();
        _request(VALUE);
        _decide(VALUE, 0, true);
        vm.expectPartialRevert(RuleBlacklistInvariantStorage.RuleBlacklist_InvalidTransfer.selector);
        _transfer(VALUE);
        _assertStatus(VALUE, STATUS.APPROVED);
    }

    function testAutomaticTransferRevertsForAnotherTokenEvenIfExempt() public {
        _whitelistBoth();
        PlainERC20 plain = new PlainERC20();
        plain.mint(ADDRESS1, VALUE);
        vm.prank(ADDRESS1);
        plain.approve(address(ruleConditionalTransfer), VALUE);
        _setAutomaticTransfer(true, address(plain));
        _request(VALUE);
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_ApprovalNotConsumed.selector, address(plain), ADDRESS1, ADDRESS2, VALUE
            )
        );
        _decide(VALUE, 0, true);
    }

    function testAutomaticTransferRevertsIfTheTokenDoesNotUseTheRule() public {
        PlainERC20 plain = new PlainERC20();
        plain.mint(ADDRESS1, VALUE);
        vm.prank(ADDRESS1);
        plain.approve(address(ruleConditionalTransfer), VALUE);
        _setAutomaticTransfer(true, address(plain));
        _request(VALUE);
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_ApprovalNotConsumed.selector, address(plain), ADDRESS1, ADDRESS2, VALUE
            )
        );
        _decide(VALUE, 0, true);
        assertEq(plain.balanceOf(ADDRESS1), VALUE);
        _assertStatus(VALUE, STATUS.WAIT);
    }

    function testAutomaticTransferOfAnExemptPairIsExecuted() public {
        _whitelistBoth();
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(VALUE);
        _request(VALUE);
        vm.expectEmit(true, true, true, true, address(ruleConditionalTransfer));
        emit transferProcessed(keccak256(abi.encode(ADDRESS1, ADDRESS2, VALUE)), ADDRESS1, ADDRESS2, VALUE, 0);
        _decide(VALUE, 0, true);
        _assertStatus(VALUE, STATUS.EXECUTED);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 110);
    }

    function testABurnRequestCanBeApprovedWithAutomaticTransfer() public {
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(100);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ZERO_ADDRESS, VALUE);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequestWithId(0, true);
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.burn(ADDRESS1, VALUE);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS1), 90);
        assertEq(ruleConditionalTransfer.getRequestByStatus(STATUS.EXECUTED).length, 1);
    }

    /* ============ Mint and burn ============ */
    function testMintAndBurnWithARequest() public {
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        _expectNotApproved(ZERO_ADDRESS, ADDRESS1, VALUE);
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        ruleConditionalTransfer.createTransferRequestWithApproval(
            TransferRequestKeyElement({from: ZERO_ADDRESS, to: ADDRESS1, value: VALUE})
        );
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        _expectNotApproved(ZERO_ADDRESS, ADDRESS1, VALUE);
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        _expectNotApproved(ADDRESS1, ZERO_ADDRESS, VALUE);
        CMTAT_CONTRACT.burn(ADDRESS1, VALUE);
        vm.stopPrank();
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS1), 110);
    }

    function testIssuanceOptionsDoNotExemptTransfers() public {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setIssuanceOptions(ISSUANCE(true, true));
        assertTrue(ruleConditionalTransfer.canTransfer(ZERO_ADDRESS, ADDRESS1, VALUE));
        assertTrue(ruleConditionalTransfer.canTransfer(ADDRESS1, ZERO_ADDRESS, VALUE));
        assertFalse(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE));
    }

    /* ============ Whitelist ============ */
    function testAnExemptTransferExecutesAnApprovedRequest() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        _whitelistBoth();
        _transfer(VALUE);
        _assertStatus(VALUE, STATUS.EXECUTED);
        // The approval can not be used again once the addresses are no longer whitelisted
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        ruleWhitelist.removeAddress(ADDRESS2);
        _expectNotApproved(ADDRESS1, ADDRESS2, VALUE);
        _transfer(VALUE);
    }

    function testAnExemptTransferExecutesAWaitingRequest() public {
        _setAutomaticTransfer(true, address(CMTAT_CONTRACT));
        _allow(VALUE);
        _request(VALUE);
        _whitelistBoth();
        _transfer(VALUE);
        _assertStatus(VALUE, STATUS.EXECUTED);
        // The operator can not trigger a second transfer
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        _decide(VALUE, 0, true);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 100 + VALUE);
    }

    function testAnExemptTransferKeepsTheOtherStatus() public {
        _request(1);
        _decide(1, 0, false);
        _request(2);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(1);
        _request(3);
        _whitelistBoth();
        _transfer(1);
        _transfer(2);
        _transfer(0);
        _transfer(VALUE);
        _assertStatus(1, STATUS.DENIED);
        _assertStatus(2, STATUS.NONE);
        _assertStatus(3, STATUS.WAIT);
        assertEq(ruleConditionalTransfer.requestId(), 3);
    }

    function testAnExemptTransferExecutesAnExpiredRequest() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        vm.warp(START + 31 days);
        _whitelistBoth();
        _transfer(VALUE);
        _assertStatus(VALUE, STATUS.EXECUTED);
    }

    function testAnExemptBurnExecutesItsRequest() public {
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ZERO_ADDRESS, 1);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(
            TransferRequestKeyElement({from: ADDRESS1, to: ZERO_ADDRESS, value: 2})
        );
        ruleConditionalTransfer.setIssuanceOptions(ISSUANCE(false, true));
        CMTAT_CONTRACT.burn(ADDRESS1, 1);
        CMTAT_CONTRACT.burn(ADDRESS1, 2);
        vm.stopPrank();
        assertEq(ruleConditionalTransfer.getRequestByStatus(STATUS.EXECUTED).length, 2);
    }

    /// @dev Known limit: the token does not call the rule for a forced transfer
    function testAForcedTransferDoesNotCloseTheRequest() public {
        _request(VALUE);
        _decide(VALUE, 0, true);
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.forcedTransfer(ADDRESS1, ADDRESS2, VALUE);
        _assertStatus(VALUE, STATUS.APPROVED);
    }

    function testAnExemptMintExecutesItsRequest() public {
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(
            TransferRequestKeyElement({from: ZERO_ADDRESS, to: ADDRESS1, value: VALUE})
        );
        ruleConditionalTransfer.setIssuanceOptions(ISSUANCE(true, false));
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        ruleConditionalTransfer.setIssuanceOptions(ISSUANCE(false, false));
        _expectNotApproved(ZERO_ADDRESS, ADDRESS1, VALUE);
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        vm.stopPrank();
    }

    function testWhitelistDoesNotExemptMint() public {
        _whitelistBoth();
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        _expectNotApproved(ZERO_ADDRESS, ADDRESS1, VALUE);
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
    }

    function testCannotSetAnInvalidWhitelist() public {
        // A deny-list would exempt the blacklisted addresses
        address blacklist = address(new RuleBlacklist(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS));
        address[5] memory invalid = [
            blacklist,
            address(CMTAT_CONTRACT),
            ATTACKER,
            address(new PolarityOnly()),
            address(new ListWithoutPolarity())
        ];
        for (uint256 i = 0; i < invalid.length; ++i) {
            vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
            vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_InvalidWhitelist.selector, invalid[i]));
            ruleConditionalTransfer.setConditionalWhitelist(IAddressList(invalid[i]));
        }
        vm.prank(ATTACKER);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector,
                ATTACKER,
                RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE
            )
        );
        ruleConditionalTransfer.setConditionalWhitelist(IAddressList(ZERO_ADDRESS));
    }

    /* ============ Configuration events ============ */
    function testSettersEmitAndStore() public {
        vm.startPrank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectEmit(address(ruleConditionalTransfer));
        emit IssuanceOptionsUpdated(ISSUANCE(true, false));
        ruleConditionalTransfer.setIssuanceOptions(ISSUANCE(true, false));
        vm.expectEmit(address(ruleConditionalTransfer));
        emit TimeLimitUpdated(TIME_LIMIT(1, 2));
        ruleConditionalTransfer.setTimeLimit(TIME_LIMIT(1, 2));
        vm.expectEmit(address(ruleConditionalTransfer));
        emit AutomaticApprovalUpdated(AUTOMATIC_APPROVAL(true, 3));
        ruleConditionalTransfer.setAutomaticApproval(AUTOMATIC_APPROVAL(true, 3));
        vm.expectEmit(address(ruleConditionalTransfer));
        emit AutomaticTransferUpdated(AUTOMATIC_TRANSFER(true, IERC20(address(CMTAT_CONTRACT))));
        ruleConditionalTransfer.setAutomaticTransfer(AUTOMATIC_TRANSFER(true, IERC20(address(CMTAT_CONTRACT))));
        vm.stopPrank();
        (
            ISSUANCE memory issuance,
            TIME_LIMIT memory timeLimit,
            AUTOMATIC_APPROVAL memory approval,
            AUTOMATIC_TRANSFER memory transfer_
        ) = ruleConditionalTransfer.options();
        assertTrue(issuance.authorizedMintWithoutApproval);
        assertFalse(issuance.authorizedBurnWithoutApproval);
        assertEq(timeLimit.timeLimitToApprove, 1);
        assertEq(timeLimit.timeLimitToTransfer, 2);
        assertTrue(approval.isActivate);
        assertEq(approval.timeLimitBeforeAutomaticApproval, 3);
        assertTrue(transfer_.isActivate);
        assertEq(address(transfer_.cmtat), address(CMTAT_CONTRACT));
    }

    /* ============ Getters ============ */
    function testGetRequestByStatusInRange() public {
        for (uint256 value = 1; value <= 5; ++value) {
            _request(value);
        }
        _decide(3, 0, false);
        TransferRequest[] memory r = ruleConditionalTransfer.getRequestByStatusInRange(STATUS.WAIT, 1, 4);
        assertEq(r.length, 2);
        assertEq(r[0].id, 1);
        assertEq(r[1].id, 3);
        assertEq(ruleConditionalTransfer.getRequestByStatusInRange(STATUS.WAIT, 0, type(uint256).max).length, 4);
        assertEq(ruleConditionalTransfer.getRequestByStatusInRange(STATUS.WAIT, 2, 2).length, 0);
        assertEq(ruleConditionalTransfer.getRequestByStatusInRange(STATUS.WAIT, 4, 1).length, 0);
        assertEq(ruleConditionalTransfer.getRequestByStatusInRange(STATUS.WAIT, 5, 9).length, 0);
        assertEq(ruleConditionalTransfer.getRequestByStatus(STATUS.WAIT).length, 4);
    }

    /* ============ Fuzz ============ */
    /// @dev The views always agree with the result of the transfer
    function testFuzz_ViewsAgreeWithTransferred(
        address from,
        address to,
        uint256 value,
        uint8 action,
        uint32 elapsed,
        uint32 autoDelay,
        bool autoApproval
    ) public {
        vm.assume(from != ZERO_ADDRESS);
        if (autoApproval) {
            _setAutomaticApproval(true, autoDelay);
        }
        action = uint8(bound(action, 0, 4));
        if (value != 0 && action > 0) {
            vm.prank(from);
            ruleConditionalTransfer.createTransferRequest(to, value);
            vm.startPrank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
            if (action == 2) {
                ruleConditionalTransfer.approveTransferRequestWithId(0, true);
            }
            if (action == 3) {
                // Without delay, the request is already approved: it can not be refused and stays WAIT
                bool alreadyApproved = autoApproval && autoDelay == 0;
                if (alreadyApproved) {
                    vm.expectRevert(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
                }
                ruleConditionalTransfer.approveTransferRequestWithId(0, false);
                if (alreadyApproved) {
                    action = 1;
                }
            }
            if (action == 4) {
                ruleConditionalTransfer.resetRequestStatus(0);
            }
            vm.stopPrank();
        }
        vm.warp(START + elapsed);

        // Without delay, the request is approved automatically before the operator does it: no deadline
        bool expected = value == 0 || (action == 2 && (elapsed <= 30 days || (autoApproval && autoDelay == 0)))
            || (action == 1 && autoApproval && elapsed >= autoDelay);
        assertEq(ruleConditionalTransfer.canTransfer(from, to, value), expected);
        assertEq(ruleConditionalTransfer.canTransferFrom(ADDRESS3, from, to, value), expected);
        assertEq(ruleConditionalTransfer.detectTransferRestriction(from, to, value), expected ? 0 : 46);

        if (!expected) {
            _expectNotApproved(from, to, value);
        }
        vm.prank(address(ruleEngineMock));
        ruleConditionalTransfer.transferred(from, to, value);
        if (expected && value != 0) {
            assertFalse(ruleConditionalTransfer.canTransfer(from, to, value));
        }
    }

    function testFuzz_PartialApproval(uint256 value, uint256 partialValue) public {
        value = bound(value, 1, type(uint256).max);
        _request(value);
        if (partialValue > value) {
            vm.expectRevert(RuleConditionalTransfer_InvalidValueApproved.selector);
            _decide(value, partialValue, true);
            return;
        }
        _decide(value, partialValue, true);
        uint256 approved = partialValue == 0 ? value : partialValue;
        assertTrue(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, approved));
        assertEq(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, value), approved == value);
    }

    function testFuzz_TimeLimitsNeverOverflow(uint256 toApprove, uint256 toTransfer, uint256 delay) public {
        _setTimeLimit(toApprove, toTransfer);
        _setAutomaticApproval(true, delay);
        _request(VALUE);
        ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE);
        _decide(VALUE, 0, true);
        assertGe(_get(VALUE).maxTime, START);
        _transfer(VALUE);
    }
}
