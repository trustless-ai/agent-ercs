// SPDX-License-Identifier: CC0-1.0
// For tests only, not a production escrow.
pragma solidity ^0.8.0;

import {IERC20Min} from "./IERC20Min.sol";

/// @title MiniEscrow
/// @notice Minimal direct revisable-verdict escrow following
///         docs/profiles/escrow-composition-profile.md sections 2.1 to 2.7.
///         Test-only: verdict records are written by a mock setter (no ECDSA),
///         and `release` checks only the stored record, as the profile requires.
contract MiniEscrow {
    enum Verdict { UNCERTAIN, ALLOW, DENY }

    struct Payout {
        bool exists;
        address actor;        // §2.1 account authorized to call release
        address recipient;    // §2.1 fixed payout recipient
        address token;        // address(0) means native
        uint256 amount;
        address refundTo;
        uint256 refundAfter;  // §2.1 mandatory liveness path
        uint256 challengeWindow;
    }

    struct Record {
        uint64 revision;
        Verdict verdict;
        uint64 expiresAt;
        bytes32 verdictDigest;
        uint64 acceptedAt;
        bool conflicted;
    }

    error NoPayout();
    error PayoutExists();
    error AlreadyConsumed();
    error NotActor();
    error NoRecord();
    error RecordConflicted();
    error NotAllow();
    error PermissionExpired();
    error ChallengeWindowOpen();
    error AfterRefundTime();
    error DigestMismatch(bytes32 expected, bytes32 stored);
    error BeforeRefundTime();
    error TransferFailed();
    error BadValue();

    event Released(bytes32 indexed actionId, uint64 revision, bytes32 verdictDigest);
    event Refunded(bytes32 indexed actionId);

    mapping(uint256 => Payout) public payouts;
    mapping(bytes32 => Record) public records;   // keyed by actionId (§2.4 one record per actionId)
    mapping(bytes32 => bool) public consumed;    // keyed by actionId (§2.6, §2.7)

    /// @notice §2.2 actionId, derived by the escrow, never from caller input.
    function actionIdOf(uint256 payoutId) public view returns (bytes32) {
        Payout storage p = payouts[payoutId];
        return keccak256(abi.encode(block.chainid, address(this), payoutId, p.actor, p.recipient, p.token, p.amount));
    }

    /// @notice Create and fund a payout. Native when token == address(0), else mock ERC20 pull.
    function createPayout(
        uint256 payoutId,
        address actor,
        address recipient,
        address token,
        uint256 amount,
        address refundTo,
        uint256 refundAfter,
        uint256 challengeWindow
    ) external payable {
        if (payouts[payoutId].exists) revert PayoutExists();
        require(refundAfter > block.timestamp, "refundAfter must be in the future");
        payouts[payoutId] = Payout(true, actor, recipient, token, amount, refundTo, refundAfter, challengeWindow);
        if (token == address(0)) {
            if (msg.value != amount) revert BadValue();
        } else {
            if (msg.value != 0) revert BadValue();
            require(IERC20Min(token).transferFrom(msg.sender, address(this), amount), "fund failed");
        }
    }

    /// @notice MOCK SETTER for the stored verdict record. Writes revision, verdict,
    ///         expiry, digest and conflict flag. acceptedAt is set to block.timestamp.
    ///         Skips §2.4 acceptance rules on purpose (test fixture only).
    function setVerdict(
        uint256 payoutId,
        uint64 revision,
        Verdict verdict,
        uint64 expiresAt,
        bytes32 verdictDigest,
        bool conflicted
    ) external {
        bytes32 id = actionIdOf(payoutId);
        records[id] = Record(revision, verdict, expiresAt, verdictDigest, uint64(block.timestamp), conflicted);
    }

    /// @notice Plain release. Checks per §2.6, no digest binding.
    function release(uint256 payoutId) external {
        _release(payoutId, false, bytes32(0));
    }

    /// @notice Release bound to the verdict digest the actor saw.
    function releaseWithDigest(uint256 payoutId, bytes32 expectedDigest) external {
        _release(payoutId, true, expectedDigest);
    }

    function _release(uint256 payoutId, bool checkDigest, bytes32 expectedDigest) internal {
        Payout storage p = payouts[payoutId];
        if (!p.exists) revert NoPayout();
        bytes32 id = actionIdOf(payoutId);

        // §2.6 checks, in order
        if (consumed[id]) revert AlreadyConsumed();
        if (msg.sender != p.actor) revert NotActor();
        Record storage r = records[id];
        if (r.revision == 0) revert NoRecord();
        if (r.conflicted) revert RecordConflicted();
        if (r.verdict != Verdict.ALLOW) revert NotAllow();
        if (block.timestamp >= r.expiresAt) revert PermissionExpired();
        if (p.challengeWindow > 0 && block.timestamp < uint256(r.acceptedAt) + p.challengeWindow) {
            revert ChallengeWindowOpen();
        }
        if (block.timestamp >= p.refundAfter) revert AfterRefundTime();
        if (checkDigest && r.verdictDigest != expectedDigest) {
            revert DigestMismatch(expectedDigest, r.verdictDigest);
        }

        // Effects before interactions
        consumed[id] = true;
        uint64 revision = r.revision;
        bytes32 digest = r.verdictDigest;

        _pay(p.token, p.recipient, p.amount);
        emit Released(id, revision, digest);
    }

    /// @notice §2.7 refund path after refundAfter, if not consumed.
    function refund(uint256 payoutId) external {
        Payout storage p = payouts[payoutId];
        if (!p.exists) revert NoPayout();
        bytes32 id = actionIdOf(payoutId);
        if (consumed[id]) revert AlreadyConsumed();
        if (block.timestamp < p.refundAfter) revert BeforeRefundTime();
        consumed[id] = true;
        _pay(p.token, p.refundTo, p.amount);
        emit Refunded(id);
    }

    function _pay(address token, address to, uint256 amount) internal {
        if (token == address(0)) {
            (bool ok,) = to.call{value: amount}("");
            if (!ok) revert TransferFailed();
        } else {
            if (!IERC20Min(token).transfer(to, amount)) revert TransferFailed();
        }
    }
}
