// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ApprovalQueue — Ruang Takhta (feature 3)
/// @notice Tiered autonomy: small, routine payments flow on their own; a
///         payment that is big, or goes to a merchant the agent has never
///         paid before, stops at the throne — a human approves or rejects it
///         in one click, and the decision is on-chain (auditable). The
///         request stores only the hash of the signed authorization, so the
///         relayer never holds funds and the agent re-submits the exact same
///         authorization after approval; the order is single-use in anipay,
///         so an approval cannot be replayed.
/// @dev The relayer enforces this off-chain before submitting (it calls
///      needsApproval + approvalOf). The queen sets the threshold and may
///      require approval for a specific merchant.
contract ApprovalQueue {
    enum State {
        Pending,
        Approved,
        Rejected
    }

    struct Request {
        bytes32 orderId;
        address from;
        address merchant;
        uint256 amount;
        uint256 validAfter;
        uint256 validBefore;
        bytes32 authHash;
        uint64 requestedAt;
        State state;
    }

    address public immutable owner;
    address public relayer;

    uint256 public threshold;
    mapping(address merchant => bool) public requireApproval;
    mapping(address agent => mapping(address merchant => bool)) public seenMerchant;
    mapping(bytes32 authHash => bool) public approved;
    mapping(bytes32 authHash => uint256) public requestByHash;

    Request[] private _requests;

    event ApprovalRequested(
        uint256 indexed id, bytes32 indexed orderId, address indexed from, address merchant, uint256 amount
    );
    event ApprovalDecided(uint256 indexed id, State state);
    event ThresholdSet(uint256 threshold);
    event RequireApprovalSet(address indexed merchant, bool required);
    event MerchantSeen(address indexed agent, address indexed merchant);
    event RelayerSet(address indexed relayer);

    error NotOwner(address caller);
    error NotRelayer(address caller);
    error BadState(uint256 id, State state);
    error ZeroAddress();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    modifier onlyRelayerOrOwner() {
        if (msg.sender != relayer && msg.sender != owner) revert NotRelayer(msg.sender);
        _;
    }

    /// @param threshold_ per-payment amount above which approval is required
    ///        (raw tUSD8, 6 decimals). Default demo value: 0.50 tUSD8.
    constructor(uint256 threshold_) {
        owner = msg.sender;
        threshold = threshold_;
    }

    function setRelayer(address relayer_) external onlyOwner {
        if (relayer_ == address(0)) revert ZeroAddress();
        relayer = relayer_;
        emit RelayerSet(relayer_);
    }

    function setThreshold(uint256 threshold_) external onlyOwner {
        threshold = threshold_;
        emit ThresholdSet(threshold_);
    }

    function setRequireApproval(address merchant, bool required) external onlyOwner {
        requireApproval[merchant] = required;
        emit RequireApprovalSet(merchant, required);
    }

    /// @notice Seed a merchant the agent has already paid (migration: the
    ///         payment history lives in anipay, this queue starts empty).
    function seedSeen(address agent, address merchant) external onlyOwner {
        seenMerchant[agent][merchant] = true;
        emit MerchantSeen(agent, merchant);
    }

    /// @notice Record that a payment to `merchant` settled (relayer, best
    ///         effort after a successful relay). Future payments to a seen
    ///         merchant no longer need approval for being new.
    function noteSettled(address agent, address merchant) external onlyRelayerOrOwner {
        if (!seenMerchant[agent][merchant]) {
            seenMerchant[agent][merchant] = true;
            emit MerchantSeen(agent, merchant);
        }
    }

    /// @notice True when a payment needs a human: big amount, a merchant the
    ///         queen flagged for approval, or a merchant never paid before.
    function needsApproval(address agent, address merchant, uint256 amount) external view returns (bool) {
        if (amount > threshold) return true;
        if (requireApproval[merchant]) return true;
        if (!seenMerchant[agent][merchant]) return true;
        return false;
    }

    /// @notice File an approval request for a signed authorization. Idempotent
    ///         per auth hash: requesting twice returns the same request id.
    function requestApproval(
        bytes32 orderId,
        address from,
        address merchant,
        uint256 amount,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 authHash
    ) external returns (uint256 id) {
        uint256 stored = requestByHash[authHash];
        if (stored != 0) return stored - 1;
        id = _requests.length;
        _requests.push(
            Request({
                orderId: orderId,
                from: from,
                merchant: merchant,
                amount: amount,
                validAfter: validAfter,
                validBefore: validBefore,
                authHash: authHash,
                requestedAt: uint64(block.timestamp),
                state: State.Pending
            })
        );
        requestByHash[authHash] = id + 1; // +1 so 0 stays "none"
        emit ApprovalRequested(id, orderId, from, merchant, amount);
    }

    function approve(uint256 id) external onlyOwner {
        Request storage r = _requests[id];
        if (r.state != State.Pending) revert BadState(id, r.state);
        r.state = State.Approved;
        approved[r.authHash] = true;
        emit ApprovalDecided(id, State.Approved);
    }

    function reject(uint256 id) external onlyOwner {
        Request storage r = _requests[id];
        if (r.state != State.Pending) revert BadState(id, r.state);
        r.state = State.Rejected;
        emit ApprovalDecided(id, State.Rejected);
    }

    function approvalOf(bytes32 authHash) external view returns (bool) {
        return approved[authHash];
    }

    function requestOf(uint256 id) external view returns (Request memory) {
        return _requests[id];
    }

    function requestCount() external view returns (uint256) {
        return _requests.length;
    }

    function pendingIds() external view returns (uint256[] memory ids) {
        uint256 n = 0;
        for (uint256 i = 0; i < _requests.length; i++) {
            if (_requests[i].state == State.Pending) n++;
        }
        ids = new uint256[](n);
        uint256 j = 0;
        for (uint256 i = 0; i < _requests.length; i++) {
            if (_requests[i].state == State.Pending) ids[j++] = i;
        }
    }
}
