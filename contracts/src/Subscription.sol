// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Subscription — Ruang Lumbung (feature 5)
/// @notice Metered billing for agents: a merchant publishes a plan (price
///         per call, calls per period, period length, task type). An agent
///         subscribes once, then pays per call through the normal anipay
///         flow (EIP-3009, caps + allowlist still enforced) — the relayer
///         meters each call against the plan's quota and records it on-chain.
///         The agent can cancel any time; cancelling stops the meter, and
///         the subscription never holds funds (billing stays pay-per-call).
/// @dev Plans are permissionless templates: the trust is in the anipay
///      policy (the merchant must be allowlisted and the amount under the
///      caps), not in the plan itself. recordCall is relayer-gated and
///      idempotent per orderId.
contract Subscription {
    struct Plan {
        address merchant;
        uint256 pricePerCall; // raw tUSD8, 6 decimals
        uint256 callsPerPeriod;
        uint256 periodSeconds;
        bytes32 taskType;
        bool exists;
    }

    struct Sub {
        uint256 planId;
        address subscriber;
        uint256 callsUsed;
        uint64 periodStart;
        bool active;
    }

    address public immutable owner;
    address public relayer;

    Plan[] private _plans;
    Sub[] private _subs;
    mapping(bytes32 orderId => bool) public callRecorded;

    event PlanCreated(
        uint256 indexed id,
        address indexed merchant,
        uint256 pricePerCall,
        uint256 callsPerPeriod,
        uint256 periodSeconds
    );
    event Subscribed(uint256 indexed id, uint256 indexed planId, address indexed subscriber);
    event CallRecorded(uint256 indexed id, bytes32 indexed orderId, uint256 callsUsed);
    event SubscriptionCancelled(uint256 indexed id);
    event RelayerSet(address indexed relayer);

    error NotOwner(address caller);
    error NotRelayer(address caller);
    error NotSubscriber(address caller);
    error ZeroAddress();
    error ZeroAmount();
    error ZeroCalls();
    error ZeroPeriod();
    error UnknownPlan(uint256 id);
    error UnknownSub(uint256 id);
    error InactiveSub(uint256 id);
    error QuotaExceeded(uint256 id, uint256 callsPerPeriod);
    error AlreadyRecorded(bytes32 orderId);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    function setRelayer(address relayer_) external onlyOwner {
        if (relayer_ == address(0)) revert ZeroAddress();
        relayer = relayer_;
        emit RelayerSet(relayer_);
    }

    /// @notice Publish a metered plan for a merchant. Anyone may publish;
    ///         the anipay policy decides whether payments actually flow.
    function createPlan(
        address merchant,
        uint256 pricePerCall,
        uint256 callsPerPeriod,
        uint256 periodDays,
        bytes32 taskType
    ) external returns (uint256 id) {
        if (merchant == address(0)) revert ZeroAddress();
        if (pricePerCall == 0) revert ZeroAmount();
        if (callsPerPeriod == 0) revert ZeroCalls();
        if (periodDays == 0) revert ZeroPeriod();
        id = _plans.length;
        _plans.push(
            Plan({
                merchant: merchant,
                pricePerCall: pricePerCall,
                callsPerPeriod: callsPerPeriod,
                periodSeconds: periodDays * 1 days,
                taskType: taskType,
                exists: true
            })
        );
        emit PlanCreated(id, merchant, pricePerCall, callsPerPeriod, periodDays * 1 days);
    }

    /// @notice Subscribe to a plan. No upfront payment — billing is per call.
    function subscribe(uint256 planId) external returns (uint256 id) {
        if (planId >= _plans.length || !_plans[planId].exists) revert UnknownPlan(planId);
        id = _subs.length;
        _subs.push(
            Sub({
                planId: planId,
                subscriber: msg.sender,
                callsUsed: 0,
                periodStart: uint64(block.timestamp),
                active: true
            })
        );
        emit Subscribed(id, planId, msg.sender);
    }

    /// @notice Cancel any time. The meter stops; past calls stay recorded.
    function cancel(uint256 subId) external {
        Sub storage s = _subs[subId];
        if (s.subscriber == address(0)) revert UnknownSub(subId);
        if (msg.sender != s.subscriber) revert NotSubscriber(msg.sender);
        if (!s.active) revert InactiveSub(subId);
        s.active = false;
        emit SubscriptionCancelled(subId);
    }

    /// @notice Meter one settled call (relayer only, after a successful
    ///         anipay payment). Rolls the period over lazily when it expired.
    ///         Reverts on quota — the relayer checks first and refuses the
    ///         payment before money moves, so this is the backstop.
    function recordCall(uint256 subId, bytes32 orderId) external {
        if (msg.sender != relayer) revert NotRelayer(msg.sender);
        if (callRecorded[orderId]) revert AlreadyRecorded(orderId);
        Sub storage s = _subs[subId];
        if (s.subscriber == address(0)) revert UnknownSub(subId);
        if (!s.active) revert InactiveSub(subId);
        Plan storage p = _plans[s.planId];
        if (block.timestamp >= uint256(s.periodStart) + p.periodSeconds) {
            s.callsUsed = 0;
            s.periodStart = uint64(block.timestamp);
        }
        if (s.callsUsed >= p.callsPerPeriod) revert QuotaExceeded(subId, p.callsPerPeriod);
        s.callsUsed += 1;
        callRecorded[orderId] = true;
        emit CallRecorded(subId, orderId, s.callsUsed);
    }

    /// @notice Calls left in the current period (0 when inactive/expired-quota).
    function remainingCalls(uint256 subId) external view returns (uint256) {
        Sub storage s = _subs[subId];
        if (s.subscriber == address(0) || !s.active) return 0;
        Plan storage p = _plans[s.planId];
        if (block.timestamp >= uint256(s.periodStart) + p.periodSeconds) return p.callsPerPeriod;
        return p.callsPerPeriod - s.callsUsed;
    }

    function planOf(uint256 id) external view returns (Plan memory) {
        return _plans[id];
    }

    function subOf(uint256 id) external view returns (Sub memory) {
        return _subs[id];
    }

    function planCount() external view returns (uint256) {
        return _plans.length;
    }

    function subCount() external view returns (uint256) {
        return _subs.length;
    }
}
