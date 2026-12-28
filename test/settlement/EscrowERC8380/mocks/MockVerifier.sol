// SPDX-License-Identifier: CC0-1.0
// For tests only, no real proof is verified.
pragma solidity ^0.8.0;

import {IVerifier} from "../reference/IVerifier.sol";

/// @notice Mock IVerifier. The returned bool is settable, so tests can model a valid
///         proof system (true) or a rejecting one (false). Setting it to true for
///         every input models a broken proof system.
contract MockVerifier is IVerifier {
    bool public result;

    function setResult(bool r) external {
        result = r;
    }

    function verify(bytes calldata, bytes32[] calldata) external view override returns (bool valid) {
        return result;
    }
}
