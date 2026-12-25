// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC8378} from "../../../contracts/settlement/ERC8378/IERC8378.sol";
import {IERC8378NonZeroSum} from "../../../contracts/settlement/ERC8378/IERC8378NonZeroSum.sol";
import {IERC8378Permissions} from "../../../contracts/settlement/ERC8378/IERC8378Permissions.sol";

/// @notice Pins the ERC-8378 ERC-165 identifiers and verifies clean compilation.
contract InterfaceIdsTest is Test {
    function test_ierc8378_interfaceId_frozen() public pure {
        assertEq(type(IERC8378).interfaceId, bytes4(0xa13884f3));
    }

    function test_ierc8378NonZeroSum_interfaceId_frozen() public pure {
        assertEq(type(IERC8378NonZeroSum).interfaceId, bytes4(0x0795b8bb));
    }

    function test_ierc8378Permissions_interfaceId_frozen() public pure {
        assertEq(type(IERC8378Permissions).interfaceId, bytes4(0x46818847));
    }
}
