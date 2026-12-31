// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.0;

/// @notice Plain counter target used to show what a forged proof can do.
contract Counter {
    uint256 public count;

    function increment() external {
        count += 1;
    }
}
