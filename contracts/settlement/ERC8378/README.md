# ERC-8378: Parametric Token

- **Spec**: [ERC-8378 (ethereum/ERCs PR #1937)](https://github.com/ethereum/ERCs/pull/1937)
- **Status**: Draft
- **Authors**: Alexander Zvezdin (@k2eno)
- **Discussion**: [ethereum-magicians.org/t/29385](https://ethereum-magicians.org/t/erc-8378-parametric-token/29385)

## Interfaces

| File | Role | ERC-165 id |
|------|------|------------|
| `IERC8378.sol` | Core ERC-20 extension: mutable/immutable `uint64` parameters, `Normal`/`Super` sub-accounts, sub-account allowances (`oneOff`, `committedUntil`), deterministic transfer mutations, and query functions. | `0xa13884f3` |
| `IERC8378Permissions.sol` | Optional inbound parameter permissions (`permitForSub`, `permissionOf`, `allPermissionsOf`) bounding incoming mutable parameters per sub-account, with optional `soft` owner exemption. | `0x46818847` |

InterfaceIds are frozen; regenerate if any function signature changes. (`IERC8378NonZeroSum` from PR #1937 is omitted from this initial interface package.)

## What it defines

ERC-8378 attaches account-specific `uint64` parameters to fungible ERC-20 balances so distinct economic or SLA terms can share one token contract without splitting liquidity:

- **Immutable parameters** must match when merging into a non-empty account (mismatches revert).
- **Mutable parameters** update on mint/transfer via pure deterministic functions of inputs and existing state (such as weighted averages).
- **Sub-accounts** partition a `Super` account (`subId = 0..n-1`) so one address can isolate conflicting parameter variants while preserving standard ERC-20 compatibility.

Every parameter transition, allowance update, and permission check is deterministic and derivable from public on-chain storage, call inputs, and emitted events (`ParametricTransfer`, `AccountConvertedToSuper`, `SubAccountCreated`, `ApprovalForSub`, `PermissionForSub`).

## Settlement stack context

In [`trustless-ai/verifiable-execution-claim-authorization` PR #17](https://github.com/trustless-ai/verifiable-execution-claim-authorization/pull/17), ERC-8378 was integrated with **ERC-8183** escrow and off-chain **RVR/VECA** verification (`EvidenceGateV2`):

- **Parameters-binding V1 (tested with `Prediction`)**: token parameters (`prediction`, `round`) and amount are included in the verifier-signed `Confirmation` and checked against live token state before escrow release.
- **Parameters-agnostic follow-up (target for `Agentic`)**: execution proofs attest to observed metrics while a versioned, policy-bound settlement formula computes payout vs. refund from the token's SLA parameters.

## Reference implementations

- [`K2eno/parametric-token`](https://github.com/K2eno/parametric-token) — un-audited reference implementations (`Tenure`, `Prediction`, `Bundle`, `Agentic`) built on shared base contracts, plus the Trusty Wallet Pod recovery example (`test/trusty-pod-migration/`). Kept outside `agent-ercs` per repository code classification until an audited base implementation is warranted.

## Tests

    forge test --match-path "test/settlement/ERC8378/*"

The ERC text is canonical; this directory mirrors the interface in PR #1937.
