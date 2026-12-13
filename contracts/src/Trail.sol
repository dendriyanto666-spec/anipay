// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {anipay} from "./anipay.sol";

/// @notice The Nest digs itself when a trail passes a threshold; it only needs
///         to be told when to check. Kept as a local interface so Trail and
///         Nest never import each other (no circular dependency).
interface INest {
    function checkDig(bytes32 taskType) external returns (bool);
}

/// @title Trail — Jejak Teruji (proven-use pheromone trails)
/// @notice Feature 9 (the weapon) of anipay, half 1 of 2 (the other half is Nest).
///         A trail is a (taskType -> merchant) tunnel. Its strength counts
///         PROVEN downstream consumption, not raw payment volume:
///           1. An agent pays a merchant (anipay, gasless EIP-3009).
///           2. The payment is noted on-chain (noteSettlement) — the tunnel is
///              formed, strength still 0. Settlement amounts feed trailPrice.
///           3. The merchant's output is recorded (recordReceipt, bound to the
///              real settled payment via its orderId).
///           4. A downstream consumer that actually uses that output signs an
///              EIP-712 ConsumptionAttestation (bound to its own identity + job).
///              Each DISTINCT consumer adds +1 dig point to the trail.
///         Wash trading is mitigated two ways: one point per distinct consumer
///         per trail, and a merchant can never attest its own output.
///         Strength evaporates lazily (halves every halvingPeriod, default 7
///         days, computed from block.timestamp at read time — no keeper).
///         A dispute or a failed delivery slashes the trail to zero instantly.
/// @dev Shanghai-safe: no transient storage, no MCOPY. taskType is
///      caller-asserted (it is not part of the anipay payment record); the
///      payment itself is verified on-chain, and the dig gate is protected by
///      distinct-consumer attestations, so a mislabeled taskType can only
///      pollute the registry, never dig a room by itself.
contract Trail is EIP712 {
    // ---- types ----

    struct TrailInfo {
        uint256 rawPoints; // dig points before decay (attestations + escrow)
        uint256 lastUpdate; // decay clock starts here
        uint256 distinctConsumers; // distinct consumers who contributed
        uint256 settlements; // verified settlements noted for this trail
        uint256[] recentAmounts; // last <= MAX_RECENT_AMOUNTS settlement amounts
        bool exists;
    }

    struct Receipt {
        bytes32 taskType;
        address merchant;
        address payer;
        uint256 amount;
        bytes32 outputHash;
        bytes32 jobId;
        bool exists;
    }

    // ---- constants ----

    uint256 public constant DIG_POINTS_PER_ATTESTATION = 1;
    uint256 public constant DIG_POINTS_PER_ESCROW_COMPLETION = 3;
    uint256 public constant MAX_RECENT_AMOUNTS = 5;
    uint256 public constant DEFAULT_HALVING_PERIOD = 7 days;

    bytes32 public constant ATTEST_TYPEHASH = keccak256(
        "ConsumptionAttestation(address consumer,bytes32 receiptId,bytes32 consumerJob,uint256 nonce,uint256 deadline)"
    );

    // ---- immutables / state ----

    anipay public immutable payments;
    address public immutable owner;

    address public nest;
    address public escrow; // feature 1 (escrow) calls recordEscrowCompletion when it ships
    uint256 public halvingPeriod = DEFAULT_HALVING_PERIOD;

    mapping(bytes32 taskType => mapping(address merchant => TrailInfo)) public trails;
    mapping(bytes32 taskType => address[]) private _merchantsByTask;
    mapping(bytes32 taskType => mapping(address merchant => bool)) private _merchantListed;
    mapping(bytes32 trailKey => mapping(address consumer => bool)) public hasContributed;
    mapping(address consumer => uint256) public attestationNonce;
    mapping(bytes32 receiptId => Receipt) public receipts;
    mapping(bytes32 orderId => bool) public settlementNoted;

    // ---- events ----

    event SettlementNoted(
        bytes32 indexed taskType,
        address indexed merchant,
        address indexed payer,
        uint256 amount,
        bytes32 orderId
    );
    event ReceiptRecorded(
        bytes32 indexed receiptId,
        bytes32 indexed taskType,
        address indexed merchant,
        address payer,
        bytes32 outputHash,
        bytes32 jobId
    );
    event AttestationAccepted(
        bytes32 indexed receiptId,
        bytes32 indexed taskType,
        address indexed merchant,
        address consumer,
        bytes32 consumerJob,
        uint256 newRawPoints
    );
    event EscrowCompletionRecorded(
        bytes32 indexed taskType, address indexed merchant, uint256 newRawPoints
    );
    event TrailSlashed(bytes32 indexed taskType, address indexed merchant);
    event NestSet(address indexed nest);
    event EscrowSet(address indexed escrow);
    event HalvingPeriodSet(uint256 halvingPeriod);

    // ---- errors ----

    error NotOwner(address caller);
    error NotAuthorized(address caller);
    error NotPaid(bytes32 orderId, address payer);
    error PaymentMismatch(bytes32 orderId);
    error AlreadyNoted(bytes32 orderId);
    error ReceiptExists(bytes32 receiptId);
    error ReceiptUnknown(bytes32 receiptId);
    error NotReceiptParty(address caller);
    error AttestationExpired(uint256 deadline);
    error BadNonce(address consumer, uint256 expected, uint256 got);
    error BadSignature(address consumer);
    error SelfAttestation(address merchant);
    error AlreadyContributed(address consumer);
    error UnknownTrail(bytes32 taskType, address merchant);
    error ZeroAddress();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    constructor(address anipay_) EIP712("Trail", "1") {
        if (anipay_ == address(0)) revert ZeroAddress();
        payments = anipay(anipay_);
        owner = msg.sender;
    }

    // ---- admin (queen) ----

    function setNest(address nest_) external onlyOwner {
        if (nest_ == address(0)) revert ZeroAddress();
        nest = nest_;
        emit NestSet(nest_);
    }

    function setEscrow(address escrow_) external onlyOwner {
        escrow = escrow_;
        emit EscrowSet(escrow_);
    }

    function setHalvingPeriod(uint256 halvingPeriod_) external onlyOwner {
        halvingPeriod = halvingPeriod_;
        emit HalvingPeriodSet(halvingPeriod_);
    }

    function DOMAIN_SEPARATOR() external view returns (bytes32) {
        return _domainSeparatorV4();
    }

    // ---- step 1: a settled payment forms the tunnel ----

    /// @notice Note a settled anipay payment as a trail deposit for `taskType`.
    ///         Verifies the payment on-chain (isPaid + paymentOf match) and is
    ///         idempotent — calling it twice for the same orderId is a no-op,
    ///         so the relayer and the agent may both call it safely.
    ///         Adds NO strength: strength comes only from proven consumption.
    function noteSettlement(
        bytes32 taskType,
        address merchant,
        address payer,
        uint256 amount,
        bytes32 orderId
    ) external {
        if (settlementNoted[orderId]) return; // idempotent
        if (!payments.isPaid(orderId, payer)) revert NotPaid(orderId, payer);
        anipay.Payment memory p = payments.paymentOf(orderId);
        if (p.payer != payer || p.merchant != merchant || p.amount != amount) {
            revert PaymentMismatch(orderId);
        }
        settlementNoted[orderId] = true;
        TrailInfo storage t = trails[taskType][merchant];
        if (!t.exists) {
            t.exists = true;
            t.lastUpdate = block.timestamp;
            _merchantsByTask[taskType].push(merchant);
            _merchantListed[taskType][merchant] = true;
        }
        if (t.recentAmounts.length == MAX_RECENT_AMOUNTS) {
            // FIFO: drop the oldest settlement amount.
            for (uint256 i = 0; i < MAX_RECENT_AMOUNTS - 1; i++) {
                t.recentAmounts[i] = t.recentAmounts[i + 1];
            }
            t.recentAmounts[MAX_RECENT_AMOUNTS - 1] = amount;
        } else {
            t.recentAmounts.push(amount);
        }
        t.settlements += 1;
        emit SettlementNoted(taskType, merchant, payer, amount, orderId);
    }

    // ---- step 2: the merchant's output is recorded ----

    /// @notice Record that a settled payment produced an output (hash) for a job.
    ///         Only the payer or the merchant of that payment may record it.
    ///         Returns the receipt id downstream consumers attest against.
    function recordReceipt(
        bytes32 taskType,
        bytes32 orderId,
        bytes32 outputHash,
        bytes32 jobId
    ) external returns (bytes32 receiptId) {
        anipay.Payment memory p = payments.paymentOf(orderId);
        if (p.amount == 0) revert NotPaid(orderId, address(0));
        if (msg.sender != p.payer && msg.sender != p.merchant) {
            revert NotReceiptParty(msg.sender);
        }
        receiptId = keccak256(abi.encode(taskType, p.merchant, p.payer, outputHash, jobId));
        if (receipts[receiptId].exists) revert ReceiptExists(receiptId);
        receipts[receiptId] = Receipt({
            taskType: taskType,
            merchant: p.merchant,
            payer: p.payer,
            amount: p.amount,
            outputHash: outputHash,
            jobId: jobId,
            exists: true
        });
        emit ReceiptRecorded(receiptId, taskType, p.merchant, p.payer, outputHash, jobId);
    }

    // ---- step 3: proven downstream consumption strengthens the trail ----

    /// @notice Accept a signed ConsumptionAttestation. The consumer proves it
    ///         used the receipt's output in its own job (consumerJob). One
    ///         point per DISTINCT consumer per trail — the same consumer
    ///         attesting ten receipts of the same trail still counts once.
    ///         After the point lands, the Nest is asked (best-effort) whether
    ///         the trail now passes the dig threshold.
    function attestConsumption(
        address consumer,
        bytes32 receiptId,
        bytes32 consumerJob,
        uint256 nonce,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        if (block.timestamp > deadline) revert AttestationExpired(deadline);
        if (nonce != attestationNonce[consumer]) {
            revert BadNonce(consumer, attestationNonce[consumer], nonce);
        }
        Receipt storage rc = receipts[receiptId];
        if (!rc.exists) revert ReceiptUnknown(receiptId);
        if (consumer == rc.merchant) revert SelfAttestation(rc.merchant);

        bytes32 digest = _hashTypedDataV4(
            keccak256(
                abi.encode(ATTEST_TYPEHASH, consumer, receiptId, consumerJob, nonce, deadline)
            )
        );
        if (ECDSA.recover(digest, v, r, s) != consumer) revert BadSignature(consumer);

        bytes32 trailKey = _trailKey(rc.taskType, rc.merchant);
        if (hasContributed[trailKey][consumer]) revert AlreadyContributed(consumer);

        attestationNonce[consumer] += 1;
        hasContributed[trailKey][consumer] = true;
        TrailInfo storage t = trails[rc.taskType][rc.merchant];
        t.rawPoints += DIG_POINTS_PER_ATTESTATION;
        t.distinctConsumers += 1;
        t.lastUpdate = block.timestamp;
        emit AttestationAccepted(
            receiptId, rc.taskType, rc.merchant, consumer, consumerJob, t.rawPoints
        );

        if (nest != address(0)) {
            // Best-effort: a Nest failure must never brick an attestation.
            try INest(nest).checkDig(rc.taskType) {} catch {}
        }
    }

    /// @notice A completed escrow (feature 1) is worth 3 dig points. Until the
    ///         escrow contract ships, only the queen (owner) may call this —
    ///         the demo uses it to simulate one completed escrow.
    function recordEscrowCompletion(bytes32 taskType, address merchant) external {
        if (msg.sender != owner && msg.sender != escrow) {
            revert NotAuthorized(msg.sender);
        }
        TrailInfo storage t = trails[taskType][merchant];
        if (!t.exists) revert UnknownTrail(taskType, merchant);
        t.rawPoints += DIG_POINTS_PER_ESCROW_COMPLETION;
        t.lastUpdate = block.timestamp;
        emit EscrowCompletionRecorded(taskType, merchant, t.rawPoints);
        if (nest != address(0)) {
            try INest(nest).checkDig(taskType) {} catch {}
        }
    }

    /// @notice Instant collapse: a dispute or failed delivery zeroes the trail.
    ///         The Nest collapses the room separately via collapseIfWeak.
    function slashTrail(bytes32 taskType, address merchant) external onlyOwner {
        TrailInfo storage t = trails[taskType][merchant];
        if (!t.exists) revert UnknownTrail(taskType, merchant);
        t.rawPoints = 0;
        t.lastUpdate = block.timestamp;
        emit TrailSlashed(taskType, merchant);
    }

    // ---- reads ----

    /// @notice Effective strength with lazy evaporation: raw points halve every
    ///         full halvingPeriod since the last point change. No keeper needed.
    function effectiveStrength(bytes32 taskType, address merchant)
        public
        view
        returns (uint256)
    {
        TrailInfo storage t = trails[taskType][merchant];
        if (!t.exists || t.rawPoints == 0) return 0;
        uint256 halvings = (block.timestamp - t.lastUpdate) / halvingPeriod;
        if (halvings >= 255) return 0;
        return t.rawPoints >> halvings;
    }

    /// @notice The merchant with the strongest live trail for a taskType.
    function bestMerchant(bytes32 taskType)
        public
        view
        returns (address merchant, uint256 strength)
    {
        address[] storage list = _merchantsByTask[taskType];
        uint256 best = 0;
        for (uint256 i = 0; i < list.length; i++) {
            uint256 s = effectiveStrength(taskType, list[i]);
            if (s > best) {
                best = s;
                merchant = list[i];
            }
        }
        strength = best;
    }

    /// @notice Median of the best merchant's last settlement amounts.
    function trailPrice(bytes32 taskType) public view returns (uint256) {
        (address merchant, ) = bestMerchant(taskType);
        if (merchant == address(0)) return 0;
        TrailInfo storage t = trails[taskType][merchant];
        uint256 n = t.recentAmounts.length;
        if (n == 0) return 0;
        uint256[] memory sorted = new uint256[](n);
        for (uint256 i = 0; i < n; i++) sorted[i] = t.recentAmounts[i];
        // Insertion sort (n <= 5).
        for (uint256 i = 1; i < n; i++) {
            uint256 key = sorted[i];
            uint256 j = i;
            while (j > 0 && sorted[j - 1] > key) {
                sorted[j] = sorted[j - 1];
                j--;
            }
            sorted[j] = key;
        }
        if (n % 2 == 1) return sorted[n / 2];
        return (sorted[n / 2 - 1] + sorted[n / 2]) / 2;
    }

    function merchantsFor(bytes32 taskType) external view returns (address[] memory) {
        return _merchantsByTask[taskType];
    }

    function merchantListed(bytes32 taskType, address merchant) external view returns (bool) {
        return _merchantListed[taskType][merchant];
    }

    function _trailKey(bytes32 taskType, address merchant) internal pure returns (bytes32) {
        return keccak256(abi.encode(taskType, merchant));
    }
}
