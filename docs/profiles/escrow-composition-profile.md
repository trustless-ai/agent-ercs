# Working-Group Proposal (Draft v0.4.4): Third-Party Pre-Execution Composition Profile for Escrows

> **Status:** Draft v0.4.4 — WG feedback (`TMerlini`, `pipavlo82`, `babyblueviper1`, `JimmyShi22`, `Echo-Merlini`, `Chuggie T`) + independent adversarial review clarifications (`ITERATE / Production HOLD`) incorporated.
> **Target audience:** `trustless-ai` working group (`TMerlini`, `JimmyShi22`, `zexoverz`, `damonzwicker`, `babyblueviper1`, `pipavlo82`). *(Authors of ERC-8273 and ERC-8354 outside the WG may be pinged separately.)*
> **Scope:** A **composition profile over existing ERC drafts** (`ERC-8183`, `ERC-8299 §9`, `ERC-8274`, `ERC-8301`, `ERC-8273`, `ERC-8354`), grounded in one end-to-end escrow scenario. **Not a new ERC.**
> **Pinned ERC text (read-only check):** `ethereum/ERCs` master (`26d98cf60817`), queried 2026-12-08 — ERC-8183, ERC-8299 (`e216d508ae4c`, §9 SHA-256/JCS as on eips.ethereum.org), ERC-8274, ERC-8301, ERC-8273, ERC-8354. Older forum keccak256 variants of WYRIWE judgment hashes are **out of scope**.
> **Changes from v0.4.3:** added three-layer separation (Verification / Judgment / Execution, §2.3), terminal-verdict settlement boundary for ERC-8183 evaluators (§2.5), ERC-8183 enhancement framing and optional conjunctive ERC-8354 AND-gate variant (§4), and §4.2 clarifications (raw EIP-712 digest recovery vs EIP-191, verifier address change from §4.1, and link to CC0 Foundry replay). Zero changes to §4.1 or §4.2 hashes/digests/signatures.

> **Durable copy location:** `trustless-ai/agent-ercs` — `docs/profiles/escrow-composition-profile.md`  
> **WG thread:** Telegram *Escrow Composition Profile* (opened by @TMerlini for @Raulj1980)  
> **Status:** Discussion draft / composition profile — **not** a new ERC and **not** a production base implementation.

---

## 1. Why a Composition Profile Instead of a New ERC

When an organization supervises its own agent, an internal critic plus a local policy gateway is usually enough. External assurance is only needed when a **third party** (counterparty, escrow, insurer, marketplace, or auditor) must decide whether to release value based on a verification check it did not run itself.

Most of the required primitives already exist as ERC drafts:

| Existing ERC | Author(s) | What It Already Solves |
|---|---|---|
| **ERC-8299 §9** (WYRIWE, Judgment Composition) | TMerlini, TruthAnchor-AI, damonzwicker, JimmyShi22, babyblueviper1 | Separates `rawProposalHash`, `verdictHash` (`sha256(JCS(verdict_preimage))`), and `executedActionHash`. Distinguishes the **validator's verdict signature** from the **executing-side attestor's `JudgmentExecutionAttestation`**. States that a distinct validator key is not an independent validator. |
| **ERC-8274** (`IProofVerifier`) | JimmyShi22, damonzwicker, TMerlini, babyblueviper1 | Swappable proof-verification interface. `verify()` returns `true` for a valid proof and `false` for an invalid proof; if verification cannot be completed, it reverts. Content-agnostic: a validly signed rejection verifies as `true`, just like a validly signed approval. |
| **ERC-8301** (`IAgentWorkflow`) | JimmyShi22, zexoverz | Anchors multi-step agent tasks/replies. Scoping by `operationKey = keccak256(abi.encode(workflowRunId, replier, operationId))` is **RECOMMENDED** (an equivalent nested mapping is also conformant); first accepted submission binds the operation to a canonical `replyHash`. |
| **ERC-8273** (Attestation-Gated Agentic Actions) | Yunan Li, rickzha610, xrqin, eversmile12 | Atomic `attestAndCall`. Active authorization lives in EIP-1153 transient storage and is cleared at end of transaction; persistent records are audit-only. Non-zero `actionDigest` binds target, selector, args, and a nonce. |
| **ERC-8354** (Confidential Agent Policy Verdicts) | mzf11125, zexoverz, WeissCurry | Pre-execution allow/deny via ZK proof against a private policy (ERC-7812 root public). Binds agent, action commitment, executor, exclusive expiry, single-use nullifier (`consume`). **Enum note:** ERC-8354 uses `decision` 0 = DENY, 1 = ALLOW (no `UNCERTAIN`). The closest analogue is `policyKind` 3 (`COULD_NOT_EVALUATE`), not a third `decision` value. This profile's local enum is 0 = UNCERTAIN, 1 = ALLOW, 2 = DENY — **not 1:1**. |

