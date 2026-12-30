// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import "../HelperContract.sol";

/**
 * @dev Random actions of holders and of the operator. The handler keeps its own model of each request, written
 * independently from the contract, and checks that a transfer succeeds if and only if the model allows it.
 */
contract Handler is Test, HelperContract {
    uint256 constant MAX_VALUE = 4;
    address[3] internal actors = [ADDRESS1, ADDRESS2, ADDRESS3];

    struct Model {
        STATUS status;
        uint256 askTime;
        uint256 deadline;
    }
    mapping(bytes32 => Model) internal model;
    mapping(address => uint256) internal balances;
    bytes32[] public keys;
    bool internal whitelisted;
    // Options, changed during the test
    uint256 internal timeToApprove = 7 days;
    uint256 internal timeToTransfer = 30 days;
    bool internal automaticActive = true;
    uint256 internal automaticDelay = 20 days;

    constructor(CMTATStandardStandalone token, RuleConditionalTransfer rule, RuleWhitelist list) {
        ruleWhitelist = list;
        CMTAT_CONTRACT = token;
        for (uint256 i = 0; i < 3; ++i) {
            balances[actors[i]] = token.balanceOf(actors[i]);
        }
        ruleConditionalTransfer = rule;
    }

    function _pick(uint256 seed) internal view returns (address from, address to, uint256 value, bytes32 key) {
        from = actors[seed % 3];
        to = actors[(seed >> 8) % 3];
        value = ((seed >> 16) % MAX_VALUE) + 1;
        key = keccak256(abi.encode(from, to, value));
    }

    function _pickExisting(uint256 seed) internal view returns (TransferRequest memory r, bytes32 key) {
        key = keys[seed % keys.length];
        (, uint256 id, TransferRequestKeyElement memory e,,,) = ruleConditionalTransfer.transferRequests(key);
        r.id = id;
        r.keyElement = e;
    }

    /// @dev The fuzzer often gives small or repeated numbers, whose high bits are always zero
    function _mix(uint256 seed) internal view returns (uint256) {
        return uint256(keccak256(abi.encode(seed, block.timestamp)));
    }

    /// @dev Three times out of four, a waiting request if there is one, half of the time around one of its limits.
    /// Without this, a random decision is almost always refused.
    function _pickForDecision(uint256 seed) internal returns (TransferRequest memory r, bytes32 key) {
        seed = _mix(seed);
        uint256 index = seed % keys.length;
        if ((seed >> 64) % 4 != 0) {
            for (uint256 i = 0; i < keys.length; ++i) {
                uint256 candidate = (index + i) % keys.length;
                if (model[keys[candidate]].status == STATUS.WAIT) {
                    index = candidate;
                    break;
                }
            }
        }
        if ((seed >> 72) % 2 == 0) {
            _warpToLimit(keys[index], seed, seed >> 80);
        }
        return _pickExisting(index);
    }

    function _track(bytes32 key) internal {
        for (uint256 i = 0; i < keys.length; ++i) {
            if (keys[i] == key) {
                return;
            }
        }
        keys.push(key);
    }

    function _locked(Model storage m) internal view returns (bool) {
        return m.status == STATUS.LOCKED && block.timestamp <= m.deadline;
    }

    function _automatic(Model storage m) internal view returns (bool) {
        // Written with a subtraction, because a delay can be type(uint256).max
        return automaticActive && m.status == STATUS.WAIT && block.timestamp - m.askTime >= automaticDelay;
    }

    /// @dev Must be called before the change of status
    function _approvalDeadline(Model storage m) internal view returns (uint256) {
        // No deadline if the request was already approved automatically
        if (_automatic(m) || timeToTransfer > type(uint64).max - block.timestamp) {
            return type(uint64).max;
        }
        return block.timestamp + timeToTransfer;
    }

    /// @dev Between one hour and 40 days, or without limit
    function _duration(uint256 seed) internal pure returns (uint256) {
        return seed % 8 == 0 ? type(uint256).max : bound(seed, 1 hours, 40 days);
    }

    function _expectLocked(bytes32 key) internal {
        (, uint256 id,,,,) = ruleConditionalTransfer.transferRequests(key);
        vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_RequestLocked.selector, id));
    }

    function request(uint256 seed, bool existing) external {
        (address from, address to, uint256 value, bytes32 key) = _pick(seed);
        if (existing && keys.length != 0) {
            TransferRequest memory r;
            (r, key) = _pickExisting(seed);
            (from, to, value) = (r.keyElement.from, r.keyElement.to, r.keyElement.value);
        }
        if (_locked(model[key])) {
            _expectLocked(key);
            vm.prank(from);
            ruleConditionalTransfer.createTransferRequest(to, value);
            return;
        }
        vm.prank(from);
        if (model[key].status == STATUS.DENIED) {
            vm.expectRevert(RuleConditionalTransfer_TransferDenied.selector);
            ruleConditionalTransfer.createTransferRequest(to, value);
            return;
        }
        ruleConditionalTransfer.createTransferRequest(to, value);
        model[key] = Model(STATUS.WAIT, block.timestamp, 0);
        _track(key);
    }

    function decide(uint256 seed, bool approved) external {
        if (keys.length == 0) {
            return;
        }
        (TransferRequest memory r, bytes32 key) = _pickForDecision(seed);
        Model storage m = model[key];
        bool late = approved && m.status == STATUS.WAIT && block.timestamp - m.askTime > timeToApprove;
        bool tooLate = !approved && _automatic(m);
        if (m.status != STATUS.WAIT) {
            vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        } else if (late) {
            vm.expectRevert(RuleConditionalTransfer_timeExceeded.selector);
        } else if (tooLate) {
            vm.expectRevert(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
        }
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequestWithId(r.id, approved);
        if (m.status != STATUS.WAIT || late || tooLate) {
            return;
        }
        if (approved) {
            m.deadline = _approvalDeadline(m);
        }
        m.status = approved ? STATUS.APPROVED : STATUS.DENIED;
    }

    /// @dev Refuses the request and approves another one for a part of the amount, or for the whole amount.
    /// The time limit to approve does not apply.
    function decidePartially(uint256 seed, uint256 partialValue) external {
        if (keys.length == 0) {
            return;
        }
        (TransferRequest memory r, bytes32 key) = _pickForDecision(seed);
        TransferRequestKeyElement memory e = r.keyElement;
        partialValue = bound(partialValue, 1, e.value);
        bytes32 partialKey = keccak256(abi.encode(e.from, e.to, partialValue));
        Model storage m = model[key];
        Model storage p = model[partialKey];
        bool allowed;
        if (m.status != STATUS.WAIT) {
            vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        } else if (_automatic(m)) {
            vm.expectRevert(RuleConditionalTransfer_AlreadyApprovedAutomatically.selector);
        } else if (_locked(p)) {
            // The initial request must not be refused either
            _expectLocked(partialKey);
        } else {
            allowed = true;
        }
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.approveTransferRequest(e, partialValue, true);
        if (!allowed) {
            return;
        }
        m.status = STATUS.DENIED;
        // The two requests are the same one if the whole amount is approved
        p.deadline = _approvalDeadline(p);
        p.status = STATUS.APPROVED;
        _track(partialKey);
    }

    /// @dev Applies to the waiting requests, but not to the deadline of an approval
    function changeTimeLimit(uint256 approveSeed, uint256 transferSeed) external {
        timeToApprove = _duration(_mix(approveSeed));
        timeToTransfer = _duration(_mix(transferSeed));
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setTimeLimit(TIME_LIMIT(timeToApprove, timeToTransfer));
    }

    /// @dev Applies to the waiting requests: one approved automatically can go back to waiting
    function changeAutomaticApproval(uint256 seed) external {
        seed = _mix(seed);
        automaticActive = (seed >> 128) % 4 != 0;
        automaticDelay = _duration(seed);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setAutomaticApproval(AUTOMATIC_APPROVAL(automaticActive, automaticDelay));
    }

    function directApproval(uint256 seed, bool existing) external {
        (address from, address to, uint256 value, bytes32 key) = _pick(seed);
        if (existing && keys.length != 0) {
            TransferRequest memory r;
            (r, key) = _pickForDecision(seed);
            (from, to, value) = (r.keyElement.from, r.keyElement.to, r.keyElement.value);
        }
        Model storage m = model[key];
        bool locked = _locked(m);
        if (locked) {
            _expectLocked(key);
        }
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithApproval(TransferRequestKeyElement(from, to, value));
        if (locked) {
            return;
        }
        m.deadline = _approvalDeadline(m);
        m.status = STATUS.APPROVED;
        _track(key);
    }

    function lock(uint256 seed, uint256 duration) external {
        (address from, address to, uint256 value, bytes32 key) = _pick(seed);
        uint64 deadline = uint64(block.timestamp + bound(duration, 0, 60 days));
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.createTransferRequestWithLockedApproval(
            TransferRequestKeyElement(from, to, value), deadline
        );
        model[key].status = STATUS.LOCKED;
        model[key].deadline = deadline;
        _track(key);
    }

    function changeLockDeadline(uint256 seed, uint256 duration) external {
        if (keys.length == 0) {
            return;
        }
        (TransferRequest memory r, bytes32 key) = _pickExisting(seed);
        uint64 deadline = uint64(block.timestamp + bound(duration, 0, 60 days));
        // An expired lock can be extended, until the holder changes the request
        bool allowed = model[key].status == STATUS.LOCKED;
        if (!allowed) {
            vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        }
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.changeLockDeadline(r.id, deadline);
        if (allowed) {
            model[key].deadline = deadline;
        }
    }

    function cancel(uint256 seed) external {
        if (keys.length == 0) {
            return;
        }
        (TransferRequest memory r, bytes32 key) = _pickExisting(seed);
        STATUS status = model[key].status;
        bool locked = _locked(model[key]);
        bool allowed = !locked && (status == STATUS.WAIT || status == STATUS.APPROVED || status == STATUS.LOCKED);
        if (locked) {
            _expectLocked(key);
        } else if (!allowed) {
            vm.expectRevert(RuleConditionalTransfer_Wrong_Status.selector);
        }
        vm.prank(r.keyElement.from);
        ruleConditionalTransfer.cancelTransferRequest(r.id);
        if (allowed) {
            model[key].status = STATUS.NONE;
        }
    }

    function reset(uint256 seed) external {
        if (keys.length == 0) {
            return;
        }
        (TransferRequest memory r, bytes32 key) = _pickExisting(seed);
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.resetRequestStatus(r.id);
        model[key].status = STATUS.NONE;
    }

    /// @dev ADDRESS1 and ADDRESS2 are in the list, ADDRESS3 is not
    function toggleWhitelist() external {
        IAddressList list = whitelisted ? IAddressList(ZERO_ADDRESS) : IAddressList(address(ruleWhitelist));
        vm.prank(CONDITIONAL_TRANSFER_OPERATOR_ADDRESS);
        ruleConditionalTransfer.setConditionalWhitelist(list);
        whitelisted = !whitelisted;
    }

    function warp(uint256 seed) external {
        vm.warp(block.timestamp + bound(seed, 1 hours, 10 days));
    }

    /// @dev Goes to the limits of an existing request, or one second before or after
    function warpToLimit(uint256 seed, uint256 offset) external {
        if (keys.length == 0) {
            return;
        }
        seed = _mix(seed);
        _warpToLimit(keys[seed % keys.length], seed, offset);
    }

    function _warpToLimit(bytes32 key, uint256 seed, uint256 offset) internal {
        Model storage m = model[key];
        uint256 duration = (seed >> 128) % 2 == 0 ? timeToApprove : automaticDelay;
        uint256 limit = duration == type(uint256).max ? 0 : m.askTime + duration;
        if (m.status == STATUS.APPROVED || m.status == STATUS.LOCKED) {
            limit = m.deadline;
        }
        // No limit
        if (limit == 0 || limit == type(uint64).max) {
            return;
        }
        limit = limit + (offset % 3) - 1;
        if (limit > block.timestamp) {
            vm.warp(limit);
        }
    }

    function transfer(uint256 seed, bool existing) external {
        (address from, address to, uint256 value, bytes32 key) = _pick(seed);
        if (existing && keys.length != 0) {
            TransferRequest memory r;
            (r, key) = _pickExisting(seed);
            (from, to, value) = (r.keyElement.from, r.keyElement.to, r.keyElement.value);
        }
        Model storage m = model[key];
        bool approved = (m.status == STATUS.APPROVED || m.status == STATUS.LOCKED) && block.timestamp <= m.deadline;
        bool automatic = _automatic(m);
        bool exempt = whitelisted && from != ADDRESS3 && to != ADDRESS3;
        assertEq(CMTAT_CONTRACT.canTransfer(from, to, value), exempt || approved || automatic, "view");
        if (exempt) {
            vm.prank(from);
            CMTAT_CONTRACT.transfer(to, value);
            balances[from] -= value;
            balances[to] += value;
            // An open request is closed, and does not allow another transfer
            if (m.status == STATUS.WAIT || m.status == STATUS.APPROVED || m.status == STATUS.LOCKED) {
                m.status = STATUS.EXECUTED;
            }
            return;
        }
        if (!approved && !automatic) {
            vm.expectRevert(
                abi.encodeWithSelector(
                    RuleConditionalTransfer_InvalidTransfer.selector,
                    address(ruleConditionalTransfer),
                    from,
                    to,
                    value,
                    46
                )
            );
        }
        vm.prank(from);
        CMTAT_CONTRACT.transfer(to, value);
        if (!approved && !automatic) {
            return;
        }
        balances[from] -= value;
        balances[to] += value;
        m.status = STATUS.EXECUTED;
    }

    /* ============ Checks ============ */
    function checkBalances() external view {
        for (uint256 i = 0; i < 3; ++i) {
            assertEq(CMTAT_CONTRACT.balanceOf(actors[i]), balances[actors[i]], "balance");
        }
    }

    function checkModel() external view {
        assertEq(ruleConditionalTransfer.requestId(), keys.length, "one id per key");
        for (uint256 id = 0; id < keys.length; ++id) {
            bytes32 key = ruleConditionalTransfer.IdToKey(id);
            assertEq(key, keys[id], "id to key");
            (
                bytes32 storedKey,
                uint256 storedId,
                TransferRequestKeyElement memory e,
                uint256 askTime,
                uint256 maxTime,
                STATUS status
            ) = ruleConditionalTransfer.transferRequests(key);
            assertEq(storedKey, key);
            assertEq(storedId, id);
            assertEq(keccak256(abi.encode(e.from, e.to, e.value)), key);
            assertEq(uint256(status), uint256(model[key].status), "status");
            if (status == STATUS.WAIT) {
                assertEq(askTime, model[key].askTime, "ask time");
            }
            if (status == STATUS.APPROVED || status == STATUS.LOCKED) {
                assertEq(maxTime, model[key].deadline, "deadline");
            }
            if (status == STATUS.LOCKED) {
                assertLt(maxTime, type(uint64).max, "a lock always ends");
            }
            if (status == STATUS.EXECUTED) {
                assertEq(askTime + maxTime, 0, "times cleared");
            }
        }
    }
}

