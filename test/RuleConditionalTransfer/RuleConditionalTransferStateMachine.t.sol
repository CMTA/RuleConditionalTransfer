// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import "../HelperContract.sol";

/**
 * @title Every action from every state of a request
 * @dev The states include the effect of time, which the status does not show: for example, a request which waits for
 * longer than the time limit keeps the status WAIT, but can no longer be approved. Each test covers one action and
 * gives, for each state, the next status or the expected error. The same table is in doc/README.md.
 */
contract RuleConditionalTransferStateMachineTest is Test, HelperContract {
    // States of a request
    uint256 constant NONE = 0;
    uint256 constant WAIT = 1;
    uint256 constant WAIT_LATE = 2;
    uint256 constant WAIT_AUTOMATIC = 3;
    uint256 constant APPROVED = 4;
    uint256 constant APPROVED_EXPIRED = 5;
    uint256 constant LOCKED = 6;
    uint256 constant LOCKED_EXPIRED = 7;
    uint256 constant DENIED = 8;
    uint256 constant EXECUTED = 9;
    uint256 constant STATES = 10;

    enum Action {
        REQUEST,
        CANCEL,
        APPROVE,
        REFUSE,
        CREATE_APPROVED,
        CREATE_LOCKED,
        CHANGE_LOCK,
        RESET,
        TRANSFER,
        EXEMPT_TRANSFER
    }

    /// @dev `revertSelector` is zero if the action is possible
    struct Expected {
        STATUS next;
        bytes4 revertSelector;
    }

    uint256 constant VALUE = 10;
    uint64 constant START = 1_800_000_000;
    uint256 constant AUTOMATIC_DELAY = 20 days;
    uint256 constant LOCK_DURATION = 3 days;
    TransferRequestKeyElement element = TransferRequestKeyElement(ADDRESS1, ADDRESS2, VALUE);

    function setUp() public {
        vm.warp(START);
        CMTAT_CONTRACT = new CMTATDeployment().cmtat();
        ruleEngineMock = new RuleEngine(DEFAULT_ADMIN_ADDRESS, address(CMTAT_CONTRACT));
        // 7 days to approve, 30 days to transfer
        OPTION memory options_ = _defaultOptions();
        options_.automaticApproval = AUTOMATIC_APPROVAL(true, AUTOMATIC_DELAY);
        ruleConditionalTransfer =
            new RuleConditionalTransfer(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, ruleEngineMock, options_);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.mint(ADDRESS1, 100);
        ruleEngineMock.addRule(ruleConditionalTransfer);
        CMTAT_CONTRACT.setRuleEngine(ruleEngineMock);
        ruleConditionalTransfer.grantRole(
            RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE, CONDITIONAL_TRANSFER_OPERATOR_ADDRESS
        );
        vm.stopPrank();
        ruleWhitelist = new RuleWhitelist(address(this), ZERO_ADDRESS, false, true);
        ruleWhitelist.addAddress(ADDRESS1);
        ruleWhitelist.addAddress(ADDRESS2);
    }

    /* ============ Token holder ============ */
    function testRequestFromEveryState() public {
        Expected[] memory expected = _all(_next(STATUS.WAIT));
        expected[LOCKED] = _error(RuleConditionalTransfer_RequestLocked.selector);
        expected[DENIED] = _error(RuleConditionalTransfer_TransferDenied.selector);
        _check(Action.REQUEST, expected);
    }

    function testCancelFromEveryState() public {
        Expected[] memory expected = _all(_next(STATUS.NONE));
        expected[LOCKED] = _error(RuleConditionalTransfer_RequestLocked.selector);
        expected[NONE] = _error(RuleConditionalTransfer_Wrong_Status.selector);
        expected[DENIED] = _error(RuleConditionalTransfer_Wrong_Status.selector);
        expected[EXECUTED] = _error(RuleConditionalTransfer_Wrong_Status.selector);
        _check(Action.CANCEL, expected);
    }

    /* ============ Rule operator ============ */
    function testApproveFromEveryState() public {
        Expected[] memory expected = _all(_error(RuleConditionalTransfer_Wrong_Status.selector));
        expected[WAIT] = _next(STATUS.APPROVED);
        expected[WAIT_LATE] = _error(RuleConditionalTransfer_timeExceeded.selector);
        expected[WAIT_AUTOMATIC] = _error(RuleConditionalTransfer_timeExceeded.selector);
        _check(Action.APPROVE, expected);
    }

    function testRefuseFromEveryState() public {
        Expected[] memory expected = _all(_error(RuleConditionalTransfer_Wrong_Status.selector));
        expected[WAIT] = _next(STATUS.DENIED);
        expected[WAIT_LATE] = _next(STATUS.DENIED);
        expected[WAIT_AUTOMATIC] = _error(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
        _check(Action.REFUSE, expected);
    }

    function testCreateApprovedFromEveryState() public {
        Expected[] memory expected = _all(_next(STATUS.APPROVED));
        expected[LOCKED] = _error(RuleConditionalTransfer_RequestLocked.selector);
        _check(Action.CREATE_APPROVED, expected);
    }

    function testCreateLockedFromEveryState() public {
        _check(Action.CREATE_LOCKED, _all(_next(STATUS.LOCKED)));
    }

    function testChangeLockDeadlineFromEveryState() public {
        Expected[] memory expected = _all(_error(RuleConditionalTransfer_Wrong_Status.selector));
        expected[LOCKED] = _next(STATUS.LOCKED);
        expected[LOCKED_EXPIRED] = _next(STATUS.LOCKED);
        _check(Action.CHANGE_LOCK, expected);
    }

    function testResetFromEveryState() public {
        _check(Action.RESET, _all(_next(STATUS.NONE)));
    }

    /* ============ Transfer ============ */
    function testTransferFromEveryState() public {
        Expected[] memory expected = _all(_error(RuleConditionalTransfer_InvalidTransfer.selector));
        expected[WAIT_AUTOMATIC] = _next(STATUS.EXECUTED);
        expected[APPROVED] = _next(STATUS.EXECUTED);
        expected[LOCKED] = _next(STATUS.EXECUTED);
        _check(Action.TRANSFER, expected);
    }

    /// @dev Both addresses are in the whitelist: always possible, and closes an open request, even expired
    function testExemptTransferFromEveryState() public {
        Expected[] memory expected = _all(_next(STATUS.EXECUTED));
        expected[NONE] = _next(STATUS.NONE);
        expected[DENIED] = _next(STATUS.DENIED);
        _check(Action.EXEMPT_TRANSFER, expected);
    }

    /* ============ Partial approval ============ */
    /// @dev Creates another request, already approved: the time limit to approve does not apply
    function testPartialApprovalWhenItIsTooLateToApprove() public {
        _reach(WAIT_LATE);
        vm.startPrank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        vm.expectRevert(RuleConditionalTransfer_timeExceeded.selector);
        ruleConditionalTransfer.approveTransferRequest(element, 0, true);
        ruleConditionalTransfer.approveTransferRequest(element, VALUE - 1, true);
        vm.stopPrank();
        assertEq(uint256(_get().status), uint256(STATUS.DENIED));
        TransferRequest memory partialRequest = ruleConditionalTransfer.getRequestTrade(ADDRESS1, ADDRESS2, VALUE - 1);
        assertEq(uint256(partialRequest.status), uint256(STATUS.APPROVED));
        assertEq(partialRequest.maxTime, block.timestamp + 30 days);
        assertFalse(CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE));
        assertTrue(CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE - 1));
    }

    /// @dev The refused request and the approved request are the same one
    function testPartialApprovalOfTheWholeAmountWhenItIsTooLateToApprove() public {
        _reach(WAIT_LATE);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(element, VALUE, true);
        assertEq(uint256(_get().status), uint256(STATUS.APPROVED));
        assertEq(_get().maxTime, block.timestamp + 30 days);
        assertTrue(CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE));
    }

    /// @dev The holder already has the right to transfer the smaller amount: the partial approval adds no deadline
    function testPartialApprovalOfAnAmountAlreadyApprovedAutomatically() public {
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ADDRESS2, VALUE - 1);
        vm.warp(block.timestamp + AUTOMATIC_DELAY);
        _perform(Action.REQUEST, 0, 0);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(element, VALUE - 1, true);
        TransferRequest memory partialRequest = ruleConditionalTransfer.getRequestTrade(ADDRESS1, ADDRESS2, VALUE - 1);
        assertEq(uint256(partialRequest.status), uint256(STATUS.APPROVED));
        assertEq(partialRequest.maxTime, type(uint64).max);
        assertEq(uint256(_get().status), uint256(STATUS.DENIED));
    }

    /* ============ Utils ============ */
    function _next(STATUS status) internal pure returns (Expected memory) {
        return Expected(status, bytes4(0));
    }

    function _error(bytes4 selector) internal pure returns (Expected memory) {
        return Expected(STATUS.NONE, selector);
    }

    function _all(Expected memory value) internal pure returns (Expected[] memory expected) {
        expected = new Expected[](STATES);
        for (uint256 i = 0; i < STATES; ++i) {
            expected[i] = value;
        }
    }

    function _get() internal view returns (TransferRequest memory) {
        return ruleConditionalTransfer.getRequestTrade(ADDRESS1, ADDRESS2, VALUE);
    }

    function _check(Action action, Expected[] memory expected) internal {
        for (uint256 state = 0; state < STATES; ++state) {
            string memory label = string.concat("state ", vm.toString(state));
            uint256 snapshot = vm.snapshotState();
            _reach(state);
            // The new dates must differ from the previous ones. The state is still the same one day later
            vm.warp(block.timestamp + 1 days);
            TransferRequest memory before = _get();
            uint256 balance = CMTAT_CONTRACT.balanceOf(ADDRESS2);
            bool isTransfer = action == Action.TRANSFER || action == Action.EXEMPT_TRANSFER;

            _perform(action, before.id, expected[state].revertSelector);

            if (expected[state].revertSelector != bytes4(0)) {
                assertEq(keccak256(abi.encode(_get())), keccak256(abi.encode(before)), label);
                assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), balance, label);
            } else {
                STATUS next = expected[state].next;
                assertEq(uint256(_get().status), uint256(next), label);
                assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS2), balance + (isTransfer ? VALUE : 0), label);
                // The new state is never an expired one
                if (next == STATUS.WAIT) {
                    assertEq(_get().askTime, block.timestamp, label);
                } else if (next == STATUS.LOCKED) {
                    assertEq(_get().maxTime, block.timestamp + LOCK_DURATION, label);
                } else if (next == STATUS.APPROVED) {
                    // An automatic approval has no deadline, and keeps this advantage
                    assertEq(
                        _get().maxTime, state == WAIT_AUTOMATIC ? type(uint64).max : block.timestamp + 30 days, label
                    );
                }
                assertEq(
                    CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE),
                    next == STATUS.APPROVED || next == STATUS.LOCKED,
                    label
                );
            }
            assertTrue(vm.revertToStateAndDelete(snapshot));
        }
    }

    /// @dev Creates the request, then puts it in the state, and checks that a transfer is possible only if expected
    function _reach(uint256 state) internal {
        if (state == APPROVED || state == APPROVED_EXPIRED) {
            _perform(Action.CREATE_APPROVED, 0, 0);
        } else if (state == LOCKED || state == LOCKED_EXPIRED) {
            _perform(Action.CREATE_LOCKED, 0, 0);
        } else {
            _perform(Action.REQUEST, 0, 0);
        }
        if (state == NONE) {
            _perform(Action.CANCEL, 0, 0);
        } else if (state == WAIT_LATE) {
            vm.warp(START + 7 days + 1);
        } else if (state == WAIT_AUTOMATIC) {
            vm.warp(START + AUTOMATIC_DELAY);
        } else if (state == APPROVED_EXPIRED) {
            vm.warp(START + 30 days + 1);
        } else if (state == LOCKED_EXPIRED) {
            vm.warp(START + LOCK_DURATION + 1);
        } else if (state == DENIED) {
            _perform(Action.REFUSE, 0, 0);
        } else if (state == EXECUTED) {
            _perform(Action.APPROVE, 0, 0);
            _perform(Action.TRANSFER, 0, 0);
        }
        assertEq(
            CMTAT_CONTRACT.canTransfer(ADDRESS1, ADDRESS2, VALUE),
            state == WAIT_AUTOMATIC || state == APPROVED || state == LOCKED,
            "reached state"
        );
    }

    function _perform(Action action, uint256 id, bytes4 revertSelector) internal {
        uint64 deadline = uint64(block.timestamp + LOCK_DURATION);
        if (action == Action.EXEMPT_TRANSFER) {
            vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
            ruleConditionalTransfer.setConditionalWhitelist(ruleWhitelist);
        }
        bool byHolder = action == Action.REQUEST || action == Action.CANCEL || action == Action.TRANSFER
            || action == Action.EXEMPT_TRANSFER;
        vm.startPrank(byHolder ? ADDRESS1 : CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        if (revertSelector != bytes4(0)) {
            vm.expectPartialRevert(revertSelector);
        }
        if (action == Action.REQUEST) {
            ruleConditionalTransfer.createTransferRequest(ADDRESS2, VALUE);
        } else if (action == Action.CANCEL) {
            ruleConditionalTransfer.cancelTransferRequest(id);
        } else if (action == Action.APPROVE) {
            ruleConditionalTransfer.approveTransferRequestWithId(id, true);
        } else if (action == Action.REFUSE) {
            ruleConditionalTransfer.approveTransferRequestWithId(id, false);
        } else if (action == Action.CREATE_APPROVED) {
            ruleConditionalTransfer.createTransferRequestWithApproval(element);
        } else if (action == Action.CREATE_LOCKED) {
            ruleConditionalTransfer.createTransferRequestWithLockedApproval(element, deadline);
        } else if (action == Action.CHANGE_LOCK) {
            ruleConditionalTransfer.changeLockDeadline(id, deadline);
        } else if (action == Action.RESET) {
            ruleConditionalTransfer.resetRequestStatus(id);
        } else {
            CMTAT_CONTRACT.transfer(ADDRESS2, VALUE);
        }
        vm.stopPrank();
        if (action == Action.EXEMPT_TRANSFER) {
            vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
            ruleConditionalTransfer.setConditionalWhitelist(IAddressList(ZERO_ADDRESS));
        }
    }
}