*(Related WG context: ERC-8373 escrow-custody discussion — Pavlo's separation of **binding validity / current ownership / execution authorization** maps cleanly onto this profile's `actionId` / `expectedVerifier` / `actor`, though 8373 is about key custody, not verdict-gated release.)*

**What is still underspecified at the composition boundary:** how a relying contract combines these pieces into a **deterministic, replay-safe execution decision** for the **state it has stored**, when an external verifier signs `ALLOW`, `DENY`, or `UNCERTAIN` and may revise later.

**Explicit non-claim:** This profile does **not** claim that every signed `DENY` prevents payout, that address separation proves organizational independence, or that a binding hash proves sound judgment.

---

## 2. End-to-End Escrow Scenario

### 2.1 Setup (escrow-owned trust rules)

When creating payout `payoutId`, the escrow locks (immutable for that payout):
- `expectedVerifier` — verifier the escrow trusts (set by counterparty/escrow policy, never by the actor at execution time),
- `expectedPolicyHash` — policy/mandate commitment required for release,
- `actor` — account authorized to call `release`,
- `refundTo` and **`refundAfter`** — mandatory liveness path (`refundAfter > 0` and `refundAfter > block.timestamp` at creation),
- optionally `challengeWindow` — delay after accepting `ALLOW` before payout may run (§5). **Recommended default above a deployer- or factory-configured value threshold** (threshold denomination, numeric limit, and whether `challengeWindow == 0` is forbidden above it are owned by the deployer/factory policy, not fixed by this profile),
- payout parameters `(recipient, token, amount)`.

*(Out of scope for this profile: deposit/funding accounting, duplicate-funding protection, shared-balance isolation, and token-level ERC-20 transfer / fee-on-transfer / exact recipient-credit semantics are delegated to the underlying escrow and token contract implementation.)*

### 2.2 Action identity derived by the escrow (never trusted from caller input)

```solidity
actionId = keccak256(abi.encode(
    block.chainid,
    address(this),   // escrow contract
    payoutId,
    actor,
    recipient,
    token,
    amount
));
```

Including `actor` in `actionId` binds the verdict to the authorized actor; it does **not** authenticate the caller of `release` (§2.6).

### 2.3 Verdict signed by the verifier

```solidity
enum Verdict {
    UNCERTAIN, // 0: fail-closed default
    ALLOW,     // 1: explicit release approval
    DENY       // 2: explicit block
}

struct EscrowVerdict {
    bytes32 actionId;     // derived deterministically from the escrow payout
    bytes32 policyHash;   // policy or mandate evaluated
    bytes32 evidenceRoot; // commitment to the evidence set inspected (audit binding only)
    address verifier;     // must match expectedVerifier
    Verdict verdict;      // UNCERTAIN (0), ALLOW (1), or DENY (2)
    uint64  revision;     // monotonic revision per (actionId, verifier)
    uint64  issuedAt;     // off-chain claim; not used for on-chain ordering
    uint64  expiresAt;    // exclusive expiry vs block.timestamp
}
```

Require on acceptance: `issuedAt < expiresAt`. The escrow does **not** interpret `evidenceRoot` content; soundness of judgment remains empirical/off-chain.

**Layer separation (Verification vs. Judgment vs. Execution):**
- **Verification layer (`ERC-8274`):** verifies input authenticity, computational correctness, signatures, and proof/evidence validity. A **failed verification is a result about the evidence, not a `DENY` verdict** — it can inform judgment, but final `DENY` belongs solely to the judgment layer.
- **Judgment layer (open implementation):** evaluates verified evidence against policies and business rules to reach a decision — open to single-verifier signing, multi-party voting, commit-reveal, AI fallback, or dispute resolution. Any decision the evaluator can still revise before settlement is **provisional**, not final.
- **Execution & settlement layer (`ERC-8183` / escrow):** enforces deterministic fund movement and terminal settlement, with **`ERC-8301`** coordinating asynchronous agent/human workflows across layers.

### 2.4 Submission and acceptance of verdicts

