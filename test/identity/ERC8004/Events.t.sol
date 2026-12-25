// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import {IIdentityRegistry} from "../../../contracts/identity/ERC8004/IIdentityRegistry.sol";
import {IReputationRegistry} from "../../../contracts/identity/ERC8004/IReputationRegistry.sol";

/// @dev Emits the ERC-8004 events by their qualified names from the interfaces, so the
///      test checks the declarations in the interface files. The mocks do not inherit
///      the interfaces, which keeps them small.
contract EventsMockIdentityRegistry {
    function setAgentURI(uint256 agentId, string calldata agentURI) external {
        emit IIdentityRegistry.URIUpdated(agentId, agentURI, msg.sender);
    }
}

contract EventsMockReputationRegistry {
    function appendResponse(
        uint256 agentId,
        address clientAddress,
        uint64 feedbackIndex,
        string calldata responseURI,
        bytes32 responseHash
    ) external {
        emit IReputationRegistry.ResponseAppended(
            agentId, clientAddress, feedbackIndex, msg.sender, responseURI, responseHash
        );
    }
}

/// @notice Checks the topic layout of the ERC-8004 events against the merged ERC text:
///         URIUpdated(uint256 indexed agentId, string newURI, address indexed updatedBy) and
///         ResponseAppended(..., address indexed responder, ...).
contract Erc8004EventsTest is Test {
    EventsMockIdentityRegistry internal identity;
    EventsMockReputationRegistry internal reputation;
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    function setUp() public {
        identity = new EventsMockIdentityRegistry();
        reputation = new EventsMockReputationRegistry();
    }

    function test_URIUpdated_topicsAndData() public {
        vm.recordLogs();
        vm.prank(alice);
        identity.setAgentURI(7, "ipfs://new");

        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        assertEq(logs[0].emitter, address(identity));
        assertEq(logs[0].topics.length, 3, "agentId and updatedBy must both be indexed");
        assertEq(logs[0].topics[0], keccak256("URIUpdated(uint256,string,address)"));
        assertEq(logs[0].topics[1], bytes32(uint256(7)));
        assertEq(logs[0].topics[2], bytes32(uint256(uint160(alice))));
        assertEq(abi.decode(logs[0].data, (string)), "ipfs://new");
    }

    function test_ResponseAppended_topicsAndData() public {
        bytes32 responseHash = keccak256("response");
        vm.recordLogs();
        vm.prank(alice);
        reputation.appendResponse(7, bob, 1, "ipfs://resp", responseHash);

        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        assertEq(logs[0].emitter, address(reputation));
        assertEq(logs[0].topics.length, 4, "agentId, clientAddress and responder must all be indexed");
        assertEq(logs[0].topics[0], keccak256("ResponseAppended(uint256,address,uint64,address,string,bytes32)"));
        assertEq(logs[0].topics[1], bytes32(uint256(7)));
        assertEq(logs[0].topics[2], bytes32(uint256(uint160(bob))));
        assertEq(logs[0].topics[3], bytes32(uint256(uint160(alice))));
        (uint64 idx, string memory uri, bytes32 hash_) = abi.decode(logs[0].data, (uint64, string, bytes32));
        assertEq(idx, 1);
        assertEq(uri, "ipfs://resp");
        assertEq(hash_, responseHash);
    }
}
