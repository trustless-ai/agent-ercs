// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IClaimType} from "../../interfaces/IClaimType.sol";

/// @title IWyriweAttestation — Input Provenance for AI Inference (L3)
/// @notice Triple-hash construction binding what a user submitted (`rawInputHash`) to
///         what the model actually received (`inputHash`) via a publicly verifiable
///         sanitization pipeline (`sanitizationPipelineHash`).
/// @dev    Part of ERC-8299 (WYRIWE). EIP-712 typed struct with domain
///         `{name: "WyriweAttestation", version: "1", chainId: <chain of registry>,
///         verifyingContract: registry}`. Field ordering is normative: reordering
///         changes the EIP-712 typeHash.
///         claimType = Attestation (see IClaimType). proofSystem() = "attestation/wyriwe".
interface IWyriweAttestation is IClaimType {
    /// @notice EIP-712 typed structured data for a single WYRIWE-compliant execution.
    /// @dev Type string (normative field order):
    ///      WyriweAttestation(bytes32 agentId,address registry,bytes32 modelHash,
    ///      bytes32 rawInputHash,bytes32 sanitizationPipelineHash,bytes32 inputHash,
    ///      bytes32 outputHash,bytes32 commitmentHash,uint256 timestamp)
    ///      typeHash = 0x465936ddc3693f48ac8b4c7b3e097d2b4be6011f2dac0be649291fd9a6c418a0
    struct WyriweAttestation {
        bytes32 agentId;                  // ERC-8004 agent identity anchor; MAY be zero where ERC-8004 is not implemented
        address registry;                 // ERC-8004 identity registry address
        bytes32 modelHash;                // commitment to the model that ran
        bytes32 rawInputHash;             // keccak256(raw_user_input)
        bytes32 sanitizationPipelineHash; // keccak256(utf8(sanitization_spec_uri) || rawInputHash);
                                           // identity case: sanitization_spec_uri = IDENTITY_SENTINEL_CID
        bytes32 inputHash;                // keccak256(sanitized_input); equals rawInputHash under the identity transform
        bytes32 outputHash;               // keccak256(model_output)
        // keccak256(abi.encode(agentId, modelHash, inputHash, outputHash, timestamp)).
        // Lets a verifier holding only these five values check them against the signed record.
        bytes32 commitmentHash;
        uint256 timestamp;                // Unix seconds at which the attestation was signed
    }

    /// @notice Verify a WYRIWE attestation's EIP-712 signature against the known attestor.
    /// @dev Full conformance also requires checks 3 and 4 of the spec's Verification
    ///      Procedure (rawInputHash and the sanitization pipeline) whenever the raw input
    ///      is available. Those need the raw input, so they are off-chain or gateway
    ///      responsibilities. Check 2 (commitmentHash) depends only on the struct.
    /// @param attestation The WyriweAttestation struct.
    /// @param signature   65-byte (r, s, v) ECDSA signature over the EIP-712 digest.
    /// @return valid True if the signature recovers to the known attestor address.
    function verify(WyriweAttestation calldata attestation, bytes calldata signature)
        external
        view
        returns (bool valid);

    /// @notice Human-readable proof-system identifier for the IProofVerifier path.
    /// @return Always "attestation/wyriwe" for conforming implementations.
    function proofSystem() external view returns (string memory);
}