- **Anyone may submit** a verdict signed by `expectedVerifier` (ECDSA over the EIP-712 digest in §4.1; implementations SHOULD use a standard low-`s` recover path, e.g. OpenZeppelin ECDSA). Accept only if the recovered signer is `expectedVerifier` and `policyHash == expectedPolicyHash`.
- **Expiry asymmetry and precedence (permission vs withdrawal of permission):**
  - **`ALLOW` with `expiresAt <= block.timestamp`:** reject **before** revision comparison (expiry-first precedence). An expired `ALLOW` MUST NOT displace a live stored permission and MUST NOT mark an equal-revision stored record `conflicted`. Expiry limits how long a **permission** lasts.
  - **`DENY` or `UNCERTAIN` at `r >= stored`:** accept even if `expiresAt` has passed (participating in equal-revision conflict marking at `r == stored`, and replacing/blocking at `r > stored`). A withdrawal of permission MUST NOT lapse by the clock alone. Otherwise a late higher `DENY` with a short expiry could arrive “expired,” leave the old `ALLOW` in force, and pay out — fail-open on the path the revision rule exists for.
- Store **one current record per `actionId`**: `(revision, verdict, expiresAt, evidenceRoot, verdictDigest, acceptedAt, conflicted)`.
- **First verdict & revision floor:** `revision` MUST be `>= 1` (`revision == 0` MUST be rejected, keeping `0` reserved for the uninitialized/empty state). When no record is stored yet (`EMPTY`), the first authentic submission that passes signer, policy, `revision >= 1`, `issuedAt < expiresAt`, and expiry-first (`ALLOW`) checks initializes the record with `acceptedAt = block.timestamp` and `conflicted = false`.
- **Identical content** (same revision) means equality of the full signed payload fields that affect authorization: `verdict`, `expiresAt`, `evidenceRoot`, and `issuedAt`. Same revision with any of those differing → `conflicted` (fail-closed; blocks release until a higher unambiguous revision clears it).
- Acceptance by revision `r` when a record is already stored (evaluated **after** `revision >= 1` and rejecting any expired `ALLOW`):
  1. `r` **lower** than stored: ignore.
  2. `r` **equal**: identical → no-op; different → mark `conflicted`.
  3. `r` **higher**: replace stored record, set `acceptedAt = block.timestamp`, and clear `conflicted` (including expired `DENY` / `UNCERTAIN`).
- A higher accepted revision of any kind supersedes a lower one (including `UNCERTAIN` over earlier `ALLOW` — fail-closed). A later unambiguous **non-expired** `ALLOW` at higher revision may lift a block from earlier `DENY` / `UNCERTAIN` / conflict. *(Explicit design choice.)*
- Once `consumed[actionId]` is `true` (after `release` or `refund`), **`submitVerdict` MUST revert**. No audit-only overwrite of the terminal path (audit consistency).

### 2.5 When a superseding verdict takes effect

**Base rule (affirmed):** `release` uses only the **latest accepted, non-expired (for ALLOW), non-conflicted** record the escrow has stored. Same property as deciding from the log rather than from off-chain intent.

This is **deterministic for stored state**. It is **not** a guarantee that every signed `DENY` stops funds. A `DENY` that never reaches the escrow before `release` (or is ordered after `release` in the same block / by the sequencer) cannot affect that payout. Ordering is transaction-index / MEV-sensitive, not only wall-clock.

**No path in this profile covers a verdict revised after payout.** `challengeWindow`, atomic ERC-8273 `attestAndCall`, and two-phase release only affect what can land **before** funds move.

**Terminal-verdict boundary (ERC-8183 evaluator option vs. direct revisable escrow):**
- **Terminal-verdict boundary (preferred when composing with ERC-8183):** In ERC-8183, `Completed` and `Rejected` are already irreversible terminal states (`reject` / `expire` is final). When this profile runs inside an ERC-8183 evaluator contract, `UNCERTAIN`, **provisional** revisions, conflict handling, appeals, and `challengeWindow` remain **internal to the judgment/evaluator layer** before calling `complete()` or `reject()`: a provisional `ALLOW` finalizes to `complete()` only after `challengeWindow` elapses; a `DENY` either finalizes immediately to `reject()` (strictest fail-closed) or remains provisional inside the evaluator until `expiredAt` if a policy allows explicit higher-revision re-authorization; if no final `ALLOW` lands before `expiredAt`, timeout triggers ERC-8183 `claimRefund()` **without implying a final `DENY`**. The settlement boundary itself stays purely terminal and deterministic.
- **Direct revisable-verdict escrow (§2.4–§2.5 above):** Lightweight fallback for standalone single-verifier escrows with no separate on-chain judgment contract, where `revision`, expiry asymmetry, conflict marking, and `challengeWindow` act directly on escrow storage.

