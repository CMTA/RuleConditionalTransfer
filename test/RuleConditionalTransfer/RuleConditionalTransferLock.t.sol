// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ERC2771Forwarder} from "@openzeppelin/contracts/metatx/ERC2771Forwarder.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import "../HelperContract.sol";

/**
 * @title Approval locked by the operator, which the token holder can not cancel or replace
 */
contract RuleConditionalTransferLockTest is Test, HelperContract {
    uint256 constant VALUE = 10;
    uint256 constant BALANCE = 100;
    uint64 constant START = 1_800_000_000;
    uint64 constant DEADLINE = START + 3 days;
    address constant FORWARDER = address(0xF0);
    TransferRequestKeyElement element = TransferRequestKeyElement(ADDRESS1, ADDRESS2, VALUE);
    bytes32 key = keccak256(abi.encode(ADDRESS1, ADDRESS2, VALUE));

    function setUp() public {
        vm.warp(START);
        CMTAT_CONTRACT = new CMTATDeployment().cmtat();
        ruleEngineMock = new RuleEngine(DEFAULT_ADMIN_ADDRESS, address(CMTAT_CONTRACT));
        ruleConditionalTransfer =
            new RuleConditionalTransfer(DEFAULT_ADMIN_ADDRESS, FORWARDER, ruleEngineMock, _defaultOptions());
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.mint(ADDRESS1, BALANCE);
        ruleEngineMock.addRule(ruleConditionalTransfer);
        CMTAT_CONTRACT.setRuleEngine(ruleEngineMock);
        ruleConditionalTransfer.grantRole(
            RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE, CONDITIONAL_TRANSFER_OPERATOR_ADDRESS
        );
        vm.stopPrank();
    }

    /* ============ Utils ============ */
    function _lock(uint64 deadline) internal {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithLockedApproval(element, deadline);
    }

    function _approve() internal {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(element);
    }

    function _request() internal {
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ADDRESS2, VALUE);
    }

    function _get() internal view returns (TransferRequest memory) {
        return ruleConditionalTransfer.getRequestTrade(ADDRESS1, ADDRESS2, VALUE);
    }

    function _assertStatus(STATUS status) internal view {
        assertEq(uint256(_get().status), uint256(status));
    }

    function _assertLocked(uint64 deadline) internal view {
        _assertStatus(STATUS.LOCKED);
        assertEq(_get().maxTime, deadline);
    }

    function _expectLocked() internal {
        vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_RequestLocked.selector, _get().id));
    }

    function _expectRefusal() internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_InvalidTransfer.selector,
                address(ruleConditionalTransfer),
                ADDRESS1,
                ADDRESS2,
                VALUE,
                CODE_TRANSFER_REQUEST_NOT_APPROVED
            )
        );
    }

    function _transfer() internal {
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.transfer(ADDRESS2, VALUE);
    }

    function _elements() internal view returns (TransferRequestKeyElement[] memory elements) {
        elements = new TransferRequestKeyElement[](2);
        elements[0] = element;
        elements[1] = TransferRequestKeyElement(ADDRESS1, ZERO_ADDRESS, VALUE);
    }

    /* ============ Creation ============ */
    function testOperatorCanLockAnApproval() public {
        vm.expectEmit(true, true, true, true, address(ruleConditionalTransfer));
        emit transferLocked(key, ADDRESS1, ADDRESS2, VALUE, 0, DEADLINE);
        _lock(DEADLINE);
        _assertLocked(DEADLINE);
        assertEq(ruleConditionalTransfer.getRequestByStatus(STATUS.LOCKED).length, 1);
        assertEq(ruleConditionalTransfer.getRequestByStatus(STATUS.APPROVED).length, 0);
        assertTrue(CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE));
    }

    function testOperatorCanLockABatch() public {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithLockedApprovalBatch(_elements(), DEADLINE);
        _assertLocked(DEADLINE);
        TransferRequest memory burn = ruleConditionalTransfer.getRequestTrade(ADDRESS1, ZERO_ADDRESS, VALUE);
        assertEq(uint256(burn.status), uint256(STATUS.LOCKED));
        assertEq(burn.maxTime, DEADLINE);
    }

    /// @notice The last one replaces the first one: a single transfer is authorized
    function testCanLockTheSameRequestTwiceInABatch() public {
        TransferRequestKeyElement[] memory elements = _elements();
        elements[1] = elements[0];
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithLockedApprovalBatch(elements, DEADLINE);
        assertEq(ruleConditionalTransfer.requestId(), 1);
        _transfer();
        _expectRefusal();
        _transfer();
    }

    function testInvalidElementCancelsTheWholeBatch() public {
        TransferRequestKeyElement[] memory elements = _elements();
        elements[1].value = 0;
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_ZeroValueNotAllowed.selector);
        ruleConditionalTransfer.createTransferRequestWithLockedApprovalBatch(elements, DEADLINE);
        assertEq(ruleConditionalTransfer.requestId(), 0);
        _assertStatus(STATUS.NONE);
    }

    function testCannotLockAnEmptyBatch() public {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_EmptyArray.selector);
        ruleConditionalTransfer.createTransferRequestWithLockedApprovalBatch(
            new TransferRequestKeyElement[](0), DEADLINE
        );
    }

    function testCannotLockAnAmountOfZero() public {
        element.value = 0;
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_ZeroValueNotAllowed.selector);
        ruleConditionalTransfer.createTransferRequestWithLockedApproval(element, DEADLINE);
    }

    function testCannotLockWithoutAFutureAndFiniteDeadline() public {
        uint64[3] memory deadlines = [uint64(0), START - 1, type(uint64).max];
        for (uint256 i = 0; i < 3; ++i) {
            vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_InvalidDeadline.selector, deadlines[i]));
            _lock(deadlines[i]);
        }
        _lock(START);
        _assertLocked(START);
        _lock(type(uint64).max - 1);
        _assertLocked(type(uint64).max - 1);
    }

    function testOnlyTheOperatorCanLock() public {
        address[2] memory callers = [ATTACKER, ADDRESS1];
        for (uint256 i = 0; i < 2; ++i) {
            bytes memory expected = abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector,
                callers[i],
                RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE
            );
            vm.startPrank(callers[i]);
            vm.expectRevert(expected);
            ruleConditionalTransfer.createTransferRequestWithLockedApproval(element, DEADLINE);
            vm.expectRevert(expected);
            ruleConditionalTransfer.createTransferRequestWithLockedApprovalBatch(_elements(), DEADLINE);
            vm.stopPrank();
        }
    }

    /// @notice A lock replaces every status, and its deadline does not depend on the options
    function testCanLockFromEachStatus() public {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setAutomaticApproval(AUTOMATIC_APPROVAL(true, 1 hours));
        // WAIT, already approved automatically
        _request();
        vm.warp(START + 2 hours);
        _lock(DEADLINE);
        _assertLocked(DEADLINE);
        // LOCKED: the deadline can be reduced or extended
        _lock(DEADLINE - 1);
        _assertLocked(DEADLINE - 1);
        _lock(DEADLINE);
        // EXECUTED
        _transfer();
        _assertStatus(STATUS.EXECUTED);
        _lock(DEADLINE);
        _assertLocked(DEADLINE);
        // NONE, after a reset
        vm.startPrank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(0);
        vm.stopPrank();
        _lock(DEADLINE);
        // APPROVED
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(0);
        _approve();
        _lock(DEADLINE);
        _assertLocked(DEADLINE);
        // DENIED
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(0);
        _request();
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(element, 0, false);
        _assertStatus(STATUS.DENIED);
        _lock(DEADLINE);
        _assertLocked(DEADLINE);
        assertEq(ruleConditionalTransfer.requestId(), 1);
    }

    /* ============ Deadline ============ */
    function _changeDeadline(uint64 deadline) internal {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.changeLockDeadline(0, deadline);
    }

    function _expectWrongStatus() internal {
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
    }

    function testOperatorCanChangeTheDeadline() public {
        _lock(DEADLINE);
        uint64[3] memory deadlines = [DEADLINE + 1 days, DEADLINE - 1 days, START];
        for (uint256 i = 0; i < 3; ++i) {
            vm.expectEmit(true, true, true, true, address(ruleConditionalTransfer));
            emit transferLocked(key, ADDRESS1, ADDRESS2, VALUE, 0, deadlines[i]);
            _changeDeadline(deadlines[i]);
            _assertLocked(deadlines[i]);
        }
        // After the deadline, if the holder has not changed the request
        vm.warp(DEADLINE);
        _changeDeadline(DEADLINE + 1);
        _transfer();
        _assertStatus(STATUS.EXECUTED);
    }

    /// @notice The reason of this function: a second transfer is not authorized
    function testCannotChangeTheDeadlineAfterTheExecution() public {
        _lock(DEADLINE);
        _transfer();
        _expectWrongStatus();
        _changeDeadline(DEADLINE + 1);
        _expectRefusal();
        _transfer();
    }

    function testCannotChangeTheDeadlineOfAnotherStatus() public {
        // WAIT
        _request();
        _expectWrongStatus();
        _changeDeadline(DEADLINE);
        // DENIED
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(element, 0, false);
        _expectWrongStatus();
        _changeDeadline(DEADLINE);
        // APPROVED
        _approve();
        _expectWrongStatus();
        _changeDeadline(DEADLINE);
        // NONE: an expired lock cancelled by the holder
        _lock(START);
        vm.warp(START + 1);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _expectWrongStatus();
        _changeDeadline(DEADLINE);
    }

    /// @notice The protection of the holder's request follows the new deadline
    function testLockFollowsTheNewDeadline() public {
        _lock(DEADLINE);
        // Shorter
        _changeDeadline(DEADLINE - 1 days);
        vm.warp(DEADLINE - 1 days + 1);
        uint256 snapshot = vm.snapshotState();
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _assertStatus(STATUS.NONE);
        vm.revertToState(snapshot);
        // Longer, from an expired lock
        _changeDeadline(DEADLINE + 1 days);
        vm.warp(DEADLINE + 1 days);
        _expectLocked();
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _expectLocked();
        _request();
    }

    function testCannotExtendAnExpiredLockReplacedByTheHolder() public {
        _lock(START);
        vm.warp(START + 1);
        _request();
        _expectWrongStatus();
        _changeDeadline(DEADLINE);
        _assertStatus(STATUS.WAIT);
    }

    /// @notice Known behavior: the CMTAT does not call the rule for a forced transfer, so the approval is not used
    function testForcedTransferOfTheCMTATDoesNotUseALock() public {
        _lock(DEADLINE);
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.forcedTransfer(ADDRESS1, ADDRESS2, VALUE);
        _assertLocked(DEADLINE);
        // The extension keeps the approval of another transfer
        _changeDeadline(DEADLINE + 1);
        uint256 snapshot = vm.snapshotState();
        _transfer();
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 2 * VALUE);
        vm.revertToState(snapshot);
        // The reset removes it
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(0);
        _expectRefusal();
        _transfer();
    }

    function testCannotChangeToAnInvalidDeadline() public {
        _lock(DEADLINE);
        uint64[2] memory deadlines = [START - 1, type(uint64).max];
        for (uint256 i = 0; i < 2; ++i) {
            vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_InvalidDeadline.selector, deadlines[i]));
            _changeDeadline(deadlines[i]);
        }
        _assertLocked(DEADLINE);
    }

    function testCannotChangeTheDeadlineOfAnInvalidId() public {
        vm.expectRevert(RuleConditionalTransfer_InvalidId.selector);
        _changeDeadline(DEADLINE);
    }

    function testOnlyTheOperatorCanChangeTheDeadline() public {
        _lock(DEADLINE);
        address[2] memory callers = [ATTACKER, ADDRESS1];
        for (uint256 i = 0; i < 2; ++i) {
            vm.expectRevert(
                abi.encodeWithSelector(
                    IAccessControl.AccessControlUnauthorizedAccount.selector,
                    callers[i],
                    RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE
                )
            );
            vm.prank(callers[i]);
            ruleConditionalTransfer.changeLockDeadline(0, DEADLINE + 1);
        }
    }

    /* ============ Token holder ============ */
    function testHolderCannotRemoveTheLockBeforeItsEnd() public {
        _lock(DEADLINE);
        uint256[] memory ids = new uint256[](1);
        address[] memory tos = new address[](1);
        uint256[] memory values = new uint256[](1);
        (tos[0], values[0]) = (ADDRESS2, VALUE);
        uint64[2] memory times = [START, DEADLINE];
        for (uint256 i = 0; i < 2; ++i) {
            vm.warp(times[i]);
            vm.startPrank(ADDRESS1);
            _expectLocked();
            ruleConditionalTransfer.cancelTransferRequest(0);
            _expectLocked();
            ruleConditionalTransfer.cancelTransferRequestBatch(ids);
            _expectLocked();
            ruleConditionalTransfer.createTransferRequest(ADDRESS2, VALUE);
            _expectLocked();
            ruleConditionalTransfer.createTransferRequestBatch(tos, values);
            vm.stopPrank();
            _assertLocked(DEADLINE);
        }
    }

    function testHolderCannotRemoveTheLockWithTheForwarder() public {
        _lock(DEADLINE);
        bytes[2] memory calls = [
            abi.encodeCall(ruleConditionalTransfer.cancelTransferRequest, (0)),
            abi.encodeCall(ruleConditionalTransfer.createTransferRequest, (ADDRESS2, VALUE))
        ];
        for (uint256 i = 0; i < 2; ++i) {
            vm.prank(FORWARDER);
            (bool ok, bytes memory data) = address(ruleConditionalTransfer).call(abi.encodePacked(calls[i], ADDRESS1));
            assertFalse(ok);
            assertEq(data, abi.encodeWithSelector(RuleConditionalTransfer_RequestLocked.selector, 0));
        }
    }

    function testAnotherAccountCannotCancelALock() public {
        _lock(DEADLINE);
        vm.prank(ADDRESS2);
        vm.expectRevert(RuleConditionalTransfer_InvalidSender.selector);
        ruleConditionalTransfer.cancelTransferRequest(0);
    }

    function testHolderCanCancelAfterTheDeadline() public {
        _lock(DEADLINE);
        vm.warp(DEADLINE + 1);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _assertStatus(STATUS.NONE);
    }

    function testHolderCanRequestAgainAfterTheDeadline() public {
        _lock(DEADLINE);
        vm.warp(DEADLINE + 1);
        _expectRefusal();
        _transfer();
        _request();
        _assertStatus(STATUS.WAIT);
        assertEq(_get().maxTime, 0);
        // The request follows the usual rules again
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(element, 0, true);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _assertStatus(STATUS.NONE);
    }

    /* ============ Operator ============ */
    function testOrdinaryApprovalCannotReplaceALock() public {
        _lock(DEADLINE);
        TransferRequestKeyElement[] memory elements = _elements();
        vm.startPrank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        _expectLocked();
        ruleConditionalTransfer.createTransferRequestWithApproval(element);
        _expectLocked();
        ruleConditionalTransfer.createTransferRequestWithApprovalBatch(elements);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        ruleConditionalTransfer.approveTransferRequest(element, 0, true);
        vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        ruleConditionalTransfer.approveTransferRequestWithId(0, false);
        vm.stopPrank();
        _assertLocked(DEADLINE);
    }

    /// @notice A holder can not use a partial approval of another request to replace the lock
    function testPartialApprovalCannotReplaceALock() public {
        _lock(DEADLINE);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ADDRESS2, VALUE + 1);
        TransferRequestKeyElement memory larger = TransferRequestKeyElement(ADDRESS1, ADDRESS2, VALUE + 1);
        _expectLocked();
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(larger, VALUE, true);
        _assertLocked(DEADLINE);
    }

    /// @notice An ordinary approval after the deadline does not bring the lock back
    function testOrdinaryApprovalAfterTheDeadlineIsNotLocked() public {
        _lock(DEADLINE);
        vm.warp(DEADLINE + 1);
        _approve();
        _assertStatus(STATUS.APPROVED);
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _assertStatus(STATUS.NONE);
    }

    function testOperatorCanResetALock() public {
        _lock(DEADLINE);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(0);
        _expectRefusal();
        _transfer();
        _request();
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
        _assertStatus(STATUS.NONE);
    }

    function testOptionsDoNotChangeALock() public {
        _lock(DEADLINE);
        vm.startPrank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setTimeLimit(TIME_LIMIT(0, 0));
        ruleConditionalTransfer.setAutomaticApproval(AUTOMATIC_APPROVAL(true, 0));
        vm.stopPrank();
        vm.warp(DEADLINE);
        _assertLocked(DEADLINE);
        assertTrue(CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        vm.warp(DEADLINE + 1);
        assertFalse(CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE));
    }

    /// @notice The automatic transfer does not apply to a locked approval, even with an allowance
    function testLockDoesNotPerformTheAutomaticTransfer() public {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setAutomaticTransfer(AUTOMATIC_TRANSFER(true, IERC20(address(CMTAT_CONTRACT))));
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.approve(address(ruleConditionalTransfer), VALUE);
        _lock(DEADLINE);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 0);
        _assertLocked(DEADLINE);
    }

    /// @notice Known behaviour: a new lock after the execution authorizes a second transfer
    function testNewLockAfterTheExecutionAllowsASecondTransfer() public {
        _lock(DEADLINE);
        _transfer();
        _lock(DEADLINE + 1);
        _transfer();
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), 2 * VALUE);
    }

    /// @notice Known behaviour: a lock replaces a refusal, so the holder can request again after the deadline
    function testLockReplacesARefusal() public {
        _request();
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(element, 0, false);
        vm.prank(ADDRESS1);
        vm.expectRevert(RuleConditionalTransfer_TransferDenied.selector);
        ruleConditionalTransfer.createTransferRequest(ADDRESS2, VALUE);
        _lock(DEADLINE);
        vm.warp(DEADLINE + 1);
        _request();
        _assertStatus(STATUS.WAIT);
    }

    /// @notice An expired lock is not approved automatically, even if the holder made a request before
    function testExpiredLockIsNotApprovedAutomatically() public {
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setAutomaticApproval(AUTOMATIC_APPROVAL(true, 1 hours));
        _request();
        _lock(DEADLINE);
        vm.warp(uint256(DEADLINE) + 365 days);
        assertFalse(CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        _expectRefusal();
        _transfer();
    }

    /// @notice Known behaviour: a lock is kept when the RuleEngine changes, it must be reset before
    function testLockIsKeptAfterARebinding() public {
        _lock(DEADLINE);
        RuleEngine newEngine = new RuleEngine(DEFAULT_ADMIN_ADDRESS, address(CMTAT_CONTRACT));
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleConditionalTransfer.unbindRuleEngine();
        ruleConditionalTransfer.bindRuleEngine(address(newEngine));
        newEngine.addRule(ruleConditionalTransfer);
        CMTAT_CONTRACT.setRuleEngine(newEngine);
        vm.stopPrank();
        _assertLocked(DEADLINE);
        _transfer();
        _assertStatus(STATUS.EXECUTED);
    }

    /* ============ Execution ============ */
    function testLockAllowsOnlyOneTransfer() public {
        _lock(DEADLINE);
        vm.warp(DEADLINE);
        _transfer();
        _assertStatus(STATUS.EXECUTED);
        assertEq(_get().maxTime, 0);
        _expectRefusal();
        _transfer();
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), VALUE);
    }

    function testLockAllowsATransferFrom() public {
        _lock(DEADLINE);
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.approve(ADDRESS3, 2 * VALUE);
        vm.startPrank(ADDRESS3);
        CMTAT_CONTRACT.transferFrom(ADDRESS1, ADDRESS2, VALUE);
        _assertStatus(STATUS.EXECUTED);
        _expectRefusal();
        CMTAT_CONTRACT.transferFrom(ADDRESS1, ADDRESS2, VALUE);
        vm.stopPrank();
    }

    function testLockAllowsABurnTheHolderCannotBlock() public {
        element.to = ZERO_ADDRESS;
        _lock(DEADLINE);
        vm.startPrank(ADDRESS1);
        vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_RequestLocked.selector, 0));
        ruleConditionalTransfer.cancelTransferRequest(0);
        vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_RequestLocked.selector, 0));
        ruleConditionalTransfer.createTransferRequest(ZERO_ADDRESS, VALUE);
        vm.stopPrank();
        vm.prank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.burn(ADDRESS1, VALUE);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS1), BALANCE - VALUE);
    }

    function testLockAllowsOnlyOneMint() public {
        element = TransferRequestKeyElement(ZERO_ADDRESS, ADDRESS2, VALUE);
        _lock(DEADLINE);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.mint(ADDRESS2, VALUE);
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_InvalidTransfer.selector,
                address(ruleConditionalTransfer),
                ZERO_ADDRESS,
                ADDRESS2,
                VALUE,
                CODE_TRANSFER_REQUEST_NOT_APPROVED
            )
        );
        CMTAT_CONTRACT.mint(ADDRESS2, VALUE);
        vm.stopPrank();
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), VALUE);
    }

    function testExemptTransferClosesALock() public {
        _lock(DEADLINE);
        ruleWhitelist = new RuleWhitelist(address(this), ZERO_ADDRESS, false, true);
        ruleWhitelist.addAddress(ADDRESS1);
        ruleWhitelist.addAddress(ADDRESS2);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setConditionalWhitelist(IAddressList(address(ruleWhitelist)));
        _transfer();
        _assertStatus(STATUS.EXECUTED);
    }

    function testZeroAmountDoesNotUseALock() public {
        _lock(DEADLINE);
        vm.prank(ADDRESS1);
        CMTAT_CONTRACT.transfer(ADDRESS2, 0);
        _assertLocked(DEADLINE);
    }

    function testFuzzLockEndsAtItsDeadline(uint64 deadline, uint64 time) public {
        deadline = uint64(bound(deadline, START, type(uint64).max - 1));
        time = uint64(bound(time, START, type(uint64).max));
        _lock(deadline);
        vm.warp(time);
        bool active = time <= deadline;
        assertEq(ruleConditionalTransfer.canTransfer(ADDRESS1, ADDRESS2, VALUE), active);
        if (active) {
            _expectLocked();
        }
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.cancelTransferRequest(0);
    }
}
