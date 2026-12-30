// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ERC2771Forwarder} from "@openzeppelin/contracts/metatx/ERC2771Forwarder.sol";
import "../HelperContract.sol";

/**
 * @title Gasless requests with the ERC-2771 forwarder of OpenZeppelin
 */
contract RuleConditionalTransferMetaTxTest is Test, HelperContract {
    ERC2771Forwarder forwarder;
    address holder;
    uint256 holderKey;

    function setUp() public {
        (holder, holderKey) = makeAddrAndKey("holder");
        forwarder = new ERC2771Forwarder("Forwarder");
        ruleConditionalTransfer = new RuleConditionalTransfer(
            DEFAULT_ADMIN_ADDRESS, address(forwarder), IRuleEngine(address(0xE1)), _defaultOptions()
        );
    }

    function _sign(bytes memory data) internal view returns (ERC2771Forwarder.ForwardRequestData memory request) {
        request = ERC2771Forwarder.ForwardRequestData({
            from: holder,
            to: address(ruleConditionalTransfer),
            value: 0,
            gas: 500_000,
            deadline: uint48(block.timestamp + 1),
            data: data,
            signature: ""
        });
        (, string memory name, string memory version, uint256 chainId, address verifying,,) = forwarder.eip712Domain();
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifying
            )
        );
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256(
                    "ForwardRequest(address from,address to,uint256 value,uint256 gas,uint256 nonce,uint48 deadline,bytes data)"
                ),
                request.from,
                request.to,
                request.value,
                request.gas,
                forwarder.nonces(holder),
                request.deadline,
                keccak256(data)
            )
        );
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(holderKey, keccak256(abi.encodePacked("\x19\x01", domain, structHash)));
        request.signature = abi.encodePacked(r, s, v);
    }

    function testHolderCanRequestAndCancelWithoutGas() public {
        ERC2771Forwarder.ForwardRequestData memory request =
            _sign(abi.encodeCall(ruleConditionalTransfer.createTransferRequest, (ADDRESS2, 10)));
        vm.prank(ADDRESS3);
        forwarder.execute(request);
        TransferRequest memory r = ruleConditionalTransfer.getRequestTrade(holder, ADDRESS2, 10);
        assertEq(uint256(r.status), uint256(STATUS.WAIT));
        assertEq(r.keyElement.from, holder);

        request = _sign(abi.encodeCall(ruleConditionalTransfer.cancelTransferRequest, (0)));
        vm.prank(ADDRESS3);
        forwarder.execute(request);
        assertEq(uint256(ruleConditionalTransfer.getRequestTrade(holder, ADDRESS2, 10).status), uint256(STATUS.NONE));
    }

    function testAnotherForwarderIsNotTrusted() public {
        vm.prank(ATTACKER);
        (bool ok,) = address(ruleConditionalTransfer)
            .call(
                abi.encodePacked(abi.encodeCall(ruleConditionalTransfer.createTransferRequest, (ADDRESS2, 10)), holder)
            );
        // The appended address is ignored: the request belongs to the caller
        assertTrue(ok);
        assertEq(uint256(ruleConditionalTransfer.getRequestTrade(holder, ADDRESS2, 10).status), 0);
        assertEq(uint256(ruleConditionalTransfer.getRequestTrade(ATTACKER, ADDRESS2, 10).status), uint256(STATUS.WAIT));
    }
}