**Evaluator timing at terminal settlement (ERC-8183):**  
For ERC-8183 composition, bind the payout to one chain, job contract, and `jobId` with this evaluator designated on the job, and bind actor, expected verifier, policy, payout terms, and `challengeWindow` as in §§2.1–2.4. For direct-profile timing equivalence, the job's fixed `expiredAt` is `refundAfter`, the client is `refundTo`, and any account can trigger `claimRefund(jobId)` at expiry. Every path that can invoke `complete(jobId, reason, optParams)` MUST verify in the settlement transaction that the job exists, is `Submitted`, names this evaluator, is unconsumed, is authorized by the locked actor, and has an unconflicted authenticated `ALLOW` under §2.4, and with `t = block.timestamp` MUST enforce all three bounds:

```text
t >= record.acceptedAt + challengeWindow
t <  record.expiresAt
t <  job.expiredAt
```

If `challengeWindow` ends at or after either upper bound, that revision has no settlement instant; a verdict's expiry does not move `job.expiredAt`. The evaluator MUST execute the core call atomically, guard against reentrant changes to the selected revision, revert its own settlement effects if the core call fails, and treat any terminal core state (including a direct third-party `claimRefund()`) as precluding further verdicts or settlement. At or after `job.expiredAt`, the evaluator MUST leave timeout finalization of a still-funded or submitted job to `claimRefund()` and MUST NOT forward `complete()` or `reject()`. If a policy instead uses immediate terminal `reject()` on `DENY`, declare that policy explicitly (a failed verification or timeout by itself supplies no final `DENY`).

### 2.6 `release(payoutId)` — Checks, Effects, Interactions

**Checks (in order):**
1. `consumed[actionId] == false`
2. `msg.sender == actor` (relayer path would need separate EIP-712 auth by `actor`, as ERC-8354 does for `executor`)
3. Stored record exists and is not `conflicted`
4. Stored `verdict == ALLOW` (`DENY` and `UNCERTAIN` never release — including when their `expiresAt` has passed; withdrawal of permission does not expire into a prior `ALLOW`)
5. `block.timestamp < stored expiresAt` **only when stored verdict is `ALLOW`** (permission expiry). If the stored record is `DENY` / `UNCERTAIN` / `conflicted`, release stays blocked regardless of `expiresAt`.
6. If `challengeWindow > 0`: `block.timestamp >= acceptedAt + challengeWindow`
7. `block.timestamp < refundAfter`

**Effects:**
8. Set `consumed[actionId] = true` (**after all checks, before external call**)

**Interactions:**
9. Transfer `amount` of `token` to `recipient` *(token return-value handling, SafeERC20 wrapping, and fee-on-transfer / exact recipient-credit guarantees are owned by the underlying escrow/token layer; if that layer reports a transfer failure, `release` MUST revert in full so `consumed[actionId]` remains `false` and no execution event is emitted)*
10. Emit an **unsigned escrow execution event** carrying event-native fields: `actionId`, `revision`, `verdictDigest` (EIP-712 digest that authorized release), and `executedActionHash`. *(Solidity cannot read its enclosing transaction hash or final log index during execution; auditors bind the event to `txHash` and `logIndex` from the enclosing transaction receipt metadata for ordering.)*

This execution event is **not** an ERC-8299 §9.5 `JudgmentExecutionAttestation` (that struct is EIP-712-signed by the executing-side attestor and carries a fixed field set). This profile’s record is an escrow-native audit log. Optional later composition may wrap the same hashes into a full §9.5 attestation; that is out of scope for v0.4.3.

### 2.7 Verifier liveness: mandatory timeout and refund

Boundary (exact, non-overlapping):
- `block.timestamp < refundAfter` → only `release` (subject to §2.6)
- `block.timestamp >= refundAfter` and `consumed[actionId] == false` → anyone may `refund(payoutId)` → set `consumed[actionId] = true`, transfer funds to `refundTo` *(if the underlying transfer fails, `refund` MUST revert in full so `consumed[actionId]` remains `false` and the refund remains retryable)*

If a stored `ALLOW` has `expiresAt > refundAfter`, it is useless after `refundAfter` (only refund remains). A `conflicted` record does **not** shorten `refundAfter` in this profile (fail-closed until timeout unless a higher clear revision arrives).

**Key compromise:** `expectedVerifier` is fixed per payout. A compromised key can forge `ALLOW` or grief with `DENY` until refund. Mitigation is off-chain process + optional `challengeWindow` + new `expectedVerifier` on future payouts (no on-chain rotation of the locked verifier for an open payout). Unexpected revision jumps SHOULD be monitored off-chain.

---

## 3. Explicit Trust and Security Boundaries

