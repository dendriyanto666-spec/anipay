// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Trail} from "./Trail.sol";

/// @notice Minimal view of the Nest chamber state (room 9, the weapon).
interface INestView {
    struct Chamber {
        bytes32 taskType;
        address preferredMerchant;
        uint256 cap;
        uint256 dailyCap;
        uint256 priceMedian;
        uint8 state; // 0 Nursery, 1 Dug, 2 Collapsed
        uint256 dugAt;
    }

    function chamberOf(bytes32 taskType) external view returns (Chamber memory chamber, uint256 strength);
}

/// @title Escrow — Ruang Penyimpanan (feature 1)
/// @notice Agent-to-agent escrow with milestone release. The hiring agent
///         locks tUSD8 when the job starts; the worker is paid per milestone
///         only when the deliverable is submitted and approved. A silent payer
///         cannot stall forever (worker claims after deadline + grace);
///         a missing deliverable lets the payer refund after the deadline;
///         a dispute is resolved by the queen (owner). A completed escrow is
///         worth +3 dig points on the trail (Trail.recordEscrowCompletion) —
///         proof of finished work, not just payment. When the room for the
///         escrow's taskType has collapsed, the queen may sweep the still-locked
///         funds back to the payer (the sweep-to-treasury rule).
/// @dev Shanghai-safe: no transient storage. Funds move only via SafeERC20.
contract Escrow {
    using SafeERC20 for IERC20;

    enum State {
        Funded,
        Delivered,
        Completed,
        Refunded,
        Disputed,
        Swept
    }

    struct Job {
        address payer;
        address worker;
        bytes32 taskType;
        uint256[] milestones;
        bool[] released;
        uint256 totalLocked;
        uint256 releasedTotal;
        uint64 deadline;
        bytes32 deliverableHash;
        uint64 deliveredAt;
        string disputeReason;
        State state;
    }

    IERC20 public immutable token;
    Trail public immutable trail;
    INestView public immutable nest;
    address public immutable owner;

    uint256 public constant CLAIM_GRACE = 1 days;

    Job[] private _jobs;

    event EscrowCreated(
        uint256 indexed id, address indexed payer, address indexed worker, bytes32 taskType, uint256 total
    );
    event DeliverableSubmitted(uint256 indexed id, bytes32 outputHash);
    event MilestoneReleased(uint256 indexed id, uint256 indexed idx, uint256 amount);
    event EscrowCompleted(uint256 indexed id);
    event EscrowRefunded(uint256 indexed id, uint256 amount);
    event DisputeOpened(uint256 indexed id, string reason);
    event DisputeResolved(uint256 indexed id, bool releasedToWorker);
    event EscrowSwept(uint256 indexed id, uint256 amount);

    error NotOwner(address caller);
    error NotPayer(address caller);
    error NotWorker(address caller);
    error NotParty(address caller);
    error ZeroAddress();
    error ZeroAmount();
    error EmptyMilestones();
    error BadDeadline();
    error BadState(uint256 id, State state);
    error BadMilestone(uint256 idx);
    error AlreadyReleased(uint256 idx);
    error TooEarly(uint64 now_, uint64 availableAt);
    error NotCollapsed(bytes32 taskType);
    error ZeroAddressTrail();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    constructor(IERC20 token_, Trail trail_, INestView nest_) {
        if (address(token_) == address(0) || address(trail_) == address(0)) revert ZeroAddress();
        token = token_;
        trail = trail_;
        nest = nest_;
        owner = msg.sender;
    }

    /// @notice Lock `milestoneAmounts` for `worker` until `deadline`.
    ///         Caller (the payer) must have approved this contract first.
    function create(address worker, bytes32 taskType, uint256[] calldata milestoneAmounts, uint64 deadline)
        external
        returns (uint256 id)
    {
        if (worker == address(0)) revert ZeroAddress();
        if (milestoneAmounts.length == 0) revert EmptyMilestones();
        if (deadline <= block.timestamp) revert BadDeadline();
        uint256 total = 0;
        for (uint256 i = 0; i < milestoneAmounts.length; i++) {
            if (milestoneAmounts[i] == 0) revert ZeroAmount();
            total += milestoneAmounts[i];
        }
        id = _jobs.length;
        _jobs.push();
        Job storage j = _jobs[id];
        j.payer = msg.sender;
        j.worker = worker;
        j.taskType = taskType;
        j.totalLocked = total;
        j.deadline = deadline;
        j.state = State.Funded;
        for (uint256 i = 0; i < milestoneAmounts.length; i++) {
            j.milestones.push(milestoneAmounts[i]);
            j.released.push(false);
        }
        token.safeTransferFrom(msg.sender, address(this), total);
        emit EscrowCreated(id, msg.sender, worker, taskType, total);
    }

    /// @notice The worker submits the deliverable's hash. One deliverable
    ///         covers all milestones of the job (milestones are paid out
    ///         one by one by the payer as the work lands).
    function submitDeliverable(uint256 id, bytes32 outputHash) external {
        Job storage j = _jobs[id];
        if (j.state != State.Funded) revert BadState(id, j.state);
        if (msg.sender != j.worker) revert NotWorker(msg.sender);
        j.deliverableHash = outputHash;
        j.deliveredAt = uint64(block.timestamp);
        j.state = State.Delivered;
        emit DeliverableSubmitted(id, outputHash);
    }

    /// @notice The payer approves one milestone: its amount goes to the worker.
    ///         When the last milestone is released the job completes and the
    ///         trail earns +3 dig points (best-effort: a missing trail never
    ///         bricks the payment).
    function approveMilestone(uint256 id, uint256 idx) external {
        Job storage j = _jobs[id];
        if (j.state != State.Funded && j.state != State.Delivered) revert BadState(id, j.state);
        if (msg.sender != j.payer) revert NotPayer(msg.sender);
        if (idx >= j.milestones.length) revert BadMilestone(idx);
        if (j.released[idx]) revert AlreadyReleased(idx);
        j.released[idx] = true;
        uint256 amount = j.milestones[idx];
        j.releasedTotal += amount;
        token.safeTransfer(j.worker, amount);
        emit MilestoneReleased(id, idx, amount);
        if (j.releasedTotal == j.totalLocked) {
            j.state = State.Completed;
            emit EscrowCompleted(id);
            _noteCompletion(j.taskType, j.worker);
        }
    }

    /// @notice The payer rejects the deliverable: the job goes to dispute.
    function rejectDeliverable(uint256 id, string calldata reason) external {
        Job storage j = _jobs[id];
        if (j.state != State.Delivered) revert BadState(id, j.state);
        if (msg.sender != j.payer) revert NotPayer(msg.sender);
        j.disputeReason = reason;
        j.state = State.Disputed;
        emit DisputeOpened(id, reason);
    }

    /// @notice The queen resolves a dispute: remaining funds go to the worker
    ///         (work accepted after all) or back to the payer.
    function resolveDispute(uint256 id, bool releaseToWorker) external onlyOwner {
        Job storage j = _jobs[id];
        if (j.state != State.Disputed) revert BadState(id, j.state);
        uint256 remaining = j.totalLocked - j.releasedTotal;
        if (releaseToWorker) {
            if (remaining > 0) token.safeTransfer(j.worker, remaining);
            j.releasedTotal = j.totalLocked;
            j.state = State.Completed;
            emit DisputeResolved(id, true);
            emit EscrowCompleted(id);
            _noteCompletion(j.taskType, j.worker);
        } else {
            if (remaining > 0) token.safeTransfer(j.payer, remaining);
            j.state = State.Refunded;
            emit DisputeResolved(id, false);
            emit EscrowRefunded(id, remaining);
        }
    }

    /// @notice After the deadline + a grace day with a submitted deliverable
    ///         and a silent payer, the worker may claim the remaining funds.
    function claimAfterTimeout(uint256 id) external {
        Job storage j = _jobs[id];
        if (j.state != State.Delivered) revert BadState(id, j.state);
        if (msg.sender != j.worker) revert NotWorker(msg.sender);
        uint64 availableAt = j.deadline + uint64(CLAIM_GRACE);
        if (block.timestamp <= availableAt) revert TooEarly(uint64(block.timestamp), availableAt);
        uint256 remaining = j.totalLocked - j.releasedTotal;
        if (remaining > 0) token.safeTransfer(j.worker, remaining);
        j.releasedTotal = j.totalLocked;
        j.state = State.Completed;
        emit EscrowCompleted(id);
        _noteCompletion(j.taskType, j.worker);
    }

    /// @notice After the deadline with no deliverable at all, the payer gets
    ///         the locked funds back.
    function refundAfterTimeout(uint256 id) external {
        Job storage j = _jobs[id];
        if (j.state != State.Funded) revert BadState(id, j.state);
        if (msg.sender != j.payer) revert NotPayer(msg.sender);
        if (block.timestamp <= j.deadline) revert TooEarly(uint64(block.timestamp), j.deadline);
        uint256 remaining = j.totalLocked - j.releasedTotal;
        if (remaining > 0) token.safeTransfer(j.payer, remaining);
        j.state = State.Refunded;
        emit EscrowRefunded(id, remaining);
    }

    /// @notice Sweep-to-treasury: when the room for this job's taskType has
    ///         collapsed (the trail evaporated), the still-locked funds go
    ///         back to the payer (the treasury). Queen only.
    function collapseSweep(uint256 id) external onlyOwner {
        Job storage j = _jobs[id];
        if (j.state != State.Funded && j.state != State.Delivered && j.state != State.Disputed) {
            revert BadState(id, j.state);
        }
        if (address(nest) == address(0)) revert ZeroAddress();
        (INestView.Chamber memory chamber,) = nest.chamberOf(j.taskType);
        if (chamber.state != 2) revert NotCollapsed(j.taskType);
        uint256 remaining = j.totalLocked - j.releasedTotal;
        if (remaining > 0) token.safeTransfer(j.payer, remaining);
        j.state = State.Swept;
        emit EscrowSwept(id, remaining);
    }

    function escrowOf(uint256 id) external view returns (Job memory) {
        return _jobs[id];
    }

    function escrowCount() external view returns (uint256) {
        return _jobs.length;
    }

    function remainingLocked(uint256 id) external view returns (uint256) {
        Job storage j = _jobs[id];
        return j.totalLocked - j.releasedTotal;
    }

    function _noteCompletion(bytes32 taskType, address worker) internal {
        // Best-effort: a missing trail (or an unset escrow slot) must never
        // brick a release — the payment already happened.
        try trail.recordEscrowCompletion(taskType, worker) {} catch {}
    }
}
