// SPDX-License-Identifier: MPL-2.0

pragma solidity ^0.8.27;

import {IERC3643Version} from "CMTAT/interfaces/tokenization/IERC3643Partial.sol";

/**
 * @title VersionModule
 * @notice Exposes the release version of the rule.
 */
abstract contract VersionModule is IERC3643Version {
    /**
     * @notice The version string returned by {version}.
     */
    string private constant VERSION = "0.2.0";

    /**
     * @inheritdoc IERC3643Version
     */
    function version() public view virtual override returns (string memory version_) {
        return VERSION;
    }
}
