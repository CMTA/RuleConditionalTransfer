// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test, Vm} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IRuleEngine} from "CMTAT/interfaces/engine/IRuleEngine.sol";
import {IAddressList} from "Rules/rules/interfaces/IAddressList.sol";
import {RuleConditionalTransfer} from "src/RuleConditionalTransfer.sol";
import {RuleConditionalTransferOwnable2Step} from "src/RuleConditionalTransferOwnable2Step.sol";
import {RuleConditionalTransferBase} from "src/abstract/RuleConditionalTransferBase.sol";
import {RuleConditionalTransferStorageTypes} from "src/abstract/RuleConditionalTransferStorageTypes.sol";

/// @dev Cheatcodes of Halmos used here
interface SVM {
    function enableSymbolicStorage(address account) external;
    function createCalldata(string memory contractName) external pure returns (bytes memory data);
}

/// @dev Allow-list whose content is symbolic
contract SymbolicWhitelist {
    mapping(address => bool) public isAddressListed;

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id != 0xffffffff;
    }

    function isAllowList() external pure returns (bool) {
        return true;
    }
}

/// @dev Token whose balances and allowances are symbolic. It calls the rule or not, depending on `callsRule`.
contract SymbolicToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    bool public callsRule;
    /// @dev Call made by the holder during the transfer: 1 or 2 before the hook, 3 or 4 after, else none
    uint8 public reentry;
    uint256 public reentryId;
    RuleConditionalTransferBase internal immutable RULE_;
    Vm internal constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    constructor(RuleConditionalTransferBase rule_) {
        RULE_ = rule_;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        _reenter(from, to, value, 1);
        if (callsRule) {
            RULE_.transferred(msg.sender, from, to, value);
        }
        _reenter(from, to, value, 3);
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        return true;
    }

    function _reenter(address from, address to, uint256 value, uint8 first) internal {
        if (reentry == first) {
            VM.prank(from);
            RULE_.createTransferRequest(to, value);
        } else if (reentry == first + 1) {
            VM.prank(from);
            RULE_.cancelTransferRequest(reentryId);
        }
    }
}

/**
 * @title Formal verification of the rule with Halmos
 * @dev Each `check_` function is a property proved for all its arguments. The storage of the rule is symbolic: the
 * proofs start from any state, not only from the states reached by a few calls. The assumptions on the requests are
 * in `_wellFormed`: `check_initialState_wellFormed` proves them after the deployment, and the functions
 * `check_anyCall_keepsWellFormed_*` after any direct call, if no token is configured for the automatic transfer. They
 * remain an assumption with such a token, and for the calls relayed by the forwarder.
 * Other assumptions: the time is below type(uint64).max and `requestId` below type(uint256).max, the whitelist
 * does not revert, and the account ADMIN is the operator who acts. The properties on any call have no token configured
 * for the automatic transfer, which has its own properties. The arrays have the lengths given in `halmos.toml`.
 * `forge test` ignores this file. Run it with `halmos`.
 */
