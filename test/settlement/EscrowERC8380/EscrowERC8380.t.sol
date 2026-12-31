// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "./reference/IUnclonableCredential.sol";
import "./reference/CoupledCredentialGuard.sol";
import "./reference/DomainRegistry.sol";
import "./reference/CapabilityCommitment.sol";
import "./mocks/MiniEscrow.sol";
import "./mocks/MockVerifier.sol";
import "./mocks/Counter.sol";

contract EscrowERC8380Test is Test {
    DomainRegistry internal reg;
    MockVerifier internal ver;
    CoupledCredentialGuard internal guard;
    MiniEscrow internal esc;

    address internal orch = makeAddr("trustedOrchestrator");
    address internal executor = makeAddr("executor");
    address internal attacker = makeAddr("attacker");
    address internal recipient = makeAddr("recipient");
    address internal refundTo = makeAddr("refundTo");

    uint256 internal constant TRUSTED_DOMAIN = 1;
    uint256 internal constant ATTACKER_DOMAIN = 2;
    uint256 internal constant AGENT = 7;
    uint256 internal constant PAYOUT = 1;
    uint256 internal constant AMOUNT = 1 ether;

    bytes32 internal constant D1 = keccak256("verdict-digest-rev1");
    bytes32 internal constant D2 = keccak256("verdict-digest-rev2");
    bytes internal constant PROOF = hex"01";

    MiniEscrow.Verdict internal constant ALLOW = MiniEscrow.Verdict.ALLOW;
    MiniEscrow.Verdict internal constant DENY = MiniEscrow.Verdict.DENY;

    function setUp() public {
        vm.warp(1_000_000);
        reg = new DomainRegistry();
        ver = new MockVerifier();
        ver.setResult(true); // valid-proof model for all tests
        guard = new CoupledCredentialGuard(address(ver), address(reg));
        esc = new MiniEscrow();

        reg.registerDomain(TRUSTED_DOMAIN, orch);

        vm.deal(address(this), 100 ether);
        // Escrow actor is the Guard, so only capabilities executed through the Guard can release.
        esc.createPayout{value: AMOUNT}(
            PAYOUT, address(guard), recipient, address(0), AMOUNT, refundTo, block.timestamp + 30 days, 0
        );
    }

    // ---------- helpers ----------

    function _cap(
        uint256 domainId,
        address ex,
        bytes32 salt,
        uint256 idx,
        address target,
        bytes memory cd,
        uint256 expiry
    ) internal view returns (IUnclonableCredential.Capability memory c) {
        bytes32 actionC = CapabilityCommitment.computeActionCommitment(target, cd);
        c.nullifier = CapabilityCommitment.computeNullifier(salt);
        c.capabilityCommitment = CapabilityCommitment.computeCapabilityCommitment(
            salt, AGENT, block.chainid, domainId, idx, actionC, ex, expiry
        );
        c.agentId = AGENT;
        c.homeChainId = block.chainid;
        c.homeDomainId = domainId;
        c.capabilityIndex = idx;
        c.actionCommitment = actionC;
        c.executor = ex;
        c.expiry = expiry;
    }

    function _issue(IUnclonableCredential.Capability memory c) internal {
        vm.prank(reg.orchestratorOf(c.homeDomainId));
        guard.issue(c.capabilityCommitment, c.agentId, c.homeDomainId, c.capabilityIndex);
    }

    function _plainRelease() internal pure returns (bytes memory) {
        return abi.encodeCall(MiniEscrow.release, (PAYOUT));
    }

    function _digestRelease(bytes32 d) internal pure returns (bytes memory) {
        return abi.encodeCall(MiniEscrow.releaseWithDigest, (PAYOUT, d));
    }

    function _exec(IUnclonableCredential.Capability memory c, address target, bytes memory cd) internal {
        vm.prank(c.executor);
        guard.execute(c, PROOF, target, cd);
    }

    function _actionId() internal view returns (bytes32) {
        return esc.actionIdOf(PAYOUT);
    }

    function test_releaseWithDigest_paysAndConsumesBoth() public {
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 1 days), D1, false);
        (, address payoutActor,,,,,,) = esc.payouts(PAYOUT);
        assertEq(payoutActor, address(guard));

        bytes memory cd = _digestRelease(D1);
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t1"), 1, address(esc), cd, block.timestamp + 1 hours);
        _issue(c);

        uint256 before = recipient.balance;
        _exec(c, address(esc), cd);

        assertEq(recipient.balance - before, AMOUNT, "recipient paid");
        assertTrue(guard.isConsumed(c.nullifier), "nullifier consumed");
        assertTrue(esc.consumed(_actionId()), "escrow consumed");
    }

    function test_notActor_directCallsRevert_guardPathSucceeds() public {
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 1 days), D1, false);

        bytes memory cd = _digestRelease(D1);
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-actor"), 1, address(esc), cd, block.timestamp + 1 hours);
        _issue(c);

        uint256 recBefore = recipient.balance;
        uint256 execBefore = executor.balance;
        uint256 attBefore = attacker.balance;
        uint256 escBefore = address(esc).balance;
        assertEq(escBefore, AMOUNT, "escrow funded");

        // Both the executor and an outside address reach the escrow directly with ALLOW stored,
        // valid times, funding and the matching digest. Only the actor check can stop them.
        vm.prank(executor);
        vm.expectRevert(MiniEscrow.NotActor.selector);
        esc.release(PAYOUT);

        vm.prank(executor);
        vm.expectRevert(MiniEscrow.NotActor.selector);
        esc.releaseWithDigest(PAYOUT, D1);

        vm.prank(attacker);
        vm.expectRevert(MiniEscrow.NotActor.selector);
        esc.release(PAYOUT);

        vm.prank(attacker);
        vm.expectRevert(MiniEscrow.NotActor.selector);
        esc.releaseWithDigest(PAYOUT, D1);

        assertFalse(esc.consumed(_actionId()), "escrow not consumed");
        assertFalse(guard.isConsumed(c.nullifier), "nullifier not burned");
        assertEq(recipient.balance, recBefore, "recipient unchanged");
        assertEq(executor.balance, execBefore, "executor unchanged");
        assertEq(attacker.balance, attBefore, "attacker unchanged");
        assertEq(address(esc).balance, escBefore, "escrow unchanged");

        // Same state, same capability, called through the Guard as the escrow's actor.
        _exec(c, address(esc), cd);
        assertEq(recipient.balance - recBefore, AMOUNT, "recipient paid through Guard");
        assertEq(executor.balance, execBefore, "executor still unchanged");
        assertEq(attacker.balance, attBefore, "attacker still unchanged");
        assertEq(address(esc).balance, 0, "escrow drained to recipient");
        assertTrue(guard.isConsumed(c.nullifier), "nullifier burned");
        assertTrue(esc.consumed(_actionId()), "escrow consumed");
    }

    function test_attackerDomain_paysFixedRecipient() public {
        // Open registry: attacker registers their own domain and becomes its orchestrator.
        vm.prank(attacker);
        reg.registerDomain(ATTACKER_DOMAIN, attacker);
        assertEq(reg.orchestratorOf(ATTACKER_DOMAIN), attacker);
        (, address payoutActor2,,,,,,) = esc.payouts(PAYOUT);
        assertEq(payoutActor2, address(guard));

        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 1 days), D1, false);

        bytes memory cd = _plainRelease();
        IUnclonableCredential.Capability memory c =
            _cap(ATTACKER_DOMAIN, attacker, keccak256("salt-t2"), 1, address(esc), cd, block.timestamp + 1 hours);
        _issue(c);

        uint256 recBefore = recipient.balance;
        uint256 attBefore = attacker.balance;
        _exec(c, address(esc), cd);

        assertEq(recipient.balance - recBefore, AMOUNT, "fixed recipient paid");
        assertEq(attacker.balance, attBefore, "attacker receives nothing");
        assertEq(address(esc).balance, 0, "escrow drained to recipient only");
        assertTrue(guard.isConsumed(c.nullifier));
    }

    function test_denyThenAllow_sameCapabilitySucceeds() public {
        esc.setVerdict(PAYOUT, 1, DENY, uint64(block.timestamp + 1 days), D1, false);

        bytes memory cd = _plainRelease();
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t3"), 1, address(esc), cd, block.timestamp + 1 hours);
        _issue(c);

        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        _exec(c, address(esc), cd);
        assertFalse(guard.isConsumed(c.nullifier), "nullifier not burned on DENY");
        assertFalse(esc.consumed(_actionId()), "escrow not consumed on DENY");

        // Reason check: the escrow rejects because the stored verdict is DENY.
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.NotAllow.selector);
        esc.release(PAYOUT);

        esc.setVerdict(PAYOUT, 2, ALLOW, uint64(block.timestamp + 1 days), D2, false);
        uint256 before = recipient.balance;
        _exec(c, address(esc), cd);
        assertEq(recipient.balance - before, AMOUNT, "same capability pays after later ALLOW");
        assertTrue(guard.isConsumed(c.nullifier));
        assertTrue(esc.consumed(_actionId()));
    }

    function test_oldDigestReverts_plainCapabilitySpendsNewRevision() public {
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 1 days), D1, false);

        bytes memory cdDigest = _digestRelease(D1);
        bytes memory cdPlain = _plainRelease();
        IUnclonableCredential.Capability memory cA =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t4a"), 1, address(esc), cdDigest, block.timestamp + 1 hours);
        IUnclonableCredential.Capability memory cB =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t4b"), 2, address(esc), cdPlain, block.timestamp + 1 hours);
        _issue(cA);
        _issue(cB); // both issued while revision 1 is stored

        // New ALLOW revision with a different digest.
        esc.setVerdict(PAYOUT, 2, ALLOW, uint64(block.timestamp + 1 days), D2, false);

        // Reason check through the escrow directly.
        vm.prank(address(guard));
        vm.expectRevert(abi.encodeWithSelector(MiniEscrow.DigestMismatch.selector, D1, D2));
        esc.releaseWithDigest(PAYOUT, D1);

        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        _exec(cA, address(esc), cdDigest);
        assertFalse(guard.isConsumed(cA.nullifier), "old-digest capability not burned");
        assertFalse(esc.consumed(_actionId()));

        // Missing binding: plain release from the pre-revision capability spends revision 2.
        uint256 before = recipient.balance;
        _exec(cB, address(esc), cdPlain);
        assertEq(recipient.balance - before, AMOUNT, "plain capability pays on revision 2");
        assertTrue(guard.isConsumed(cB.nullifier));
    }

    function test_expiryBoundary_equalExpiresAtReverts() public {
        uint256 t = block.timestamp + 1 hours;
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(t), D1, false); // expiresAt == cap.expiry == t

        bytes memory cd = _plainRelease();
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t5"), 1, address(esc), cd, t);
        _issue(c);

        vm.warp(t);
        // Reverting with ActionReverted (not Expired) shows the Guard's own check passed at equality.
        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        _exec(c, address(esc), cd);
        assertFalse(guard.isConsumed(c.nullifier), "nullifier not burned");
        assertFalse(esc.consumed(_actionId()), "escrow not consumed");

        // Reason check: escrow requires block.timestamp < expiresAt.
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.PermissionExpired.selector);
        esc.release(PAYOUT);

        // Control: with expiresAt one second later, the same capability at the same instant succeeds.
        esc.setVerdict(PAYOUT, 2, ALLOW, uint64(t + 1), D1, false);
        uint256 before = recipient.balance;
        _exec(c, address(esc), cd);
        assertEq(recipient.balance - before, AMOUNT, "control: pays when expiresAt > cap.expiry");
        assertTrue(guard.isConsumed(c.nullifier));
    }

    function test_secondCapabilityForPayout_revertsOnConsumed() public {
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 1 days), D1, false);

        bytes memory cd = _plainRelease();
        IUnclonableCredential.Capability memory c1 =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t6a"), 1, address(esc), cd, block.timestamp + 1 hours);
        IUnclonableCredential.Capability memory c2 =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t6b"), 2, address(esc), cd, block.timestamp + 1 hours);
        _issue(c1);
        _issue(c2);

        uint256 before = recipient.balance;
        _exec(c1, address(esc), cd);
        assertEq(recipient.balance - before, AMOUNT, "first payout");

        // Reason check: escrow reports AlreadyConsumed for the same actionId.
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.AlreadyConsumed.selector);
        esc.release(PAYOUT);

        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        _exec(c2, address(esc), cd);
        assertFalse(guard.isConsumed(c2.nullifier), "second nullifier not burned");
        assertEq(recipient.balance - before, AMOUNT, "no second payout");
    }

    function test_forgedProof_replaysCommitmentWithTwoNullifiers() public {
        // Mock verifier already returns true for every input (broken proof system).
        Counter counter = new Counter();
        bytes memory cd = abi.encodeCall(Counter.increment, ());

        IUnclonableCredential.Capability memory c1 =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t7"), 1, address(counter), cd, block.timestamp + 1 hours);
        _issue(c1);

        // Same issued capabilityCommitment, different nullifier. The Guard never ties the
        // nullifier to the salt on-chain; only the verifier does.
        IUnclonableCredential.Capability memory c2 = IUnclonableCredential.Capability({
            nullifier: keccak256("arbitrary-nullifier-2"),
            capabilityCommitment: c1.capabilityCommitment,
            agentId: c1.agentId,
            homeChainId: c1.homeChainId,
            homeDomainId: c1.homeDomainId,
            capabilityIndex: c1.capabilityIndex,
            actionCommitment: c1.actionCommitment,
            executor: c1.executor,
            expiry: c1.expiry
        });

        _exec(c1, address(counter), cd);
        assertEq(counter.count(), 1);
        _exec(c2, address(counter), cd);
        assertEq(counter.count(), 2, "second execution of the same commitment ran");

        assertTrue(guard.isConsumed(c1.nullifier));
        assertTrue(guard.isConsumed(c2.nullifier));
        assertTrue(c1.nullifier != c2.nullifier);
    }

    function test_challengeWindow_blocksUntilWindowEnds() public {
        uint256 payout2 = 2;
        uint256 window = 1 hours;
        esc.createPayout{value: AMOUNT}(
            payout2, address(guard), recipient, address(0), AMOUNT, refundTo, block.timestamp + 30 days, window
        );
        uint256 t0 = block.timestamp;
        esc.setVerdict(payout2, 1, ALLOW, uint64(t0 + 1 days), D1, false); // acceptedAt = t0

        bytes memory cd = abi.encodeCall(MiniEscrow.release, (payout2));
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t8"), 1, address(esc), cd, t0 + 2 hours);
        _issue(c);

        // Inside the window: Guard passes, escrow reverts with ChallengeWindowOpen.
        vm.warp(t0 + window - 1);
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.ChallengeWindowOpen.selector);
        esc.release(payout2);

        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        _exec(c, address(esc), cd);
        assertFalse(guard.isConsumed(c.nullifier), "nullifier not burned inside window");
        assertFalse(esc.consumed(esc.actionIdOf(payout2)), "escrow not consumed inside window");

        // At acceptedAt + challengeWindow: same capability succeeds.
        vm.warp(t0 + window);
        uint256 before = recipient.balance;
        _exec(c, address(esc), cd);
        assertEq(recipient.balance - before, AMOUNT, "pays after challenge window");
        assertTrue(guard.isConsumed(c.nullifier));
        assertTrue(esc.consumed(esc.actionIdOf(payout2)));
    }

    function test_conflictedRecord_blocksUntilCleared() public {
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 1 days), D1, true); // conflicted

        bytes memory cd = _plainRelease();
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t9"), 1, address(esc), cd, block.timestamp + 1 hours);
        _issue(c);

        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.RecordConflicted.selector);
        esc.release(PAYOUT);

        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        _exec(c, address(esc), cd);
        assertFalse(guard.isConsumed(c.nullifier), "nullifier not burned while conflicted");
        assertFalse(esc.consumed(_actionId()), "escrow not consumed while conflicted");

        // Clear higher-revision ALLOW.
        esc.setVerdict(PAYOUT, 2, ALLOW, uint64(block.timestamp + 1 days), D2, false);
        uint256 before = recipient.balance;
        _exec(c, address(esc), cd);
        assertEq(recipient.balance - before, AMOUNT, "pays after clear higher ALLOW");
        assertTrue(guard.isConsumed(c.nullifier));
        assertTrue(esc.consumed(_actionId()));
    }

    function test_afterRefundTime_refundsThenExecuteReverts() public {
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 60 days), D1, false);

        bytes memory cd = _plainRelease();
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t10"), 1, address(esc), cd, block.timestamp + 40 days);
        _issue(c);

        (,,,,,, uint256 refundAfter,) = esc.payouts(PAYOUT);
        vm.warp(refundAfter);

        // Release is blocked at and after refundAfter.
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.AfterRefundTime.selector);
        esc.release(PAYOUT);

        uint256 refBefore = refundTo.balance;
        uint256 recBefore = recipient.balance;
        esc.refund(PAYOUT);
        assertEq(refundTo.balance - refBefore, AMOUNT, "refundTo paid");
        assertEq(recipient.balance, recBefore, "recipient not paid");
        assertTrue(esc.consumed(_actionId()), "escrow consumed by refund");

        // Capability is still unexpired (expiry = now + 40 days, refundAfter = now + 30 days).
        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        _exec(c, address(esc), cd);
        assertFalse(guard.isConsumed(c.nullifier), "nullifier not burned after refund");

        // Reason check: escrow reports AlreadyConsumed.
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.AlreadyConsumed.selector);
        esc.release(PAYOUT);
    }

    // ---------- forger helper ----------

    /// @dev Copies a issued capability's commitment, then swaps in forger-chosen fields.
    function _forge(
        IUnclonableCredential.Capability memory base,
        bytes32 nul,
        address ex,
        uint256 expiry,
        address target,
        bytes memory cd
    ) internal pure returns (IUnclonableCredential.Capability memory f) {
        f.nullifier = nul;
        f.capabilityCommitment = base.capabilityCommitment;
        f.agentId = base.agentId;
        f.homeChainId = base.homeChainId;
        f.homeDomainId = base.homeDomainId;
        f.capabilityIndex = base.capabilityIndex;
        f.actionCommitment = CapabilityCommitment.computeActionCommitment(target, cd);
        f.executor = ex;
        f.expiry = expiry;
    }

    function test_forgedProof_unissuedActionOnAttackerTarget() public {
        Counter counter = new Counter();
        Counter other = new Counter();
        bytes memory issuedCd = abi.encodeCall(Counter.increment, ());

        // Trusted domain issues one commitment for the harmless action with executor = executor.
        IUnclonableCredential.Capability memory base =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t11"), 1, address(counter), issuedCd, block.timestamp + 1 hours);
        _issue(base);

        // Attacker: same commitment, attacker as executor, later expiry, fresh nullifier,
        // and a different target that was never issued.
        IUnclonableCredential.Capability memory forged = _forge(
            base,
            keccak256("attacker-nullifier-t11"),
            attacker,
            block.timestamp + 2 hours,
            address(other),
            issuedCd
        );

        vm.prank(attacker);
        guard.execute(forged, PROOF, address(other), issuedCd);

        assertEq(other.count(), 1, "unissued action ran on attacker target");
        assertEq(counter.count(), 0, "issued action did not run");
        assertTrue(guard.isConsumed(forged.nullifier), "forged nullifier consumed");
        assertFalse(guard.isConsumed(base.nullifier), "issued nullifier untouched");
    }

    function test_forgedProof_escrowReleasePaysFixedRecipientOnly() public {
        Counter counter = new Counter();
        bytes memory issuedCd = abi.encodeCall(Counter.increment, ());
        IUnclonableCredential.Capability memory base =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t12"), 1, address(counter), issuedCd, block.timestamp + 1 hours);
        _issue(base);

        bytes memory releaseCd = _plainRelease();
        IUnclonableCredential.Capability memory f1 = _forge(
            base, keccak256("attacker-nullifier-t12a"), attacker, block.timestamp + 2 hours, address(esc), releaseCd
        );

        // No ALLOW stored: forged release reverts (escrow reports NoRecord).
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.NoRecord.selector);
        esc.release(PAYOUT);

        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        vm.prank(attacker);
        guard.execute(f1, PROOF, address(esc), releaseCd);
        assertFalse(guard.isConsumed(f1.nullifier), "no burn without ALLOW");
        assertFalse(esc.consumed(_actionId()), "escrow not consumed without ALLOW");

        // ALLOW stored: forged release pays only the fixed recipient.
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 1 days), D1, false);
        uint256 recBefore = recipient.balance;
        uint256 attBefore = attacker.balance;
        vm.prank(attacker);
        guard.execute(f1, PROOF, address(esc), releaseCd);
        assertEq(recipient.balance - recBefore, AMOUNT, "fixed recipient paid");
        assertEq(attacker.balance, attBefore, "attacker receives nothing");
        assertTrue(esc.consumed(_actionId()));

        // Second forged call with a fresh nullifier and the same commitment reverts on consumed.
        IUnclonableCredential.Capability memory f2 = _forge(
            base, keccak256("attacker-nullifier-t12b"), attacker, block.timestamp + 2 hours, address(esc), releaseCd
        );
        vm.prank(address(guard));
        vm.expectRevert(MiniEscrow.AlreadyConsumed.selector);
        esc.release(PAYOUT);

        vm.expectRevert(CoupledCredentialGuard.ActionReverted.selector);
        vm.prank(attacker);
        guard.execute(f2, PROOF, address(esc), releaseCd);
        assertFalse(guard.isConsumed(f2.nullifier), "second forged nullifier not burned");
        assertEq(recipient.balance - recBefore, AMOUNT, "no second payout");
    }

    function test_revokedDomain_blocksExecuteAndRefunds() public {
        esc.setVerdict(PAYOUT, 1, ALLOW, uint64(block.timestamp + 60 days), D1, false);

        bytes memory cd = _plainRelease();
        IUnclonableCredential.Capability memory c =
            _cap(TRUSTED_DOMAIN, executor, keccak256("salt-t13"), 1, address(esc), cd, block.timestamp + 40 days);
        _issue(c);
        uint256 recBefore = recipient.balance;

        // DomainRegistry.revokeDomain has no caller restriction, so anyone can revoke a domain.
        vm.prank(attacker);
        reg.revokeDomain(TRUSTED_DOMAIN);
        assertFalse(reg.isActiveDomain(TRUSTED_DOMAIN));

        vm.expectRevert(CoupledCredentialGuard.DomainInvalid.selector);
        _exec(c, address(esc), cd);
        assertFalse(guard.isConsumed(c.nullifier), "nullifier not burned");
        assertFalse(esc.consumed(_actionId()), "escrow not consumed");

        assertEq(address(esc).balance, AMOUNT, "escrow still funded");
        assertEq(recipient.balance, recBefore, "recipient not paid");

        (,,,,,, uint256 refundAfter,) = esc.payouts(PAYOUT);
        vm.warp(refundAfter);
        uint256 refBefore = refundTo.balance;
        esc.refund(PAYOUT);
        assertEq(refundTo.balance - refBefore, AMOUNT, "refundTo paid");
        assertEq(recipient.balance, recBefore, "recipient still not paid");
        assertTrue(esc.consumed(_actionId()), "escrow consumed by refund");
    }

    function test_attackerRegistersDomainFirst_blocksIntendedIssuer() public {
        uint256 contestedDomain = 3;

        vm.prank(attacker);
        reg.registerDomain(contestedDomain, attacker);
        assertEq(reg.orchestratorOf(contestedDomain), attacker);

        vm.prank(orch);
        vm.expectRevert("UAC: domain already registered");
        reg.registerDomain(contestedDomain, orch);
        assertEq(reg.orchestratorOf(contestedDomain), attacker, "orchestrator unchanged");
    }
}
