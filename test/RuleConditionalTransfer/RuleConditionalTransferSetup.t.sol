// SPDX-License-Identifier: MPL-2.0
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ICMTATConstructor} from "CMTAT/deployment/CMTATStandardStandalone.sol";
import {IERC1643CMTAT} from "CMTAT/interfaces/tokenization/draft-IERC1643CMTAT.sol";
import {TokenBindingModuleInvariantStorage} from "RuleEngine/modules/library/TokenBindingModuleInvariantStorage.sol";
import "../HelperContract.sol";

/**
 * @title Setups described in the documentation, with the rule or the RuleEngine given to the constructor of the token
 */
contract RuleConditionalTransferSetup is Test, HelperContract {
    uint256 constant VALUE = 10;

    function setUp() public {
        ruleConditionalTransfer = new RuleConditionalTransfer(
            DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS, IRuleEngine(ZERO_ADDRESS), _defaultOptions()
        );
    }

    function _deployToken(address engine) internal {
        CMTAT_CONTRACT = new CMTATStandardStandalone(
            ZERO_ADDRESS,
            DEFAULT_ADMIN_ADDRESS,
            ICMTATConstructor.ERC20Attributes("CMTA Token", "CMTAT", 0),
            ICMTATConstructor.ExtraInformationAttributes(
                "CMTAT_ISIN", IERC1643CMTAT.DocumentInfo("Terms", "https://cmta.ch", bytes32(0)), "CMTAT_info"
            ),
            ICMTATConstructor.Engine(IRuleEngine(engine))
        );
    }

    function _expectUnauthorizedExecutor(address caller) internal {
        vm.expectRevert(abi.encodeWithSelector(RuleConditionalTransfer_TransferExecutorUnauthorized.selector, caller));
    }

    /// @dev Once bound, the first mint needs the option or a request
    function _checkFirstMint() internal {
        assertEq(CMTAT_CONTRACT.detectTransferRestriction(ADDRESS1, ADDRESS2, 1), 46);
        vm.expectRevert(
            abi.encodeWithSelector(
                RuleConditionalTransfer_InvalidTransfer.selector,
                address(ruleConditionalTransfer),
                ZERO_ADDRESS,
                ADDRESS1,
                VALUE,
                46
            )
        );
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        ruleConditionalTransfer.setIssuanceOptions(
            ISSUANCE({authorizedMintWithoutApproval: true, authorizedBurnWithoutApproval: false})
        );
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        assertEq(CMTAT_CONTRACT.balanceOf(ADDRESS1), VALUE);
    }

    function testRuleGivenToTheTokenConstructor() public {
        _deployToken(address(ruleConditionalTransfer));
        assertEq(CMTAT_CONTRACT.detectTransferRestriction(ADDRESS1, ADDRESS2, 1), 85);
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        _expectUnauthorizedExecutor(address(CMTAT_CONTRACT));
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);

        ruleConditionalTransfer.bindToken(address(CMTAT_CONTRACT));
        assertTrue(ruleConditionalTransfer.isTransferExecutor(address(CMTAT_CONTRACT)));
        _checkFirstMint();
        vm.stopPrank();
    }

    function testRuleEngineGivenToTheTokenConstructor() public {
        ruleEngineMock = new RuleEngine(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS);
        _deployToken(address(ruleEngineMock));
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleEngineMock.addRule(ruleConditionalTransfer);

        // The engine rejects the token
        vm.expectRevert(TokenBindingModuleInvariantStorage.TokenBinding_UnauthorizedCaller.selector);
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        ruleEngineMock.bindToken(address(CMTAT_CONTRACT));

        // The rule rejects the engine
        _expectUnauthorizedExecutor(address(ruleEngineMock));
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        ruleConditionalTransfer.bindRuleEngine(address(ruleEngineMock));
        assertTrue(ruleConditionalTransfer.isTransferExecutor(address(ruleEngineMock)));
        _checkFirstMint();
        vm.stopPrank();
    }

    /// @dev Binding the token instead of the engine is not visible in the views, as documented
    function testAWrongBindingIsNotVisibleInTheViews() public {
        ruleEngineMock = new RuleEngine(DEFAULT_ADMIN_ADDRESS, ZERO_ADDRESS);
        _deployToken(address(ruleEngineMock));
        vm.startPrank(DEFAULT_ADMIN_ADDRESS);
        ruleEngineMock.addRule(ruleConditionalTransfer);
        ruleEngineMock.bindToken(address(CMTAT_CONTRACT));
        ruleConditionalTransfer.bindToken(address(CMTAT_CONTRACT));
        ruleConditionalTransfer.setIssuanceOptions(ISSUANCE(true, true));
        assertTrue(CMTAT_CONTRACT.canTransfer(ZERO_ADDRESS, ADDRESS1, VALUE));
        _expectUnauthorizedExecutor(address(ruleEngineMock));
        CMTAT_CONTRACT.mint(ADDRESS1, VALUE);
        vm.stopPrank();
    }

    /// @dev The holder can request a burn, but only the operator can create a mint request
    function testHolderCanRequestABurn() public {
        vm.prank(ADDRESS1);
        ruleConditionalTransfer.createTransferRequest(ZERO_ADDRESS, VALUE);
        assertEq(
            uint256(ruleConditionalTransfer.getRequestTrade(ADDRESS1, ZERO_ADDRESS, VALUE).status), uint256(STATUS.WAIT)
        );
    }

    function testDocumentedInterfaceIds() public view {
        bytes4[6] memory ids = [
            bytes4(0xb1a69752),
            bytes4(0x2497d6cb),
            bytes4(0x20c49ce7),
            bytes4(0x78a8de7d),
            bytes4(0x3144991c),
            bytes4(0x7157797f)
        ];
        for (uint256 i = 0; i < ids.length; ++i) {
            assertTrue(ruleConditionalTransfer.supportsInterface(ids[i]));
        }
    }
}