abstract contract RuleConditionalTransferHalmos is Test, RuleConditionalTransferStorageTypes {
    SVM internal constant svm = SVM(address(uint160(uint256(keccak256("svm cheat code")))));
    address internal constant ADMIN = address(0xAD);
    address internal constant FORWARDER = address(0xF0);

    RuleConditionalTransferBase internal rule;
    SymbolicToken internal token;
    SymbolicWhitelist internal whitelist;

    struct Request {
        bytes32 key;
        uint256 id;
        address from;
        address to;
        uint256 value;
        uint64 askTime;
        uint64 maxTime;
        STATUS status;
    }

    /* ============ To define for each deployment version ============ */
    function _deploy(OPTION memory options_, address engine) internal virtual returns (RuleConditionalTransferBase);
    function _contractName() internal pure virtual returns (string memory);
    function _isOperator(address account) internal view virtual returns (bool);
    function _isBindingManager(address account) internal view virtual returns (bool);

    /* ============ Symbolic state ============ */
    /// @dev Any options, any whitelist (or none), any requests, any roles, any bindings, any time
    function _anyState(OPTION memory options_, bool hasWhitelist, bool hasToken, uint256 time) internal {
        // Beyond, `uint64(block.timestamp)` would be truncated
        vm.assume(time < type(uint64).max);
        vm.warp(time);
        options_.automaticTransfer.cmtat = IERC20(address(0));
        rule = _deploy(options_, address(0));
        if (hasToken) {
            token = new SymbolicToken(rule);
            svm.enableSymbolicStorage(address(token));
            options_.automaticTransfer.cmtat = IERC20(address(token));
            vm.prank(ADMIN);
            rule.setAutomaticTransfer(options_.automaticTransfer);
        }
        whitelist = new SymbolicWhitelist();
        svm.enableSymbolicStorage(address(whitelist));
        vm.prank(ADMIN);
        rule.setConditionalWhitelist(IAddressList(hasWhitelist ? address(whitelist) : address(0)));
        svm.enableSymbolicStorage(address(rule));
        vm.assume(rule.requestId() < type(uint256).max);
    }

    function _key(address from, address to, uint256 value) internal pure returns (bytes32) {
        return keccak256(abi.encode(from, to, value));
    }

    function _get(address from, address to, uint256 value) internal view returns (Request memory r) {
        TransferRequestKeyElement memory e;
        (r.key, r.id, e, r.askTime, r.maxTime, r.status) = rule.transferRequests(_key(from, to, value));
        (r.from, r.to, r.value) = (e.from, e.to, e.value);
    }

    /// @dev A lock always has an end, a waiting request has no deadline, and an executed one no date
    function _datesMatchStatus(Request memory r) internal pure returns (bool) {
        return _all(
            _any(r.status != STATUS.LOCKED, r.maxTime != type(uint64).max),
            _any(r.status != STATUS.WAIT, r.maxTime == 0),
            _any(r.status != STATUS.EXECUTED, _all(r.askTime == 0, r.maxTime == 0))
        );
    }

    function _wellFormed(Request memory r, address from, address to, uint256 value) internal view returns (bool) {
        bytes32 key = _key(from, to, value);
        bool empty = _all(r.key == bytes32(0), r.status == STATUS.NONE, r.askTime == 0, r.maxTime == 0);
        bool registered = _all(
            _all(
                _all(r.key == key, r.from == from, r.to == to, r.value == value),
                value != 0,
                r.id < rule.requestId(),
                rule.IdToKey(r.id) == key
            ),
            r.askTime <= block.timestamp,
            _datesMatchStatus(r)
        );
        return _any(empty, registered);
    }

    function _getWellFormed(address from, address to, uint256 value) internal view returns (Request memory r) {
        r = _get(from, to, value);
        vm.assume(_wellFormed(r, from, to, value));
    }

    function _same(Request memory a, Request memory b) internal pure returns (bool) {
        return _all(
            _all(
                _all(a.key == b.key, a.id == b.id, a.from == b.from, a.to == b.to),
                a.value == b.value,
                a.askTime == b.askTime,
                a.maxTime == b.maxTime
            ),
            a.status == b.status
        );
    }

    /* ============ Specification, written independently from the contract ============ */
    // Instead of `&&` and `||`, whose short circuits double the number of paths to explore

    function _all(bool a, bool b) internal pure returns (bool c) {
        assembly ("memory-safe") {
            c := and(a, b)
        }
    }

    function _all(bool a, bool b, bool c) internal pure returns (bool) {
        return _all(_all(a, b), c);
    }

    function _all(bool a, bool b, bool c, bool d) internal pure returns (bool) {
        return _all(_all(a, b), _all(c, d));
    }

    function _any(bool a, bool b) internal pure returns (bool c) {
        assembly ("memory-safe") {
            c := or(a, b)
        }
    }

    function _any(bool a, bool b, bool c) internal pure returns (bool) {
        return _any(_any(a, b), c);
    }

    /// @dev `start + duration <= block.timestamp`, without overflow
    function _elapsed(uint256 start, uint256 duration) internal view returns (bool) {
        unchecked {
            return _all(duration <= block.timestamp, start <= block.timestamp - duration);
        }
    }

    function _specAutomatic(Request memory r, OPTION memory o) internal view returns (bool) {
        return _all(
            r.status == STATUS.WAIT,
            o.automaticApproval.isActivate,
            _elapsed(r.askTime, o.automaticApproval.timeLimitBeforeAutomaticApproval)
        );
    }

    function _specLocked(Request memory r) internal view returns (bool) {
        return _all(r.status == STATUS.LOCKED, block.timestamp <= r.maxTime);
    }

    function _specApproved(Request memory r, OPTION memory o) internal view returns (bool) {
        return
            _any(_all(r.status == STATUS.APPROVED, block.timestamp <= r.maxTime), _specLocked(r), _specAutomatic(r, o));
    }

    /// @dev The bound token or the bound RuleEngine
    function _specExecutor(address caller) internal view returns (bool) {
        return _any(rule.isTokenBound(caller), _all(caller != address(0), caller == rule.ruleEngine()));
    }

    function _specOpen(Request memory r) internal pure returns (bool) {
        return _any(r.status == STATUS.WAIT, r.status == STATUS.APPROVED, r.status == STATUS.LOCKED);
    }

    function _specExempt(address from, address to, OPTION memory o, bool hasWhitelist) internal view returns (bool) {
        return _any(
            _all(from == address(0), o.issuance.authorizedMintWithoutApproval),
            _all(to == address(0), o.issuance.authorizedBurnWithoutApproval),
            _all(hasWhitelist, whitelist.isAddressListed(from), whitelist.isAddressListed(to))
        );
    }

    /// @dev `r` is the initial request, `p` the request with the smaller amount
    function _specPartial(Request memory r, Request memory p, OPTION memory o) internal view returns (bool) {
        return _all(r.status == STATUS.WAIT, !_specAutomatic(r, o), !_specLocked(p));
    }

    function _specDeadline(OPTION memory o) internal view returns (uint64) {
        uint256 limit = o.timeLimit.timeLimitToTransfer;
        return limit >= type(uint64).max - block.timestamp ? type(uint64).max : uint64(block.timestamp + limit);
    }

    /// @dev A new request takes the next id, an existing one keeps its own
    function _assertId(Request memory before, Request memory afterCall, uint256 count) internal pure {
        assert(afterCall.id == (before.key == bytes32(0) ? count : before.id));
    }

    /// @dev Next id, once the request has been created
    function _next(Request memory before, uint256 count) internal pure returns (uint256) {
        return before.key == bytes32(0) ? count + 1 : count;
    }

    /// @dev The request exists, with this status and these dates
    function _assertRequest(Request memory r, STATUS status, uint64 askTime, uint64 maxTime) internal pure {
        assert(r.key != bytes32(0));
        assert(r.status == status);
        assert(r.askTime == askTime);
        assert(r.maxTime == maxTime);
    }

    /*//////////////////////////////////////////////////////////////
                        1. TRANSFERS
    //////////////////////////////////////////////////////////////*/
    function _callHook(uint8 hook, address spender, address from, address to, uint256 value)
        internal
        returns (bool success)
    {
        bytes memory data;
        if (hook == 0) {
            data = abi.encodeWithSignature("transferred(address,address,uint256)", from, to, value);
        } else if (hook == 1) {
            data = abi.encodeWithSignature("transferred(address,address,address,uint256)", spender, from, to, value);
        } else if (hook == 2) {
            vm.assume(from == address(0));
            data = abi.encodeWithSignature("created(address,uint256)", to, value);
        } else {
            vm.assume(to == address(0));
            data = abi.encodeWithSignature("destroyed(address,uint256)", from, value);
        }
        (success,) = address(rule).call(data);
    }

    /// @dev The transfer is allowed: amount of zero, exemption, or approval which has not expired
    function _specAllowed(Request memory r, OPTION memory o, bool hasWhitelist, address from, address to, uint256 value)
        internal
        view
        returns (bool)
    {
        return _any(value == 0, _specExempt(from, to, o, hasWhitelist), _specApproved(r, o));
    }

    /// @dev Calls a view, which must not revert
    function _view(bytes memory data) internal view returns (uint256) {
        (bool success, bytes memory result) = address(rule).staticcall(data);
        assert(success);
        return abi.decode(result, (uint256));
    }

    /// @dev The restriction code is 0 if and only if the transfer is allowed and the rule bound
    function _checkCode(OPTION memory o, bool hasWhitelist, uint256 time, address from, address to, uint256 value)
        internal
    {
        _anyState(o, hasWhitelist, false, time);
        bool allowed = _specAllowed(_get(from, to, value), o, hasWhitelist, from, to, value);
        bool bound = _any(rule.ruleEngine() != address(0), rule.getTokenBound() != address(0));
        uint256 code = _view(abi.encodeCall(rule.detectTransferRestriction, (from, to, value)));
        assert((code == 0) == _all(bound, allowed));
        assert((code == 46) == _all(bound, !allowed));
        assert((code == 85) == !bound);
    }

    function check_views_withoutWhitelist(OPTION memory o, uint256 time, address from, address to, uint256 value)
        public
    {
        _checkCode(o, false, time, from, to, value);
    }

    function check_views_withWhitelist(OPTION memory o, uint256 time, address from, address to, uint256 value) public {
        _checkCode(o, true, time, from, to, value);
    }

    /// @dev The other views give the same answer
    function check_views_agree(
        OPTION memory o,
        uint256 time,
        uint8 viewId,
        address spender,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, true, false, time);
        _getWellFormed(from, to, value);
        uint256 code = _view(abi.encodeCall(rule.detectTransferRestriction, (from, to, value)));
        if (viewId == 0) {
            assert(_view(abi.encodeCall(rule.detectTransferRestrictionFrom, (spender, from, to, value))) == code);
        } else if (viewId == 1) {
            assert((_view(abi.encodeCall(rule.canTransfer, (from, to, value))) == 1) == (code == 0));
        } else {
            assert((_view(abi.encodeCall(rule.canTransferFrom, (spender, from, to, value))) == 1) == (code == 0));
        }
    }

    function check_views_executor(OPTION memory o, uint256 time, address caller) public {
        _anyState(o, true, false, time);
        assert(rule.isTransferExecutor(caller) == _specExecutor(caller));
    }

    /// @dev A transfer passes if and only if it is allowed. It uses the request if there is an open one.
    function _checkTransfer(
        OPTION memory o,
        bool hasWhitelist,
        uint256 time,
        uint8 hook,
        address caller,
        address spender,
        address from,
        address to,
        uint256 value
    ) internal {
        _anyState(o, hasWhitelist, false, time);
        Request memory r = _getWellFormed(from, to, value);
        vm.assume(_specExecutor(caller));
        vm.prank(caller);
        bool success = _callHook(hook, spender, from, to, value);
        assert(success == _specAllowed(r, o, hasWhitelist, from, to, value));
        Request memory afterCall = _get(from, to, value);
        if (_all(success, value != 0, _specOpen(r))) {
            _assertRequest(afterCall, STATUS.EXECUTED, 0, 0);
        } else {
            assert(_same(r, afterCall));
        }
    }

    function check_transfer_withoutWhitelist(
        OPTION memory o,
        uint256 time,
        uint8 hook,
        address caller,
        address spender,
        address from,
        address to,
        uint256 value
    ) public {
        _checkTransfer(o, false, time, hook, caller, spender, from, to, value);
    }

    function check_transfer_withWhitelist(
        OPTION memory o,
        uint256 time,
        uint8 hook,
        address caller,
        address spender,
        address from,
        address to,
        uint256 value
    ) public {
        _checkTransfer(o, true, time, hook, caller, spender, from, to, value);
    }

    /// @dev Without an exemption, an approval can not be used twice, now or later
    function check_transfer_approvalUsedOnce(
        OPTION memory o,
        bool hasWhitelist,
        uint256 time,
        uint256 laterTime,
        address caller,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, hasWhitelist, false, time);
        vm.assume(value != 0 && !_specExempt(from, to, o, hasWhitelist));
        vm.prank(caller);
        bool first = _callHook(0, address(0), from, to, value);
        vm.assume(first);
        vm.assume(laterTime >= time && laterTime < type(uint64).max);
        vm.warp(laterTime);
        vm.prank(caller);
        assert(!_callHook(0, address(0), from, to, value));
    }

    /// @dev An approval, locked or not, can be used until its deadline, and not after without an exemption
    function check_transfer_untilDeadline(
        OPTION memory o,
        uint256 time,
        uint256 laterTime,
        bool locked,
        uint64 lock,
        address executor,
        TransferRequestKeyElement memory element
    ) public {
        _anyState(o, false, false, time);
        vm.assume(_specExecutor(executor));
        _getWellFormed(element.from, element.to, element.value);
        vm.prank(ADMIN);
        if (locked) {
            rule.createTransferRequestWithLockedApproval(element, lock);
        } else {
            rule.createTransferRequestWithApproval(element);
        }
        uint256 deadline = _get(element.from, element.to, element.value).maxTime;
        vm.assume(_all(laterTime >= time, laterTime < type(uint64).max));
        vm.warp(laterTime);
        vm.prank(executor);
        bool success = _callHook(0, address(0), element.from, element.to, element.value);
        assert(success == _any(laterTime <= deadline, _specExempt(element.from, element.to, o, false)));
    }

    /// @dev Nobody else than the bound token or RuleEngine, the forwarder included, can use an approval
    function check_transfer_onlyExecutor(
        OPTION memory o,
        uint256 time,
        uint8 hook,
        address caller,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, true, false, time);
        vm.assume(!_specExecutor(caller));
        vm.prank(caller);
        assert(!_callHook(hook, address(0), from, to, value));
    }

    /*//////////////////////////////////////////////////////////////
                        2. ANY CALL
    //////////////////////////////////////////////////////////////*/
    /// @dev Any function with any arguments. See `halmos.toml` for the length of the arrays.
    function _anyCall(address caller) internal returns (bool success) {
        bytes memory data = svm.createCalldata(_contractName());
        vm.prank(caller);
        (success,) = address(rule).call(data);
    }

    /// @dev Part of the functions called: one per function which handles two requests with an approval, then the others
    enum PART {
        APPROVE_BATCH,
        APPROVE_BATCH_WITH_ID,
        CREATE_APPROVED_BATCH,
        CREATE_LOCKED_BATCH,
        OTHER_BATCH,
        SINGLE
    }

    /// @dev Each selector, known or not, is in exactly one part: the parts together are any call
    function _part(bytes4 selector) internal view returns (PART) {
        if (selector == rule.approveTransferRequestBatch.selector) {
            return PART.APPROVE_BATCH;
        }
        if (selector == rule.approveTransferRequestBatchWithId.selector) {
            return PART.APPROVE_BATCH_WITH_ID;
        }
        if (selector == rule.createTransferRequestWithApprovalBatch.selector) {
            return PART.CREATE_APPROVED_BATCH;
        }
        if (selector == rule.createTransferRequestWithLockedApprovalBatch.selector) {
            return PART.CREATE_LOCKED_BATCH;
        }
        if (
            selector == rule.createTransferRequestBatch.selector || selector == rule.cancelTransferRequestBatch.selector
                || selector == rule.resetRequestStatusBatch.selector
        ) {
            return PART.OTHER_BATCH;
        }
        return PART.SINGLE;
    }

    /// @dev Any call to a function of this part
    function _dataOf(PART part) internal view returns (bytes memory data) {
        data = svm.createCalldata(_contractName());
        // forge-lint: disable-next-line(unsafe-typecast)
        vm.assume(data.length >= 4 ? _part(bytes4(data)) == part : part == PART.SINGLE);
    }

    /// @dev Base of the induction: right after the deployment, with or without a RuleEngine, there is no request
    function check_initialState_wellFormed(
        OPTION memory o,
        uint256 time,
        address engine,
        address from,
        address to,
        uint256 value
    ) public {
        vm.assume(time < type(uint64).max);
        vm.warp(time);
        rule = _deploy(o, engine);
        assert(rule.requestId() == 0);
        assert(rule.ruleEngine() == engine);
        assert(rule.getTokenBound() == address(0));
        Request memory r = _get(from, to, value);
        assert(r.key == bytes32(0));
        assert(_wellFormed(r, from, to, value));
    }

    /// @dev Induction step: whoever calls, any request stays coherent with its key, its id and the counter.
    /// A request keeps its id, and an id its request.
    /// One property per part of the functions, see `PART`.
    struct Step {
        address caller;
        address from;
        address to;
        uint256 value;
        uint256 anyId;
    }

    function _keepsWellFormed(OPTION memory o, uint256 time, Step memory s, bytes memory data) internal {
        _anyState(o, true, false, time);
        Request memory r = _getWellFormed(s.from, s.to, s.value);
        uint256 count = rule.requestId();
        bytes32 keyOfId = rule.IdToKey(s.anyId);
        _callFrom(s.caller, data);
        assert(rule.requestId() >= count);
        assert(_any(s.anyId >= count, rule.IdToKey(s.anyId) == keyOfId));
        Request memory afterCall = _get(s.from, s.to, s.value);
        assert(_wellFormed(afterCall, s.from, s.to, s.value));
        assert(_any(r.key == bytes32(0), _all(afterCall.key == r.key, afterCall.id == r.id)));
    }

    struct ApproveBatch {
        Two e;
        uint256 partialA;
        uint256 partialB;
        bool isApprovedA;
        bool isApprovedB;
    }

    /// @dev `approveTransferRequestBatch` has too many paths for one proof: one case per kind of decision, total or
    /// partial, on each element
    function _dataOfApproveBatch(ApproveBatch memory b, bool isPartialA, bool isPartialB)
        internal
        view
        returns (bytes memory)
    {
        vm.assume(_all(b.partialA != 0, b.partialB != 0));
        return abi.encodeCall(
            rule.approveTransferRequestBatch,
            (
                _elements(b.e),
                _pair(isPartialA ? b.partialA : 0, isPartialB ? b.partialB : 0),
                _pair(b.isApprovedA, b.isApprovedB)
            )
        );
    }

    function check_anyCall_keepsWellFormed_approveBatch_total(
        OPTION memory o,
        uint256 time,
        Step memory s,
        ApproveBatch memory b
    ) public {
        _keepsWellFormed(o, time, s, _dataOfApproveBatch(b, false, false));
    }

    function check_anyCall_keepsWellFormed_approveBatch_totalThenPartial(
        OPTION memory o,
        uint256 time,
        Step memory s,
        ApproveBatch memory b
    ) public {
        _keepsWellFormed(o, time, s, _dataOfApproveBatch(b, false, true));
    }

    function check_anyCall_keepsWellFormed_approveBatch_partialThenTotal(
        OPTION memory o,
        uint256 time,
        Step memory s,
        ApproveBatch memory b
    ) public {
        _keepsWellFormed(o, time, s, _dataOfApproveBatch(b, true, false));
    }

    function check_anyCall_keepsWellFormed_approveBatch_partial(
        OPTION memory o,
        uint256 time,
        Step memory s,
        ApproveBatch memory b
    ) public {
        _keepsWellFormed(o, time, s, _dataOfApproveBatch(b, true, true));
    }

    function check_anyCall_keepsWellFormed_approveBatchWithId(OPTION memory o, uint256 time, Step memory s) public {
        _keepsWellFormed(o, time, s, _dataOf(PART.APPROVE_BATCH_WITH_ID));
    }

    function check_anyCall_keepsWellFormed_createApprovedBatch(OPTION memory o, uint256 time, Step memory s) public {
        _keepsWellFormed(o, time, s, _dataOf(PART.CREATE_APPROVED_BATCH));
    }

    function check_anyCall_keepsWellFormed_createLockedBatch(OPTION memory o, uint256 time, Step memory s) public {
        _keepsWellFormed(o, time, s, _dataOf(PART.CREATE_LOCKED_BATCH));
    }

    function check_anyCall_keepsWellFormed_otherBatch(OPTION memory o, uint256 time, Step memory s) public {
        _keepsWellFormed(o, time, s, _dataOf(PART.OTHER_BATCH));
    }

    function check_anyCall_keepsWellFormed_single(OPTION memory o, uint256 time, Step memory s) public {
        _keepsWellFormed(o, time, s, _dataOf(PART.SINGLE));
    }

    /// @dev Without the operator role, the holder and the bound contracts, nobody can change a request
    function check_anyCall_strangerChangesNoRequest(
        OPTION memory o,
        uint256 time,
        address caller,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, true, false, time);
        vm.assume(caller != FORWARDER && caller != from);
        vm.assume(!_isOperator(caller) && !_specExecutor(caller));
        Request memory r = _getWellFormed(from, to, value);
        _anyCall(caller);
        assert(_same(r, _get(from, to, value)));
    }

    /**
     * @dev The holder can only create a request or cancel it. They can not change a locked approval before its
     * deadline, nor a refused request, and never obtain an approval, except with an automatic approval without delay.
     */
    function check_anyCall_holderNeverApproves(OPTION memory o, uint256 time, address from, address to, uint256 value)
        public
    {
        _anyState(o, true, false, time);
        vm.assume(from != FORWARDER && !_isOperator(from) && !_specExecutor(from));
        Request memory r = _getWellFormed(from, to, value);
        _anyCall(from);
        Request memory afterCall = _get(from, to, value);
        assert(_any(_same(r, afterCall), _specHolderChange(r, afterCall, o)));
    }

    /// @dev What the holder can do with a request: create it again, or cancel it
    function _specHolderChange(Request memory r, Request memory a, OPTION memory o) internal view returns (bool) {
        bool noDelay = _all(o.automaticApproval.isActivate, o.automaticApproval.timeLimitBeforeAutomaticApproval == 0);
        return _all(
            _all(r.status != STATUS.DENIED, !_specLocked(r)),
            _any(!_specApproved(a, o), noDelay),
            _any(a.status == STATUS.NONE, _all(a.status == STATUS.WAIT, a.askTime == block.timestamp, a.maxTime == 0))
        );
    }

    /// @dev The forwarder acts with the rights of the account it announces, not with its own or those of another one
    function check_anyCall_forwarderHasNoRight(
        OPTION memory o,
        uint256 time,
        address sender,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, true, false, time);
        vm.assume(!_isOperator(sender));
        vm.assume(!_specExecutor(FORWARDER));
        Request memory r = _getWellFormed(from, to, value);
        bytes memory data = abi.encodePacked(svm.createCalldata(_contractName()), sender);
        vm.prank(FORWARDER);
        address(rule).call(data);
        Request memory afterCall = _get(from, to, value);
        assert(_any(_same(r, afterCall), _all(sender == from, _specHolderChange(r, afterCall, o))));
    }

    /// @dev Only the manager changes the token and the RuleEngine which can use the approvals
    function check_anyCall_onlyManagerChangesBindings(OPTION memory o, uint256 time, address caller, address account)
        public
    {
        _anyState(o, true, false, time);
        vm.assume(caller != FORWARDER);
        vm.assume(!_isBindingManager(caller));
        address engine = rule.ruleEngine();
        address tokenBound = rule.getTokenBound();
        bool bound = rule.isTokenBound(account);
        _anyCall(caller);
        assert(rule.ruleEngine() == engine);
        assert(rule.getTokenBound() == tokenBound);
        assert(rule.isTokenBound(account) == bound);
    }

    /// @dev The bound token or RuleEngine can only use an open request, never create, approve or reopen one, unless
    /// it is also the holder
    function check_anyCall_executorOnlyExecutes(
        OPTION memory o,
        uint256 time,
        address caller,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, true, false, time);
        vm.assume(caller != FORWARDER && !_isOperator(caller));
        Request memory r = _getWellFormed(from, to, value);
        _anyCall(caller);
        Request memory afterCall = _get(from, to, value);
        bool executed = _all(_specExecutor(caller), _specOpen(r), afterCall.status == STATUS.EXECUTED);
        bool byHolder = _all(caller == from, _specHolderChange(r, afterCall, o));
        assert(_any(_same(r, afterCall), executed, byHolder));
    }

    /// @dev Only the operator changes the options and the whitelist
    function check_anyCall_onlyOperatorChangesOptions(OPTION memory o, uint256 time, address caller) public {
        _anyState(o, true, false, time);
        vm.assume(caller != FORWARDER && !_isOperator(caller));
        _anyCall(caller);
        (
            ISSUANCE memory issuance,
            TIME_LIMIT memory timeLimit,
            AUTOMATIC_APPROVAL memory approval,
            AUTOMATIC_TRANSFER memory transfer
        ) = rule.options();
        assert(issuance.authorizedMintWithoutApproval == o.issuance.authorizedMintWithoutApproval);
        assert(issuance.authorizedBurnWithoutApproval == o.issuance.authorizedBurnWithoutApproval);
        assert(timeLimit.timeLimitToApprove == o.timeLimit.timeLimitToApprove);
        assert(timeLimit.timeLimitToTransfer == o.timeLimit.timeLimitToTransfer);
        assert(approval.isActivate == o.automaticApproval.isActivate);
        assert(approval.timeLimitBeforeAutomaticApproval == o.automaticApproval.timeLimitBeforeAutomaticApproval);
        assert(transfer.isActivate == o.automaticTransfer.isActivate);
        assert(address(transfer.cmtat) == address(0));
        assert(address(rule.whitelistConditionalTransfer()) == address(whitelist));
    }

    /*//////////////////////////////////////////////////////////////
                        3. EXACT RESULT OF EACH FUNCTION
    //////////////////////////////////////////////////////////////*/
    function check_createTransferRequest(OPTION memory o, uint256 time, address from, address to, uint256 value)
        public
    {
        _anyState(o, true, false, time);
        vm.assume(from != FORWARDER);
        uint256 count = rule.requestId();
        Request memory r = _getWellFormed(from, to, value);
        vm.prank(from);
        (bool success,) = address(rule).call(abi.encodeCall(rule.createTransferRequest, (to, value)));
        assert(success == (_all(value != 0, r.status != STATUS.DENIED, !_specLocked(r))));
        if (success) {
            _assertRequest(_get(from, to, value), STATUS.WAIT, uint64(block.timestamp), 0);
            _assertId(r, _get(from, to, value), count);
            assert(rule.requestId() == _next(r, count));
        }
    }

    function check_cancelTransferRequest(
        OPTION memory o,
        uint256 time,
        address caller,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, true, false, time);
        vm.assume(caller != FORWARDER);
        Request memory r = _getWellFormed(from, to, value);
        vm.assume(r.key != bytes32(0));
        vm.prank(caller);
        (bool success,) = address(rule).call(abi.encodeCall(rule.cancelTransferRequest, (r.id)));
        assert(success == (_all(caller == from, _specOpen(r), !_specLocked(r))));
        if (success) {
            _assertRequest(_get(from, to, value), STATUS.NONE, r.askTime, r.maxTime);
        }
    }

    /// @dev Total approval or refusal, by key or by id
    function check_approveTransferRequest(
        OPTION memory o,
        uint256 time,
        address from,
        address to,
        uint256 value,
        bool isApproved,
        bool withId
    ) public {
        _anyState(o, true, false, time);
        Request memory r = _getWellFormed(from, to, value);
        vm.assume(!withId || r.key != bytes32(0));
        bytes memory data = withId
            ? abi.encodeCall(rule.approveTransferRequestWithId, (r.id, isApproved))
            : abi.encodeCall(rule.approveTransferRequest, (TransferRequestKeyElement(from, to, value), 0, isApproved));
        vm.prank(ADMIN);
        (bool success,) = address(rule).call(data);
        bool automatic = _specAutomatic(r, o);
        if (isApproved) {
            uint256 age = block.timestamp - r.askTime;
            assert(success == (_all(r.status == STATUS.WAIT, age <= o.timeLimit.timeLimitToApprove)));
            if (success) {
                uint64 deadline = automatic ? type(uint64).max : _specDeadline(o);
                _assertRequest(_get(from, to, value), STATUS.APPROVED, r.askTime, deadline);
            }
        } else {
            assert(success == (_all(r.status == STATUS.WAIT, !automatic)));
            if (success) {
                _assertRequest(_get(from, to, value), STATUS.DENIED, r.askTime, r.maxTime);
            }
        }
    }

    /// @dev Partial approval: the initial request is refused and the smaller one approved, or nothing changes
    function check_approvePartially(
        OPTION memory o,
        uint256 time,
        address from,
        address to,
        uint256 value,
        uint256 partialValue,
        bool isApproved
    ) public {
        _anyState(o, true, false, time);
        vm.assume(partialValue != 0 && partialValue != value);
        Request memory r = _getWellFormed(from, to, value);
        Request memory p = _getWellFormed(from, to, partialValue);
        vm.prank(ADMIN);
        (bool success,) = address(rule)
            .call(
                abi.encodeCall(
                    rule.approveTransferRequest, (TransferRequestKeyElement(from, to, value), partialValue, isApproved)
                )
            );
        assert(success == _all(partialValue < value, isApproved, _specPartial(r, p, o)));
        Request memory rAfter = _get(from, to, value);
        Request memory pAfter = _get(from, to, partialValue);
        if (success) {
            _assertRequest(rAfter, STATUS.DENIED, r.askTime, r.maxTime);
            uint64 deadline = _specAutomatic(p, o) ? type(uint64).max : _specDeadline(o);
            _assertRequest(pAfter, STATUS.APPROVED, p.askTime, deadline);
        } else {
            assert(_all(_same(r, rAfter), _same(p, pAfter)));
        }
    }

    function check_createTransferRequestWithApproval(
        OPTION memory o,
        uint256 time,
        address from,
        address to,
        uint256 value
    ) public {
        _anyState(o, true, false, time);
        uint256 count = rule.requestId();
        Request memory r = _getWellFormed(from, to, value);
        vm.prank(ADMIN);
        (bool success,) = address(rule)
            .call(abi.encodeCall(rule.createTransferRequestWithApproval, (TransferRequestKeyElement(from, to, value))));
        assert(success == (_all(value != 0, !_specLocked(r))));
        if (success) {
            uint64 deadline = _specAutomatic(r, o) ? type(uint64).max : _specDeadline(o);
            _assertRequest(_get(from, to, value), STATUS.APPROVED, r.askTime, deadline);
            _assertId(r, _get(from, to, value), count);
            assert(rule.requestId() == _next(r, count));
        }
    }

    function check_createTransferRequestWithLockedApproval(
        OPTION memory o,
        uint256 time,
        address from,
        address to,
        uint256 value,
        uint64 deadline
    ) public {
        _anyState(o, true, false, time);
        uint256 count = rule.requestId();
        Request memory r = _getWellFormed(from, to, value);
        vm.prank(ADMIN);
        (bool success,) = address(rule)
            .call(
                abi.encodeCall(
                    rule.createTransferRequestWithLockedApproval, (TransferRequestKeyElement(from, to, value), deadline)
                )
            );
        assert(success == (_all(value != 0, deadline >= block.timestamp, deadline != type(uint64).max)));
        if (success) {
            _assertRequest(_get(from, to, value), STATUS.LOCKED, r.askTime, deadline);
            _assertId(r, _get(from, to, value), count);
            assert(rule.requestId() == _next(r, count));
        }
    }

    function check_changeLockDeadline(
        OPTION memory o,
        uint256 time,
        address from,
        address to,
        uint256 value,
        uint64 deadline
    ) public {
        _anyState(o, true, false, time);
        Request memory r = _getWellFormed(from, to, value);
        vm.assume(r.key != bytes32(0));
        vm.prank(ADMIN);
        (bool success,) = address(rule).call(abi.encodeCall(rule.changeLockDeadline, (r.id, deadline)));
        assert(success == (_all(r.status == STATUS.LOCKED, deadline >= block.timestamp, deadline != type(uint64).max)));
        if (success) {
            _assertRequest(_get(from, to, value), STATUS.LOCKED, r.askTime, deadline);
        }
    }

    function check_resetRequestStatus(OPTION memory o, uint256 time, address from, address to, uint256 value) public {
        _anyState(o, true, false, time);
        Request memory r = _getWellFormed(from, to, value);
        vm.assume(r.key != bytes32(0));
        vm.prank(ADMIN);
        (bool success,) = address(rule).call(abi.encodeCall(rule.resetRequestStatus, (r.id)));
        assert(success);
        _assertRequest(_get(from, to, value), STATUS.NONE, r.askTime, r.maxTime);
    }

    /// @dev A decision on a request does not change another one
    function check_operator_changesOnlyTheRequest(
        OPTION memory o,
        uint256 time,
        uint8 action,
        TransferRequestKeyElement memory target,
        TransferRequestKeyElement memory other,
        uint256 partialValue,
        bool isApproved,
        uint64 deadline
    ) public {
        _anyState(o, true, false, time);
        vm.assume(_any(target.from != other.from, target.to != other.to, target.value != other.value));
        vm.assume(_any(target.from != other.from, target.to != other.to, partialValue != other.value));
        Request memory t = _getWellFormed(target.from, target.to, target.value);
        Request memory r = _getWellFormed(other.from, other.to, other.value);
        bytes memory data;
        if (action == 0) {
            data = abi.encodeCall(rule.approveTransferRequest, (target, partialValue, isApproved));
        } else if (action == 1) {
            data = abi.encodeCall(rule.createTransferRequestWithApproval, (target));
        } else if (action == 2) {
            data = abi.encodeCall(rule.createTransferRequestWithLockedApproval, (target, deadline));
        } else {
            vm.assume(t.key != bytes32(0));
            if (action == 3) {
                data = abi.encodeCall(rule.approveTransferRequestWithId, (t.id, isApproved));
            } else if (action == 4) {
                data = abi.encodeCall(rule.changeLockDeadline, (t.id, deadline));
            } else {
                data = abi.encodeCall(rule.resetRequestStatus, (t.id));
            }
        }
        vm.prank(ADMIN);
        (bool success,) = address(rule).call(data);
        vm.assume(success);
        assert(_same(r, _get(other.from, other.to, other.value)));
    }

    /// @dev A partial amount equal to the requested one: refused then approved again, so `timeLimitToApprove` does not apply
    function check_approvePartially_sameValue(
        OPTION memory o,
        uint256 time,
        address from,
        address to,
        uint256 value,
        bool isApproved
    ) public {
        _anyState(o, true, false, time);
        vm.assume(value != 0);
        Request memory r = _getWellFormed(from, to, value);
        vm.prank(ADMIN);
        (bool success,) = address(rule)
            .call(
                abi.encodeCall(
                    rule.approveTransferRequest, (TransferRequestKeyElement(from, to, value), value, isApproved)
                )
            );
        assert(success == _all(isApproved, r.status == STATUS.WAIT, !_specAutomatic(r, o)));
        if (success) {
            _assertRequest(_get(from, to, value), STATUS.APPROVED, r.askTime, _specDeadline(o));
        }
    }

    /// @dev An id which has not been given yet is refused by each function which takes an id
    function check_unknownId_reverts(OPTION memory o, uint256 time, uint8 action, uint256 id, bool b, uint64 deadline)
        public
    {
        _anyState(o, true, false, time);
        vm.assume(id >= rule.requestId());
        bytes memory data;
        if (action == 0) {
            data = abi.encodeCall(rule.approveTransferRequestWithId, (id, b));
        } else if (action == 1) {
            data = abi.encodeCall(rule.resetRequestStatus, (id));
        } else if (action == 2) {
            data = abi.encodeCall(rule.changeLockDeadline, (id, deadline));
        } else {
            data = abi.encodeCall(rule.cancelTransferRequest, (id));
        }
        vm.prank(ADMIN);
        (bool success,) = address(rule).call(data);
        assert(!success);
    }

    /// @dev A transfer, or an action of the holder, does not change another request
    function check_transferAndHolder_changeOnlyTheRequest(
        OPTION memory o,
        uint256 time,
        uint8 action,
        address executor,
        TransferRequestKeyElement memory target,
        TransferRequestKeyElement memory other
    ) public {
        _anyState(o, true, false, time);
        vm.assume(_any(target.from != other.from, target.to != other.to, target.value != other.value));
        vm.assume(target.from != FORWARDER);
        Request memory t = _getWellFormed(target.from, target.to, target.value);
        Request memory r = _getWellFormed(other.from, other.to, other.value);
        bool success;
        if (action < 4) {
            vm.prank(executor);
            success = _callHook(action, executor, target.from, target.to, target.value);
        } else {
            bytes memory data = action == 4
                ? abi.encodeCall(rule.createTransferRequest, (target.to, target.value))
                : abi.encodeCall(rule.cancelTransferRequest, (t.id));
            vm.assume(_any(action == 4, t.key != bytes32(0)));
            vm.prank(target.from);
            (success,) = address(rule).call(data);
        }
        vm.assume(success);
        assert(_same(r, _get(other.from, other.to, other.value)));
    }

    /*//////////////////////////////////////////////////////////////
                        4. BATCH FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    // Two elements, on two different requests: the batch passes if and only if both elements are valid, and each
    // request has then the result of the simple function

    /// @dev For the batches of approvals: without automatic approval or transfer, which are proved for one request.
    /// All their combinations on two requests would be too many paths.
    function _simpleOptions(OPTION memory o) internal pure {
        o.automaticApproval.isActivate = false;
        o.automaticTransfer.isActivate = false;
    }

    struct Two {
        TransferRequestKeyElement a;
        TransferRequestKeyElement b;
    }

    function _twoRequests(Two memory e) internal view returns (Request memory a, Request memory b) {
        vm.assume(_any(e.a.from != e.b.from, e.a.to != e.b.to, e.a.value != e.b.value));
        a = _getWellFormed(e.a.from, e.a.to, e.a.value);
        b = _getWellFormed(e.b.from, e.b.to, e.b.value);
    }

    function _elements(Two memory e) internal pure returns (TransferRequestKeyElement[] memory list) {
        list = new TransferRequestKeyElement[](2);
        (list[0], list[1]) = (e.a, e.b);
    }

    function _pair(uint256 a, uint256 b) internal pure returns (uint256[] memory list) {
        list = new uint256[](2);
        (list[0], list[1]) = (a, b);
    }

    function _pair(bool a, bool b) internal pure returns (bool[] memory list) {
        list = new bool[](2);
        (list[0], list[1]) = (a, b);
    }

    function _callFrom(address caller, bytes memory data) internal returns (bool success) {
        vm.prank(caller);
        (success,) = address(rule).call(data);
    }

    function _after(TransferRequestKeyElement memory e) internal view returns (Request memory) {
        return _get(e.from, e.to, e.value);
    }

    /// @dev Both requests have their id, and the counter counts the new ones
    function _assertTwoIds(Two memory e, Request memory a, Request memory b, uint256 count) internal view {
        _assertId(a, _after(e.a), count);
        _assertId(b, _after(e.b), _next(a, count));
        assert(rule.requestId() == _next(b, _next(a, count)));
    }

    function _specDecision(Request memory r, OPTION memory o, bool isApproved) internal view returns (bool) {
        uint256 age = block.timestamp - r.askTime;
        return _all(
            r.status == STATUS.WAIT,
            _any(!isApproved, age <= o.timeLimit.timeLimitToApprove),
            _any(isApproved, !_specAutomatic(r, o))
        );
    }

    function _assertDecision(Request memory r, Request memory a, OPTION memory o, bool isApproved) internal view {
        if (isApproved) {
            _assertRequest(a, STATUS.APPROVED, r.askTime, _specAutomatic(r, o) ? type(uint64).max : _specDeadline(o));
        } else {
            _assertRequest(a, STATUS.DENIED, r.askTime, r.maxTime);
        }
    }

    function check_batch_approveWithId(OPTION memory o, uint256 time, Two memory e, bool isApprovedA, bool isApprovedB)
        public
    {
        _simpleOptions(o);
        _anyState(o, false, false, time);
        (Request memory a, Request memory b) = _twoRequests(e);
        vm.assume(_all(a.key != bytes32(0), b.key != bytes32(0)));
        bool success = _callFrom(
            ADMIN,
            abi.encodeCall(rule.approveTransferRequestBatchWithId, (_pair(a.id, b.id), _pair(isApprovedA, isApprovedB)))
        );
        assert(success == _all(_specDecision(a, o, isApprovedA), _specDecision(b, o, isApprovedB)));
        if (success) {
            _assertDecision(a, _after(e.a), o, isApprovedA);
            _assertDecision(b, _after(e.b), o, isApprovedB);
        }
    }

    /// @dev Total decision on the first request, partial approval of the second one
    function check_batch_approve(OPTION memory o, uint256 time, Two memory e, bool isApprovedA, uint256 partialValue)
        public
    {
        _simpleOptions(o);
        _anyState(o, false, false, time);
        vm.assume(_all(partialValue != 0, partialValue < e.b.value));
        vm.assume(_any(e.a.from != e.b.from, e.a.to != e.b.to, e.a.value != partialValue));
        (Request memory a, Request memory b) = _twoRequests(e);
        Request memory p = _getWellFormed(e.b.from, e.b.to, partialValue);
        bool success = _callFrom(
            ADMIN,
            abi.encodeCall(
                rule.approveTransferRequestBatch, (_elements(e), _pair(0, partialValue), _pair(isApprovedA, true))
            )
        );
        assert(success == _all(_specDecision(a, o, isApprovedA), _specPartial(b, p, o)));
        if (success) {
            _assertDecision(a, _after(e.a), o, isApprovedA);
            _assertRequest(_after(e.b), STATUS.DENIED, b.askTime, b.maxTime);
            assert(_get(e.b.from, e.b.to, partialValue).status == STATUS.APPROVED);
        }
    }

    function check_batch_createWithApproval(OPTION memory o, uint256 time, Two memory e) public {
        _simpleOptions(o);
        _anyState(o, false, false, time);
        (Request memory a, Request memory b) = _twoRequests(e);
        uint256 count = rule.requestId();
        vm.assume(count < type(uint256).max - 1);
        bool success = _callFrom(ADMIN, abi.encodeCall(rule.createTransferRequestWithApprovalBatch, (_elements(e))));
        assert(success == _all(e.a.value != 0, e.b.value != 0, !_specLocked(a), !_specLocked(b)));
        if (success) {
            _assertDecision(a, _after(e.a), o, true);
            _assertDecision(b, _after(e.b), o, true);
            _assertTwoIds(e, a, b, count);
        }
    }

    function check_batch_createWithLockedApproval(OPTION memory o, uint256 time, Two memory e, uint64 deadline) public {
        _anyState(o, false, false, time);
        (Request memory a, Request memory b) = _twoRequests(e);
        uint256 count = rule.requestId();
        vm.assume(count < type(uint256).max - 1);
        bool success = _callFrom(
            ADMIN, abi.encodeCall(rule.createTransferRequestWithLockedApprovalBatch, (_elements(e), deadline))
        );
        bool validDeadline = _all(deadline >= block.timestamp, deadline != type(uint64).max);
        assert(success == _all(e.a.value != 0, e.b.value != 0, validDeadline));
        if (success) {
            _assertRequest(_after(e.a), STATUS.LOCKED, a.askTime, deadline);
            _assertRequest(_after(e.b), STATUS.LOCKED, b.askTime, deadline);
            _assertTwoIds(e, a, b, count);
        }
    }

    function check_batch_reset(OPTION memory o, uint256 time, Two memory e) public {
        _anyState(o, false, false, time);
        (Request memory a, Request memory b) = _twoRequests(e);
        vm.assume(_all(a.key != bytes32(0), b.key != bytes32(0)));
        assert(_callFrom(ADMIN, abi.encodeCall(rule.resetRequestStatusBatch, (_pair(a.id, b.id)))));
        _assertRequest(_after(e.a), STATUS.NONE, a.askTime, a.maxTime);
        _assertRequest(_after(e.b), STATUS.NONE, b.askTime, b.maxTime);
    }

    function check_batch_create(OPTION memory o, uint256 time, Two memory e) public {
        _anyState(o, false, false, time);
        vm.assume(_all(e.a.from == e.b.from, e.a.from != FORWARDER));
        (Request memory a, Request memory b) = _twoRequests(e);
        uint256 count = rule.requestId();
        vm.assume(count < type(uint256).max - 1);
        address[] memory tos = new address[](2);
        (tos[0], tos[1]) = (e.a.to, e.b.to);
        bool success =
            _callFrom(e.a.from, abi.encodeCall(rule.createTransferRequestBatch, (tos, _pair(e.a.value, e.b.value))));
        bool validA = _all(e.a.value != 0, a.status != STATUS.DENIED, !_specLocked(a));
        assert(success == _all(validA, e.b.value != 0, b.status != STATUS.DENIED, !_specLocked(b)));
        if (success) {
            _assertRequest(_after(e.a), STATUS.WAIT, uint64(block.timestamp), 0);
            _assertRequest(_after(e.b), STATUS.WAIT, uint64(block.timestamp), 0);
            _assertTwoIds(e, a, b, count);
        }
    }

    function check_batch_cancel(OPTION memory o, uint256 time, address caller, Two memory e) public {
        _anyState(o, false, false, time);
        vm.assume(caller != FORWARDER);
        (Request memory a, Request memory b) = _twoRequests(e);
        vm.assume(_all(a.key != bytes32(0), b.key != bytes32(0)));
        bool success = _callFrom(caller, abi.encodeCall(rule.cancelTransferRequestBatch, (_pair(a.id, b.id))));
        bool validA = _all(caller == e.a.from, _specOpen(a), !_specLocked(a));
        assert(success == _all(validA, caller == e.b.from, _specOpen(b), !_specLocked(b)));
        if (success) {
            _assertRequest(_after(e.a), STATUS.NONE, a.askTime, a.maxTime);
            _assertRequest(_after(e.b), STATUS.NONE, b.askTime, b.maxTime);
        }
    }

    /// @dev The same request twice: a second decision or cancellation is refused, a second creation adds no request
    function check_batch_sameRequestTwice(
        OPTION memory o,
        uint256 time,
        uint8 action,
        TransferRequestKeyElement memory e,
        bool first,
        bool second
    ) public {
        _anyState(o, false, false, time);
        vm.assume(e.from != FORWARDER);
        Request memory r = _getWellFormed(e.from, e.to, e.value);
        uint256 count = rule.requestId();
        if (action == 0) {
            vm.assume(r.key != bytes32(0));
            bytes memory data =
                abi.encodeCall(rule.approveTransferRequestBatchWithId, (_pair(r.id, r.id), _pair(first, second)));
            assert(!_callFrom(ADMIN, data));
        } else if (action == 1) {
            vm.assume(r.key != bytes32(0));
            assert(!_callFrom(e.from, abi.encodeCall(rule.cancelTransferRequestBatch, (_pair(r.id, r.id)))));
        } else {
            bytes memory data = abi.encodeCall(rule.createTransferRequestWithApprovalBatch, (_elements(Two(e, e))));
            assert(_callFrom(ADMIN, data) == _all(e.value != 0, !_specLocked(r)));
            assert(rule.requestId() == (_all(e.value != 0, !_specLocked(r)) ? _next(r, count) : count));
        }
    }

    /// @dev An empty batch, or arrays with different lengths, are refused
    function check_batch_wrongLength(OPTION memory o, uint256 time, uint8 action, uint256 x, address to) public {
        _anyState(o, false, false, time);
        uint256[] memory none = new uint256[](0);
        uint256[] memory one = new uint256[](1);
        one[0] = x;
        address[] memory tos = new address[](1);
        tos[0] = to;
        TransferRequestKeyElement[] memory noElement = new TransferRequestKeyElement[](0);
        bytes memory data;
        if (action == 0) {
            data = abi.encodeCall(rule.approveTransferRequestBatchWithId, (none, new bool[](0)));
        } else if (action == 1) {
            data = abi.encodeCall(rule.approveTransferRequestBatchWithId, (one, new bool[](2)));
        } else if (action == 2) {
            data = abi.encodeCall(rule.approveTransferRequestBatch, (noElement, none, new bool[](0)));
        } else if (action == 3) {
            data = abi.encodeCall(
                rule.approveTransferRequestBatch, (new TransferRequestKeyElement[](1), none, new bool[](1))
            );
        } else if (action == 4) {
            data = abi.encodeCall(
                rule.approveTransferRequestBatch, (new TransferRequestKeyElement[](1), one, new bool[](2))
            );
        } else if (action == 5) {
            data = abi.encodeCall(rule.createTransferRequestWithApprovalBatch, (noElement));
        } else if (action == 6) {
            data = abi.encodeCall(rule.createTransferRequestWithLockedApprovalBatch, (noElement, uint64(time)));
        } else if (action == 7) {
            data = abi.encodeCall(rule.resetRequestStatusBatch, (none));
        } else if (action == 8) {
            data = abi.encodeCall(rule.createTransferRequestBatch, (new address[](0), none));
        } else if (action == 9) {
            data = abi.encodeCall(rule.createTransferRequestBatch, (tos, _pair(x, x)));
        } else {
            data = abi.encodeCall(rule.cancelTransferRequestBatch, (none));
        }
        assert(!_callFrom(ADMIN, data));
    }

    /*//////////////////////////////////////////////////////////////
                        5. AUTOMATIC TRANSFER
    //////////////////////////////////////////////////////////////*/
    struct Balances {
        uint256 from;
        uint256 to;
    }

    function _balances(address from, address to) internal view returns (Balances memory) {
        return Balances(token.balanceOf(from), token.balanceOf(to));
    }

    /**
     * @dev The tokens move if and only if the option is active, the operation is not a burn, and the allowance and the
     * balance are sufficient. The approval is then used. If the token does not call the rule, the approval reverts.
     */
    function _checkAutomaticTransfer(OPTION memory o, uint256 time, address from, address to, uint256 value, bool moves)
        internal
    {
        // Its effect on the deadline is proved without automatic transfer
        o.automaticApproval.isActivate = false;
        _anyState(o, false, true, time);
        Request memory r = _getWellFormed(from, to, value);
        vm.assume(from != to && r.key != bytes32(0));
        vm.assume(token.reentry() == 0);
        Balances memory b = _balances(from, to);
        bool possible = _all(
            o.automaticTransfer.isActivate,
            to != address(0),
            token.allowance(from, address(rule)) >= value,
            b.from >= value
        );
        vm.assume(possible == moves);
        bool tokenPasses = _all(token.callsRule(), _specExecutor(address(token)), b.to <= type(uint256).max - value);
        vm.prank(ADMIN);
        (bool success,) = address(rule).call(abi.encodeCall(rule.approveTransferRequestWithId, (r.id, true)));
        assert(success == _all(_specDecision(r, o, true), _any(!moves, tokenPasses)));
        if (success) {
            Request memory afterCall = _get(from, to, value);
            Balances memory a = _balances(from, to);
            assert(_wellFormed(afterCall, from, to, value));
            if (moves) {
                _assertRequest(afterCall, STATUS.EXECUTED, 0, 0);
                assert(_all(a.from == b.from - value, a.to == b.to + value));
            } else {
                _assertDecision(r, afterCall, o, true);
                assert(_all(a.from == b.from, a.to == b.to));
            }
        }
    }

    function check_automaticTransfer_moves(OPTION memory o, uint256 time, address from, address to, uint256 value)
        public
    {
        _checkAutomaticTransfer(o, time, from, to, value, true);
    }

    function check_automaticTransfer_doesNotMove(OPTION memory o, uint256 time, address from, address to, uint256 value)
        public
    {
        _checkAutomaticTransfer(o, time, from, to, value, false);
    }

    /// @dev The holder can create or cancel the request during the transfer: the approval is used once, or all reverts
    function check_automaticTransfer_reentrancy(OPTION memory o, uint256 time, address from, address to, uint256 value)
        public
    {
        o.automaticApproval.isActivate = false;
        // Otherwise there is no transfer
        o.automaticTransfer.isActivate = true;
        _anyState(o, false, true, time);
        Request memory r = _getWellFormed(from, to, value);
        vm.assume(from != to && r.key != bytes32(0) && from != FORWARDER);
        vm.assume(token.reentry() != 0);
        vm.assume(token.reentryId() == r.id);
        Balances memory b = _balances(from, to);
        vm.prank(ADMIN);
        (bool success,) = address(rule).call(abi.encodeCall(rule.approveTransferRequestWithId, (r.id, true)));
        vm.assume(success);
        Request memory afterCall = _get(from, to, value);
        Balances memory a = _balances(from, to);
        bool notMoved = _all(afterCall.status == STATUS.APPROVED, a.from == b.from, a.to == b.to);
        bool movedOnce = _all(
            _all(afterCall.status == STATUS.EXECUTED, b.from >= value), a.from == b.from - value, a.to == b.to + value
        );
        assert(_any(notMoved, movedOnce));
    }
}

