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
    uint256 constant AUTO_DELAY = 20 days;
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
        (TransferRequest memory r, bytes32 key) = _pickExisting(seed);
        Model storage m = model[key];
        bool late = approved && block.timestamp > m.askTime + 7 days;
        bool tooLate = !approved && block.timestamp >= m.askTime + AUTO_DELAY;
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
        m.status = approved ? STATUS.APPROVED : STATUS.DENIED;
        if (approved) {
            m.deadline = block.timestamp + 30 days;
        }
    }

    function directApproval(uint256 seed) external {
        (address from, address to, uint256 value, bytes32 key) = _pick(seed);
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
        // No deadline if the request was already approved automatically
        bool automatic = m.status == STATUS.WAIT && block.timestamp >= m.askTime + AUTO_DELAY;
        m.deadline = automatic ? type(uint64).max : block.timestamp + 30 days;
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
        Model storage m = model[keys[seed % keys.length]];
        uint256 limit = m.askTime + ((seed >> 128) % 2 == 0 ? 7 days : AUTO_DELAY);
        if (m.status == STATUS.APPROVED || m.status == STATUS.LOCKED) {
            limit = m.deadline;
        }
        if (limit == type(uint64).max) {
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
        bool automatic = m.status == STATUS.WAIT && block.timestamp >= m.askTime + AUTO_DELAY;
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
        bytes4[] memory selectors = new bytes4[](11);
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
