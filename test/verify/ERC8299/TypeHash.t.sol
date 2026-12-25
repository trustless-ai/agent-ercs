// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import {IWyriweAttestation} from "../../../contracts/verify/ERC8299/IWyriweAttestation.sol";

/// @notice Pins the ERC-8299 (WYRIWE) EIP-712 type hashes, the commitmentHash
///         test vector, and the field order of the WyriweAttestation struct
///         against the merged ERC text. A missing, added or moved field fails
///         here before an integrator sees a signature mismatch.
contract WyriweTypeHashTest is Test {
    bytes32 internal constant WYRIWE_TYPEHASH =
        0x465936ddc3693f48ac8b4c7b3e097d2b4be6011f2dac0be649291fd9a6c418a0;
    bytes32 internal constant JUDGMENT_TYPEHASH =
        0x82a33faffb99579b0b5041135692ca8159d7d6e97bc261b68d9e858e7a6d4bbf;

    // Case 1 test vector from the ERC (identity transform, registry id 860).
    bytes32 internal constant AGENT_ID = 0x000000000000000000000000000000000000000000000000000000000000035c;
    bytes32 internal constant MODEL_HASH = 0x8209ab3880d92d34ec49492cc29881fc0f84320585c8ca989730764b5d5c9ce8;
    bytes32 internal constant RAW_INPUT_HASH = 0x49a368dd77974bb589199333d0ee5e6796c1ae449b13b5336bdb5a3606ac4772;
    bytes32 internal constant PIPELINE_HASH = 0x0bac6c485a2b53c833d464e1b41ff387363d1a529026984d7aff276cd1adec38;
    bytes32 internal constant OUTPUT_HASH = 0xb244ca6861bb4505ea20daa57aa4e8c20e9da91728f2874458b1eb979de693f3;
    bytes32 internal constant COMMITMENT_HASH = 0xea3f7e0187df96ebedda5760f1abc6cbe1d2ed58753a6a4ed8035d7458d0c437;
    uint256 internal constant TIMESTAMP = 1790000000;

    function test_wyriwe_typeString_hash() public pure {
        assertEq(
            keccak256(
                bytes(
                    "WyriweAttestation(bytes32 agentId,address registry,bytes32 modelHash,bytes32 rawInputHash,bytes32 sanitizationPipelineHash,bytes32 inputHash,bytes32 outputHash,bytes32 commitmentHash,uint256 timestamp)"
                )
            ),
            WYRIWE_TYPEHASH
        );
    }

    function test_judgment_typeString_hash() public pure {
        assertEq(
            keccak256(
                bytes(
                    "JudgmentExecutionAttestation(bytes32 agentId,address registry,bytes32 validatorId,bytes32 rawProposalHash,bytes32 verdictHash,bytes32 executedActionHash,uint256 verdictTimestamp,uint256 executedTimestamp,string recordPointer)"
                )
            ),
            JUDGMENT_TYPEHASH
        );
    }

    function test_commitmentHash_testVector() public pure {
        assertEq(
            keccak256(abi.encode(AGENT_ID, MODEL_HASH, RAW_INPUT_HASH, OUTPUT_HASH, TIMESTAMP)),
            COMMITMENT_HASH
        );
    }

    function _case1() internal pure returns (IWyriweAttestation.WyriweAttestation memory a) {
        a = IWyriweAttestation.WyriweAttestation({
            agentId: AGENT_ID,
            registry: address(0x8004),
            modelHash: MODEL_HASH,
            rawInputHash: RAW_INPUT_HASH,
            sanitizationPipelineHash: PIPELINE_HASH,
            inputHash: RAW_INPUT_HASH,
            outputHash: OUTPUT_HASH,
            commitmentHash: COMMITMENT_HASH,
            timestamp: TIMESTAMP
        });
    }

    /// @dev The struct must ABI-encode as nine static words in the normative order.
    function test_struct_encodesInNormativeOrder() public pure {
        IWyriweAttestation.WyriweAttestation memory a = _case1();
        bytes memory enc = abi.encode(a);
        assertEq(enc.length, 9 * 32);

        (
            bytes32 agentId,
            address registry,
            bytes32 modelHash,
            bytes32 rawInputHash,
            bytes32 pipelineHash,
            bytes32 inputHash,
            bytes32 outputHash,
            bytes32 commitmentHash,
            uint256 timestamp
        ) = abi.decode(enc, (bytes32, address, bytes32, bytes32, bytes32, bytes32, bytes32, bytes32, uint256));

        assertEq(agentId, AGENT_ID);
        assertEq(registry, address(0x8004));
        assertEq(modelHash, MODEL_HASH);
        assertEq(rawInputHash, RAW_INPUT_HASH);
        assertEq(pipelineHash, PIPELINE_HASH);
        assertEq(inputHash, RAW_INPUT_HASH);
        assertEq(outputHash, OUTPUT_HASH);
        assertEq(commitmentHash, COMMITMENT_HASH);
        assertEq(timestamp, TIMESTAMP);
    }
}