contract RuleConditionalTransferHalmosAccessControl is RuleConditionalTransferHalmos {
    bytes32 internal constant MANAGER_ROLE = keccak256("COMPLIANCE_MANAGER_ROLE");
    bytes32 internal constant OPERATOR_ROLE = keccak256("RULE_CONDITIONAL_TRANSFER_OPERATOR_ROLE");

    function _deploy(OPTION memory options_, address engine) internal override returns (RuleConditionalTransferBase) {
        return new RuleConditionalTransfer(ADMIN, FORWARDER, IRuleEngine(engine), options_);
    }

    function _contractName() internal pure override returns (string memory) {
        return "RuleConditionalTransfer";
    }

    function _isOperator(address account) internal view override returns (bool) {
        return RuleConditionalTransfer(address(rule)).hasRole(OPERATOR_ROLE, account);
    }

    function _isBindingManager(address account) internal view override returns (bool) {
        return RuleConditionalTransfer(address(rule)).hasRole(MANAGER_ROLE, account);
    }

    /// @dev Without the admin role, nobody can give a role
    function check_anyCall_onlyAdminGivesRoles_batch(
        OPTION memory o,
        uint256 time,
        address caller,
        address account,
        uint8 part
    ) public {
        vm.assume(part < uint8(PART.SINGLE));
        _onlyAdminGivesRoles(o, time, caller, account, PART(part));
    }

    function check_anyCall_onlyAdminGivesRoles_single(OPTION memory o, uint256 time, address caller, address account)
        public
    {
        _onlyAdminGivesRoles(o, time, caller, account, PART.SINGLE);
    }

    function _onlyAdminGivesRoles(OPTION memory o, uint256 time, address caller, address account, PART part) internal {
        _anyState(o, true, false, time);
        RuleConditionalTransfer r = RuleConditionalTransfer(address(rule));
        // Default value, which stays the same: see the assertions
        vm.assume(r.getRoleAdmin(OPERATOR_ROLE) == bytes32(0) && r.getRoleAdmin(MANAGER_ROLE) == bytes32(0));
        vm.assume(r.getRoleAdmin(bytes32(0)) == bytes32(0));
        vm.assume(caller != FORWARDER && !r.hasRole(bytes32(0), caller));
        bool operator = r.hasRole(OPERATOR_ROLE, account);
        bool admin = r.hasRole(bytes32(0), account);
        bool manager = r.hasRole(MANAGER_ROLE, account);
        _callFrom(caller, _dataOf(part));
        assert(manager || !r.hasRole(MANAGER_ROLE, account));
        assert(r.getRoleAdmin(OPERATOR_ROLE) == bytes32(0));
        assert(r.getRoleAdmin(MANAGER_ROLE) == bytes32(0));
        assert(r.getRoleAdmin(bytes32(0)) == bytes32(0));
        assert(operator || !r.hasRole(OPERATOR_ROLE, account));
        assert(admin || !r.hasRole(bytes32(0), account));
    }
}

