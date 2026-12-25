# ERC-8378: Parametric Token

- **Spec**: [ERC-8378 (ethereum/ERCs PR #1937)](https://github.com/ethereum/ERCs/pull/1937)
- **Pinned spec revision**: [`K2eno/ERCs@6ebc8550`](https://github.com/K2eno/ERCs/blob/6ebc8550b43e6f23e2afa94fbabe8652e0f9c48d/ERCS/erc-8378.md) (`6ebc8550b43e6f23e2afa94fbabe8652e0f9c48d`)
- **Status**: Draft
- **Authors**: Alexander Zvezdin (@k2eno)
- **Discussion**: [ethereum-magicians.org/t/29385](https://ethereum-magicians.org/t/erc-8378-parametric-token/29385)

## Interfaces

| File | Role | ERC-165 id |
|------|------|------------|
| `IERC8378.sol` | Core ERC-20 extension: mutable/immutable `uint64` parameters, `Normal`/`Super` sub-accounts, sub-account allowances (`oneOff`, `committedUntil`), deterministic transfer mutations, and query functions. | `0xa13884f3` |
| `IERC8378NonZeroSum.sol` | Optional Non-Zero-Sum (NZS) extension where recipient `creditAmount` may differ from `debitAmount` (and can be negative). Emits `ParametricTransferNzs` alongside ERC-20 `Transfer(..., debitAmount)` for full on-chain/off-chain accounting. | `0x0795b8bb` |
| `IERC8378Permissions.sol` | Optional inbound parameter permissions (`permitForSub`, `permissionOf`, `allPermissionsOf`) bounding incoming mutable parameters per sub-account, with optional `soft` owner exemption. | `0x46818847` |

InterfaceIds are frozen; regenerate if any function signature changes.

## What it defines

ERC-8378 attaches account-specific `uint64` parameters to fungible ERC-20 balances so distinct economic or SLA terms can share one token contract without splitting liquidity:

- **Immutable parameters** must match when merging into a non-empty account (mismatches revert).
- **Mutable parameters** update on mint/transfer via pure deterministic functions of inputs and existing state (such as weighted averages).
- **Sub-accounts** partition a `Super` account (`subId = 0..n-1`) so one address can isolate conflicting parameter variants while preserving standard ERC-20 compatibility.

**Important ERC-20 compatibility boundary (`Super` accounts):** For a `Super` account, `balanceOf(account)` returns the **aggregate balance across all sub-accounts**, whereas ordinary ERC-20 `transfer` and `transferFrom` operate strictly on **sub-account `0`** (and `allowance` returns `total`, while `transferFrom` spends only from the general allowance `total - sub`). Escrow contracts and wallets should check `isSuperAccount(account)` and `parametricBalanceOf(account, 0)` rather than assuming aggregate `balanceOf` is transferable via plain ERC-20 calls.

Every parameter transition, allowance update, and permission check is deterministic and derivable from public on-chain storage, call inputs, and emitted events (`ParametricTransfer`, `ParametricTransferNzs`, `AccountConvertedToSuper`, `SubAccountCreated`, `ApprovalForSub`, `PermissionForSub`).

## Experimental integration context (non-normative)

In [`trustless-ai/verifiable-execution-claim-authorization` PR #17](https://github.com/trustless-ai/verifiable-execution-claim-authorization/pull/17) (an **experimental research draft** marked `ITERATE / Production HOLD`, not an audited or production deployment), ERC-8378 was tested locally with **ERC-8183** escrow and off-chain **RVR/VECA** verification (`EvidenceGateV2`):

- **Parameters-binding V1 prototype (tested with `Prediction`)**: token parameters (`prediction`, `round`) and amount are included in the verifier-signed `Confirmation` and checked against live token state before escrow release.
- **Parameters-agnostic follow-up (proposed direction for `Agentic`)**: execution proofs attest to observed metrics while a versioned, policy-bound settlement formula computes payout vs. refund from the token's SLA parameters.

## Reference implementations

- [`K2eno/parametric-token@5267387`](https://github.com/K2eno/parametric-token/tree/5267387) — un-audited reference implementations (`Tenure`, `Prediction`, `Bundle`, `Agentic`) built on shared base contracts (`BaseRouter` implementing `ERC-165` `0x01ffc9a7` with positive and negative detection tests), plus the Trusty Wallet Pod recovery example (`test/trusty-pod-migration/`). Kept outside `agent-ercs` per repository code classification until an audited base implementation is warranted.

## Tests

    forge test --match-path "test/settlement/ERC8378/*"

**Test scope and limits:** `test/settlement/ERC8378/InterfaceIds.t.sol` verifies only Solidity compilation (`^0.8.20` under `solc 0.8.25`) and the frozen ERC-165 interface IDs above. It does **not** exercise behavioral conformance, transfers, sub-accounts, allowances, or ERC-165 `supportsInterface` checks — those behavioral tests (145 tests, including positive and negative ERC-165 detection) live in the upstream reference repo [`K2eno/parametric-token`](https://github.com/K2eno/parametric-token).

The ERC text is canonical; this directory mirrors the interfaces at `K2eno/ERCs@6ebc8550` (PR #1937).