1. **Address separation ≠ organizational independence** — two keys only; trust policy is the escrow’s.
2. **Binding ≠ judgment quality** — `evidenceRoot` / `verdictHash` bind *what* was committed, not that it was judged soundly.
3. **Single-use is escrow path state** — persistent `consumed[actionId]`. ERC-8354 nullifier is analogous persistent state. ERC-8273 transient auth is **not** cross-tx single-use.
4. **Acceptance time is on-chain** — effect when the escrow stores the verdict, not when `issuedAt` claims it was signed.
5. **Audit ordering needs the execution event** — same-block timestamps are not enough; use revision, verdictDigest, tx/log index.
6. **EIP-712 domain version** — the signature domain (`name: "EscrowPreExecutionVerdict"`) is versioned **independently of prose draft revisions** and is pinned to **`version: "0.3"`** for this profile schema; it bumps only on breaking changes to the `EscrowVerdict` signing schema (which intentionally invalidates prior signatures).

---

## 4. Mapping to Existing ERCs

- **Relation to ERC-8183 (enhancement, not replacement):** ERC-8183 supplies the job escrow lifecycle (`Open` → `Funded` → `Submitted` → terminal `Completed` / `Rejected` / `Expired`) and settlement roles, where only the evaluator may call `complete()` or `reject()` and `reason` is an optional hash. ERC-8183 intentionally leaves unspecified what the evaluator checked or how a third party recomputes it. This profile fills that evaluator-side gap with explicit action, policy, evidence, and temporal bindings so an independent third party can recompute what authorized settlement, while **ERC-8301** can coordinate asynchronous agent/human workflows across the verification, judgment, and execution layers. *Timing note:* Implementations claiming the direct profile's time bounds MUST enforce §2.5's evaluator timing at the actual `complete()` call — the `AgenticCommerce.sol` example in the pinned ERC-8183 revision (`26d98cf60817`) checks `Submitted` and evaluator authority at completion and opens `claimRefund()` at `expiredAt`, so the evaluator supplies the exclusive `t < job.expiredAt` upper bound on completion.
- **Atomic path:** ERC-8273 `attestAndCall` can bundle attestation + execution in one tx when the verifier is attestor; escrow still needs persistent `consumed` for cross-tx single use.
- **Confidential policy path (ERC-8354 — two distinct optional adapter variants):** ERC-8354 supplies ZK + `consume` + exclusive expiry when policy text must stay private, and has no `UNCERTAIN` enum (`0 = DENY, 1 = ALLOW`). Two adapter patterns are possible (neither is a field-for-field composition):
  1. **Conjunctive AND-gate adapter (recommended optional variant):** the EIP-712 verifier retains sole revision authority over the stored escrow record; at `release`, the adapter additionally requires `guard8354.consume(v, proof)` in the same transaction, before paying out. A valid proof can never override a stored `DENY`, `UNCERTAIN`, or `conflicted` record, and transfer failure rolls back both `consumed` and guard consumption atomically.
     - **Action binding:** Use the normative ERC-8354 construction unchanged: `keccak256(abi.encode(block.chainid, domainId, agentId, target, value, keccak256(callData), actionNonce))`. For example, the committed `target` can be a payout adapter whose `callData` specifies the token, recipient, amount and expected escrow `verdictDigest`. At release, recompute the commitment from the exact call to be executed and require equality with `v.actionCommitment`; the expected digest must equal the **current stored** escrow digest. Do not append the digest to the ERC-8354 hash preimage or accept a caller-supplied commitment as the expected value.
     - **Nonce ownership:** The adapter maintains its own `actionNonce` counter per `agentId` and increments it on use. Nonces are strictly increasing for each agent and are never supplied by the caller.
     - **Executor binding:** In this AND-gate variant, `v.executor` is the adapter. The adapter calls `guard8354.consume(v, proof)` directly in the release transaction; it does not use the relayed overload. The Guard sees the adapter as `msg.sender`, not the external `actor`; the escrow's actor check remains separate.
  2. **Proof-only replacement adapter (out of scope / not specified here):** replacing EIP-712 `submitVerdict` entirely with proof + nullifier admission would require a separate authenticated revision/withdrawal protocol and MUST still preserve the distinction between `UNCERTAIN` and ERC-8354 policy kinds (fail-closed on missing/failed proofs).