contract RuleConditionalTransferHalmosOwnable2Step is RuleConditionalTransferHalmos {
    function _deploy(OPTION memory options_, address engine) internal override returns (RuleConditionalTransferBase) {
        return new RuleConditionalTransferOwnable2Step(ADMIN, FORWARDER, IRuleEngine(engine), options_);
    }

    function _contractName() internal pure override returns (string memory) {
        return "RuleConditionalTransferOwnable2Step";
    }

    function _isOperator(address account) internal view override returns (bool) {
        return RuleConditionalTransferOwnable2Step(address(rule)).owner() == account;
    }

    function _isBindingManager(address account) internal view override returns (bool) {
        return _isOperator(account);
    }

    /// @dev Without a call from the owner, the owner changes only if the account they have chosen accepts
    function check_anyCall_onlyChosenOwner(OPTION memory o, uint256 time, address chosen, address caller) public {
        _anyState(o, true, false, time);
        RuleConditionalTransferOwnable2Step r = RuleConditionalTransferOwnable2Step(address(rule));
        vm.prank(ADMIN);
        r.transferOwnership(chosen);
        vm.assume(caller != FORWARDER && caller != ADMIN);
        _anyCall(caller);
        assert(r.owner() == ADMIN || (r.owner() == caller && caller == chosen));
        assert(r.pendingOwner() == chosen || r.owner() == caller);
    }

    function check_chosenOwnerAccepts(OPTION memory o, uint256 time, address chosen) public {
        _anyState(o, true, false, time);
        RuleConditionalTransferOwnable2Step r = RuleConditionalTransferOwnable2Step(address(rule));
        vm.prank(ADMIN);
        r.transferOwnership(chosen);
        vm.prank(chosen);
        (bool success,) = address(r).call(abi.encodeCall(r.acceptOwnership, ()));
        assert(success);
        assert(r.owner() == chosen);
        assert(r.pendingOwner() == address(0));
    }
}
