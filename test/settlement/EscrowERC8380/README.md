# ERC-8380 escrow tests

These 15 tests exercise the ERC-8380 reference contracts, namely CoupledCredentialGuard, DomainRegistry, CapabilityCommitment and IUnclonableCredential, against a small escrow sample. They cover issuance, nullifier burns coupled to execution, verdict revisions and digests, expiry boundaries, challenge windows, conflicted records, refunds, forged proofs with a permissive verifier, open domain registration, and attacker revocation of a trusted domain. ERC-8380 is still an open draft.

The contracts in `reference/` are unchanged copies from ethereum/ERCs#1953 at `c8e94e6b` (CC0).

`mocks/MiniEscrow.sol` is a small sample escrow written for these tests. It is not the reference implementation of the escrow composition profile. Its `setVerdict` stores a verdict directly and skips the signature, policy hash, revision and conflict checks that section 2 of the profile requires. `mocks/MockVerifier.sol` accepts or rejects every proof based on a boolean flag, so NO real proof is checked. `mocks/Counter.sol` and `mocks/IERC20Min.sol` are minimal test helpers.

MiniEscrow keeps plain `release` open on purpose only so `test_oldDigestReverts_plainCapabilitySpendsNewRevision` can show what goes wrong without digest binding. MiniEscrow does not conform to the profile on that point.

Run from the repository root:

```
forge test --match-path 'test/settlement/EscrowERC8380/*' -vv
```