- **Single-use credential path (ERC-8380, optional, open draft `ethereum/ERCs#1953` at `c8e94e6b`):** ERC-8380 lets an agent spend one issued capability at most once, through a ZK proof and a nullifier. It composes in the opposite direction to ERC-8354. An ERC-8380 Guard has no standalone `consume`, because it burns the nullifier and calls the committed `target` in the same call. The Guard therefore calls the escrow, and the escrow does not call the Guard.
  - **Roles:** the escrow's `actor` is the Guard address, `target` is the escrow, and `cap.executor` is the agent account. The escrow's `msg.sender == actor` check then only proves that the call came through the Guard. The agent itself is authenticated by the Guard's executor check.
  - **Dedicated Guard:** the Guard does not tell `target` which domain issued the capability. ERC-8380 leaves domain registration open, and its reference `DomainRegistry` lets any address register. With a shared Guard, anyone could register a domain, issue a capability to themselves and pass the `actor` check. The stored `ALLOW` and the fixed recipient still protect the funds, but anyone could trigger the release early. The reference `revokeDomain` is open too. Anyone can revoke the domain that a payout depends on, and every `execute` then reverts with `DomainInvalid`. The funds stay safe through `refundAfter`, but a release can be forced into a refund. A domain id can also be taken before its issuer registers it. The registry behind the `actor` Guard therefore MUST restrict both registration and revocation, and the reference `DomainRegistry` is not enough as it is. The `actor` MUST therefore be a Guard whose registry admits only issuers that the parties of that payout trust. If several issuers share one Guard, each of them can trigger the payouts of the others, because `actionId` binds the Guard and not the issuer.
  - **Verdict binding:** `release(payoutId)` alone does not name a verdict, so a capability issued under one revision would still work under a later one. The committed `callData` SHOULD carry the expected `verdictDigest`, through an entry point such as `releaseWithDigest(payoutId, expectedDigest)` or a payout adapter as in the ERC-8354 variant. That entry point MUST revert if the digest differs from the current stored record, and the same Guard MUST NOT be able to call a plain `release(payoutId)`. After a new revision, the issuer issues a new capability.
  - **Failure:** if `release` reverts, `execute` reverts too, so neither `consumed[actionId]` nor the nullifier is set. A `DENY`, a `conflicted` record or an open `challengeWindow` does not cost the agent its capability.
  - **Expiry:** ERC-8380 accepts `block.timestamp == cap.expiry`, while this profile treats `expiresAt` and `refundAfter` as exclusive. Issuers SHOULD set `cap.expiry` below both. The escrow's own checks still decide.
  - **What it adds:** `consumed[actionId]` already stops a second payout, so ERC-8380 adds little to a single payout. It is more useful where one agent repeats similar actions and each one needs its own single-use permission.
  - **Broken proof system:** the Guard relies on the proof alone to bind the action, the executor and the nullifier. If proofs can be forged, anyone can make the Guard call `release` once an issued commitment exists. `consumed[actionId]`, the stored `ALLOW` and the fixed recipient still hold, because the escrow checks them itself. See "Proof system strength" in ERC-8380.
  - **Not post-quantum:** the executor check and `issue` rely on the signature scheme of the calling accounts (ECDSA for EOAs), and verifiers over BN254 are not post-quantum. ERC-8373 can bind a signed issuance statement to a post-quantum key, but it does not make the capability post-quantum. See "Proof system strength" in ERC-8380.
- **Audit / provenance:** ERC-8299 §9 hashes + validator verdict signature vs executing-side §9.5 attestation. ERC-8301 anchors multi-step replies under RECOMMENDED `operationKey` scoping.

### 4.1 Test vector (EXAMPLE only, nothing deployed)

Cross-checked: `node` + ethers 6.17.0 and Python `eth-abi` + pycryptodome (independent review package, where Foundry/EVM remained `NOT_RUN`), plus an author-side local Foundry `cast` hash check on 2026-12-08. SHA-256 also reproduces ERC-8299 Test Case 5 published values. *(Note: this example contains digest/hash reproduction only and carries no signature bytes; digest reproduction is not signature authentication.)*

**Inputs**

```
chainId=1
escrow=0x1111111111111111111111111111111111111111
payoutId=0x0000000000000000000000000000000000000000000000000000000000000007
actor=0x2222222222222222222222222222222222222222
recipient=0x3333333333333333333333333333333333333333
token=0x4444444444444444444444444444444444444444
amount=1000000000
verifier=0x5555555555555555555555555555555555555555
verdict=ALLOW (1), revision=1
issuedAt=1796600000, expiresAt=1796686400
```

**Step 1 — `actionId` (keccak256 of 224-byte `abi.encode`)**

```
actionId = 0x4ee6139cecbdeb4ba4339204809d36b7789f59005adcf4a81af2f89f6a02d25b
```

**Step 2 — EIP-712 digest (verifier signs)**