contract RuleConditionalTransferInvariantTest is Test, HelperContract {
    Handler handler;

    function setUp() public {
        vm.warp(1_800_000_000);
        CMTAT_CONTRACT = new CMTATDeployment().cmtat();
        ruleEngineMock = new RuleEngine(DEFAULT_ADMIN_ADDRESS, address(CMTAT_CONTRACT));
        OPTION memory options_ = _defaultOptions();
        options_.automaticApproval = AUTOMATIC_APPROVAL(true, 20 days);
        ruleConditionalTransfer =
            new RuleConditionalTransfer(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, ruleEngineMock, options_);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        CMTAT_CONTRACT.mint(ADDRESS1, 1e6);
        CMTAT_CONTRACT.mint(ADDRESS2, 1e6);
        CMTAT_CONTRACT.mint(ADDRESS3, 1e6);
        ruleEngineMock.addRule(ruleConditionalTransfer);
        CMTAT_CONTRACT.setRuleEngine(ruleEngineMock);
        ruleConditionalTransfer.grantRole(
            RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE, CONDITIONAL_TRANSFER_OPERATOR_ADDRESS
        );
        vm.stopPrank();
        ruleWhitelist = new RuleWhitelist(address(this), ZERO_ADDRESS, false, true);
        ruleWhitelist.addAddress(ADDRESS1);
        ruleWhitelist.addAddress(ADDRESS2);
        handler = new Handler(CMTAT_CONTRACT, ruleConditionalTransfer, ruleWhitelist);
        bytes4[] memory selectors = new bytes4[](14);
        selectors[13] = Handler.changeAutomaticApproval.selector;
        selectors[12] = Handler.changeTimeLimit.selector;
        selectors[11] = Handler.decidePartially.selector;
        selectors[10] = Handler.changeLockDeadline.selector;
        selectors[9] = Handler.lock.selector;
        selectors[7] = Handler.toggleWhitelist.selector;
        selectors[8] = Handler.warpToLimit.selector;
        selectors[0] = Handler.request.selector;
        selectors[1] = Handler.decide.selector;
        selectors[2] = Handler.directApproval.selector;
        selectors[3] = Handler.cancel.selector;
        selectors[4] = Handler.reset.selector;
        selectors[5] = Handler.warp.selector;
        selectors[6] = Handler.transfer.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
        targetContract(address(handler));
    }

    function invariant_ContractMatchesTheModel() public view {
        handler.checkModel();
    }

    function invariant_OnlyAllowedTransfersMoveTokens() public view {
        handler.checkBalances();
    }
}
