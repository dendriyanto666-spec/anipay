// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Read-only view of Trail that Nest needs. Kept local so Trail and
///         Nest never import each other (no circular dependency).
interface ITrail {
    function effectiveStrength(bytes32 taskType, address merchant)
        external
        view
        returns (uint256);
    function bestMerchant(bytes32 taskType)
        external
        view
        returns (address merchant, uint256 strength);
    function trailPrice(bytes32 taskType) external view returns (uint256);
}

/// @title Nest — Galian (the nest digs itself)
/// @notice Feature 9 (the weapon) of anipay, half 2 of 2 (the other half is
///         Trail). The nest is a state machine of chambers, one per taskType:
///           Nursery  — a taskType seen but not yet proven: per-payment cap
///                       0.10 tUSD8, daily cap 1 tUSD8 (queen params).
///           Dug      — the trail for the taskType passed the dig threshold
///                       (default 5 proven-use points): the room exists, the
///                       cap rises to the queen max (1 tUSD8 / 5 tUSD8 per day)
///                       and the preferred merchant + median price are recorded.
///           Collapsed— the trail evaporated below the collapse threshold
///                       (default 2 points) or was slashed: the room is
///                       archived, the cap falls back to nursery. Anyone may
///                       trigger the collapse; a collapsed room can be dug
///                       again if its trail recovers.
///         There is no blueprint: structure is the history of usage. The queen
///         (owner) sets only global params and may dig / seal manually.
///         Chambers hold no funds in this build — the sweep-to-treasury rule
///         activates when escrow (feature 1) ships and rooms start holding
///         funds. Until then collapse archives state and reverts the cap.
/// @dev Shanghai-safe: no transient storage, no MCOPY.
contract Nest {
    // ---- types ----

    enum State {
        Nursery,
        Dug,
        Collapsed
    }

    struct Chamber {
        bytes32 taskType;
        address preferredMerchant;
        uint256 cap; // per-payment cap for this taskType (raw tUSD8, 6 decimals)
        uint256 dailyCap;
        uint256 priceMedian; // median settlement price when dug (raw tUSD8)
        State state;
        uint256 dugAt; // 0 if never dug
    }

    struct QueenParams {
        uint256 digThreshold; // proven-use points needed to dig (default 5)
        uint256 collapseThreshold; // below this a dug room collapses (default 2)
        uint256 nurseryPerPaymentCap; // 0.10 tUSD8
        uint256 nurseryDailyCap; // 1 tUSD8
        uint256 roomPerPaymentCap; // 1 tUSD8 (queen max)
        uint256 roomDailyCap; // 5 tUSD8
    }

    // ---- state ----

    ITrail public immutable trail;
    address public immutable owner;
    QueenParams public queen;

    mapping(bytes32 taskType => Chamber) public chambers;
    mapping(bytes32 taskType => bool) private _chamberSeen;
    bytes32[] private _taskTypes;

    // ---- events ----

    event ChamberFormed(bytes32 indexed taskType);
    event ChamberDug(
        bytes32 indexed taskType,
        address indexed merchant,
        uint256 cap,
        uint256 priceMedian,
        bool manual
    );
    event ChamberCollapsed(
        bytes32 indexed taskType,
        address indexed merchant,
        uint256 strengthAtCollapse,
        bool manual
    );
    event QueenParamsSet(
        uint256 digThreshold,
        uint256 collapseThreshold,
        uint256 nurseryPerPaymentCap,
        uint256 nurseryDailyCap,
        uint256 roomPerPaymentCap,
        uint256 roomDailyCap
    );

    // ---- errors ----

    error NotOwner(address caller);
    error ZeroAddress();
    error BadParams();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    constructor(address trail_) {
        if (trail_ == address(0)) revert ZeroAddress();
        trail = ITrail(trail_);
        owner = msg.sender;
        queen = QueenParams({
            digThreshold: 5,
            collapseThreshold: 2,
            nurseryPerPaymentCap: 100_000, // 0.10 tUSD8
            nurseryDailyCap: 1_000_000, // 1 tUSD8
            roomPerPaymentCap: 1_000_000, // 1 tUSD8
            roomDailyCap: 5_000_000 // 5 tUSD8
        });
    }

    // ---- queen (owner) ----

    function setQueenParams(QueenParams calldata p) external onlyOwner {
        if (p.digThreshold == 0 || p.collapseThreshold >= p.digThreshold) revert BadParams();
        if (
            p.nurseryPerPaymentCap == 0 || p.nurseryDailyCap == 0 ||
            p.roomPerPaymentCap == 0 || p.roomDailyCap == 0
        ) revert BadParams();
        if (p.nurseryPerPaymentCap > p.roomPerPaymentCap) revert BadParams();
        queen = p;
        emit QueenParamsSet(
            p.digThreshold,
            p.collapseThreshold,
            p.nurseryPerPaymentCap,
            p.nurseryDailyCap,
            p.roomPerPaymentCap,
            p.roomDailyCap
        );
    }

    /// @notice The queen digs a room by hand (override; the usual path is the
    ///         automatic checkDig called from Trail after an attestation).
    function digManually(bytes32 taskType, address merchant) external onlyOwner {
        _ensureChamber(taskType);
        Chamber storage c = chambers[taskType];
        c.state = State.Dug;
        c.preferredMerchant = merchant;
        c.cap = queen.roomPerPaymentCap;
        c.dailyCap = queen.roomDailyCap;
        c.priceMedian = trail.trailPrice(taskType);
        c.dugAt = block.timestamp;
        emit ChamberDug(taskType, merchant, c.cap, c.priceMedian, true);
    }

    /// @notice The queen seals a dug room by hand.
    function sealManually(bytes32 taskType) external onlyOwner {
        if (!_chamberSeen[taskType]) return;
        Chamber storage c = chambers[taskType];
        if (c.state != State.Dug) return;
        c.state = State.Collapsed;
        emit ChamberCollapsed(taskType, c.preferredMerchant, 0, true);
    }

    // ---- the dig / collapse rules (permissionless) ----

    /// @notice Dig the room for `taskType` if its best trail passed the dig
    ///         threshold. Called automatically by Trail after every attestation
    ///         and escrow completion, and by anyone directly. Never reverts on
    ///         a normal path — returns false when the conditions are not met.
    ///         A collapsed room can be dug again if its trail recovers.
    function checkDig(bytes32 taskType) external returns (bool) {
        _ensureChamber(taskType);
        Chamber storage c = chambers[taskType];
        if (c.state == State.Dug) return false;
        (address merchant, uint256 strength) = trail.bestMerchant(taskType);
        if (merchant == address(0) || strength < queen.digThreshold) return false;
        c.state = State.Dug;
        c.preferredMerchant = merchant;
        c.cap = queen.roomPerPaymentCap;
        c.dailyCap = queen.roomDailyCap;
        c.priceMedian = trail.trailPrice(taskType);
        c.dugAt = block.timestamp;
        emit ChamberDug(taskType, merchant, c.cap, c.priceMedian, false);
        return true;
    }

    /// @notice Collapse a dug room whose trail evaporated below the collapse
    ///         threshold (or was slashed to zero). Anyone may call it.
    ///         No funds are swept in this build — chambers hold no funds until
    ///         escrow (feature 1) ships; collapse archives the room and the
    ///         cap falls back to nursery (see capFor).
    function collapseIfWeak(bytes32 taskType) external returns (bool) {
        if (!_chamberSeen[taskType]) return false;
        Chamber storage c = chambers[taskType];
        if (c.state != State.Dug) return false;
        uint256 strength = trail.effectiveStrength(taskType, c.preferredMerchant);
        if (strength >= queen.collapseThreshold) return false;
        c.state = State.Collapsed;
        emit ChamberCollapsed(taskType, c.preferredMerchant, strength, false);
        return true;
    }

    // ---- reads ----

    /// @notice The effective per-payment / daily cap for a taskType: nursery
    ///         caps until the room is dug, room caps while dug, nursery caps
    ///         again after collapse. The relayer enforces this on top of the
    ///         agent policy caps.
    function capFor(bytes32 taskType) external view returns (uint256, uint256) {
        if (!_chamberSeen[taskType]) {
            return (queen.nurseryPerPaymentCap, queen.nurseryDailyCap);
        }
        Chamber storage c = chambers[taskType];
        if (c.state != State.Dug) {
            return (queen.nurseryPerPaymentCap, queen.nurseryDailyCap);
        }
        return (c.cap, c.dailyCap);
    }

    /// @notice Chamber + live effective strength (of the preferred merchant
    ///         when dug, else of the best merchant). For an unseen taskType
    ///         returns an empty chamber and strength 0.
    function chamberOf(bytes32 taskType)
        external
        view
        returns (Chamber memory chamber, uint256 strength)
    {
        if (!_chamberSeen[taskType]) {
            return (chamber, 0);
        }
        chamber = chambers[taskType];
        if (chamber.preferredMerchant != address(0)) {
            strength = trail.effectiveStrength(taskType, chamber.preferredMerchant);
        } else {
            (, strength) = trail.bestMerchant(taskType);
        }
    }

    function taskTypeCount() external view returns (uint256) {
        return _taskTypes.length;
    }

    function taskTypeAt(uint256 i) external view returns (bytes32) {
        return _taskTypes[i];
    }

    // ---- internals ----

    function _ensureChamber(bytes32 taskType) internal {
        if (_chamberSeen[taskType]) return;
        _chamberSeen[taskType] = true;
        _taskTypes.push(taskType);
        chambers[taskType] = Chamber({
            taskType: taskType,
            preferredMerchant: address(0),
            cap: queen.nurseryPerPaymentCap,
            dailyCap: queen.nurseryDailyCap,
            priceMedian: 0,
            state: State.Nursery,
            dugAt: 0
        });
        emit ChamberFormed(taskType);
    }
}