```
domain = { name: "EscrowPreExecutionVerdict", version: "0.3", chainId: 1, verifyingContract: escrow }
// domain version "0.3" pinned independently of prose draft revisions (doc is v0.4.4)
type = EscrowVerdict(bytes32 actionId,bytes32 policyHash,bytes32 evidenceRoot,address verifier,uint8 verdict,uint64 revision,uint64 issuedAt,uint64 expiresAt)
policyHash   = 0xdcdb689e91bc7d5fb5b93a2b9718623f035bb3067314b9ed5534da415dfb0a88
evidenceRoot = 0xaa45883f253748cb44fdb3d0937f72cabfad5b7865a7668172943a3f73f8032d
domainSeparator = 0x3f172de369fe2d368d8e53eb257ca6e80239d0b9a6baf4ce2257b0e52509ad47
structHash      = 0x5dbed1cc3862a548c645a1390249199d1206cb13b4c91fa4d2fbd29516c7f951
digest          = 0x5801fd4413973b7654663b44579f08a14260e2fb819c37870ce9022062aff214
```

**Step 3 — ERC-8299 §9.1 hashes (SHA-256)**

| Hash | Bytes | Value |
|---|---|---|
| `rawProposalHash` | same 224-byte actionId preimage | `0xf6ef616ea516f0d37986b7bd176f3ae9ae9a463371e503e945b2315ebb85f56a` |
| `verdictHash` | JCS `verdict_preimage` below | `0xc950efe428e4ead10f2b8703b9bb16d2f4cd5a5ad72cd2ee25c5210625b46a79` |
| `executedActionHash` | JCS `executed_action_record` below | `0xfed2a64d0ad0a5adb07a689b5487bd204d25c66fe0787357835953794f48de95` |

```
verdict_preimage (JCS):
{"artifact_hash":"0xf6ef616ea516f0d37986b7bd176f3ae9ae9a463371e503e945b2315ebb85f56a","escrow_verdict_digest":"0x5801fd4413973b7654663b44579f08a14260e2fb819c37870ce9022062aff214","intended_verifier":"eip155:1:0x1111111111111111111111111111111111111111","policy_hash":"0xdcdb689e91bc7d5fb5b93a2b9718623f035bb3067314b9ed5534da415dfb0a88","revision":1,"verdict":"ALLOW"}
decision_ref_preimage_fields = ["artifact_hash","escrow_verdict_digest","intended_verifier","policy_hash","revision","verdict"]

executed_action_record (JCS):
{"action_id":"0x4ee6139cecbdeb4ba4339204809d36b7789f59005adcf4a81af2f89f6a02d25b","amount":"1000000000","chain_id":1,"escrow":"0x1111111111111111111111111111111111111111","escrow_verdict_digest":"0x5801fd4413973b7654663b44579f08a14260e2fb819c37870ce9022062aff214","payout_id":"0x0000000000000000000000000000000000000000000000000000000000000007","recipient":"0x3333333333333333333333333333333333333333","revision":1,"token":"0x4444444444444444444444444444444444444444"}
```

**`intended_verifier` (honest framing vs ERC-8299 §9.3):**  
ERC-8299 §9.3 defines `intended_verifier` as the **consuming proof-verifier instance**. An escrow that checks EIP-712 itself is **not** an `IProofVerifier`. This profile therefore treats the field in two documented ways:

1. **Direct-escrow path (this vector):** the escrow is the relying consumer of the EIP-712 verdict. The profile **deliberately** puts the escrow CAIP-10 address in `intended_verifier` as a **consumer binding for this composition**, not as a claim that the escrow implements ERC-8274. A strict §9.3 checker that expects an `IProofVerifier` address would report **refuted** — that is expected unless an 8274 verifier sits in the path.
2. **ERC-8274 path:** if an `IProofVerifier` (attestation/judgment) sits between verdict and release, `intended_verifier` MUST name that verifier instance, or the verifier MUST report refuted per §9.3.

`actionId` (keccak256) and `rawProposalHash` (SHA-256) commit to the **same preimage bytes** under different hashes and are never equal. Linking on-chain EIP-712 to off-chain `verdictHash` requires `escrow_verdict_digest` in the JCS preimage (profile proposal; not prescribed by ERC-8299).

### 4.2 Signed revision & expiry sequence (replayable ECDSA vectors)

To allow independent replay of **signature authentication**, **expiry-first precedence** (§2.4), and **expiry asymmetry** (`DENY` blocking even after `expiresAt`), the three signed `EscrowVerdict` messages below reuse the same `actionId`, `policyHash`, `evidenceRoot`, and EIP-712 domain (`name: "EscrowPreExecutionVerdict"`, `version: "0.3"`, `chainId: 1`, `verifyingContract: 0x1111...1111`, `domainSeparator = 0x3f172de3...09ad47`) from §4.1. Note that **`verifier` changes from `0x5555...5555` (§4.1) to the public test-only Foundry/Anvil Account #1 address (`0x7099...79C8`)**, which is why Step A's EIP-712 digest differs from §4.1 even though the remaining verdict fields match:

