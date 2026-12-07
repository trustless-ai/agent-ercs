// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.25;

import {Test} from "forge-std/Test.sol";
import {RunStatus} from "../../../contracts/execution/ERC8301/IAgentWorkflow.sol";

/// @notice result() returns RunStatus as a uint8 on the wire, so a reordered or
///         missing member changes what every client decodes without touching a
///         selector. Pins the order from the merged ERC-8301 Draft.
contract RunStatusTest is Test {
    function test_runStatus_order_matches_erc() public pure {
        assertEq(uint8(RunStatus.Pending), 0);
        assertEq(uint8(RunStatus.Success), 1);
        assertEq(uint8(RunStatus.Failed), 2);
        assertEq(uint8(RunStatus.NotFound), 3);
        assertEq(uint8(type(RunStatus).max), 3);
    }
}