```
expectedVerifier = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8
testPrivateKey   = 0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d  (TEST-ONLY, public Anvil #1)
evalTimestamp    = 1796650000  (block.timestamp at which all three submissions are evaluated)
```

All three signatures are 65-byte low-`s` ECDSA (`v = 27`), signed over the **raw EIP-712 digest** (`cast wallet sign --no-hash`, matching Solidity `ECDSA.recover(digest, sig)` / Python `Account._recover_hash(digest, signature=sig)` or `Account.recover_message(encode_typed_data(...), signature=sig)` — **not** EIP-191 `encode_defunct`, which prefixes the digest and recovers a different address). Independently replayed across Python, Node/ethers, and a zero-dependency CC0 Foundry/EVM test (`solc 0.8.24`, courtesy of `@Echo-Merlini`: https://github.com/Echo-Merlini/independent-runs/tree/main/runs/2026-12-08-escrow-profile-signed-vectors):

| Step | Fields (`verdict`, `revision`, `issuedAt`, `expiresAt`) | EIP-712 `digest` & `signature` | Expected state at `t = 1796650000` |
|---|---|---|---|
| **A** | `ALLOW (1)`, `rev = 1`, `issuedAt = 1796600000`, `expiresAt = 1796686400` *(live)* | `digest`: `0x311d08cbf5f94fbe20bc1e758e811775a1c8a8a6bda5ca3a4e8e5a80dac2ab01`<br>`sig`: `0x206738b50deb22d89b8d710580fb54d2112c1bb719b349c878ad121473dfa38800d99b012af7a528c0fefafdb978b6efa31baddc580fbc04efbaaa529ecf0b461b` | **Accepted** (initializes `EMPTY` → `stored = (rev 1, ALLOW, conflicted = false)`). `release` permitted (subject to `challengeWindow` & `refundAfter`). |
| **B** | `ALLOW (1)`, `rev = 2`, `issuedAt = 1796610000`, `expiresAt = 1796640000` *(expired)* | `digest`: `0x40bb7904113d9d1ed74f2dd4d3a7083ed5b116b146b2713892465f63319b0bf6`<br>`sig`: `0x18ea79f3f19822eb86414c915b2ef559cee7527844b946e6e7496463f2c17238579f80eda4bca09b2971d3b539e789f58f709f4f262ea8de0fbb46cae43101ec1b` | **Rejected** before revision comparison (expiry-first). `stored` remains `(rev 1, ALLOW)` — live permission is **not** displaced. |
| **C** | `DENY (2)`, `rev = 2`, `issuedAt = 1796620000`, `expiresAt = 1796645000` *(expired)* | `digest`: `0x7188252eb1977286a3bb3e2c8e8546cd5c9877388453800f30ce96e0e4ba6954`<br>`sig`: `0x39ef31348350dc29ad6834dc1d57a81f72051d9a277ac98bf0aa9b610d53707a5debe26a3f9662e07ee4684eb4eb0eccea864eafcd0646474255314869dc8f831b` | **Accepted** despite `expiresAt <= t` (expiry asymmetry). Replaces `stored` with `(rev 2, DENY, conflicted = false)`; `release` MUST revert. |

---

## 5. Working-group positions (v0.4.4)

**Base rule (accepted direction):** `release` decides from the latest record the escrow has accepted into storage — the only rule it can decide from its own state (same “decide from the log, not from intent” property). A signed verdict the escrow has not stored before successful `release` does not reverse that payout.

**Expiry asymmetry (accepted direction, per WG feedback):** Expiry limits how long a **permission (`ALLOW`)** lasts. A higher-revision **`DENY` / `UNCERTAIN` still blocks** even if its `expiresAt` has passed; expired higher `ALLOW`s still must not displace a live permission.

**Stronger paths before funds move:**
- **`challengeWindow` as the recommended default above a value threshold** — only option that gives a superseding `DENY` time to land after an `ALLOW` is accepted (verifier must still observe the chain).
- **Atomic ERC-8273 `attestAndCall`** closes the gap **within one transaction**; it does **not** help with a revision signed **after** the `ALLOW`.
- **Two-phase announce/execute** is effectively a `challengeWindow` with an explicit second call.
- **None of the above cover a verdict revised after payout.** That limit is a hard non-claim of this profile.

**Remaining open for implementers / PR discussion:** concrete threshold units for default `challengeWindow`, and whether high-value deployments should forbid `challengeWindow == 0` at the factory level.

Durable copy: PR to `trustless-ai/agent-ercs` when the group is ready. Vector replay welcome on that PR.
