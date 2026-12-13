// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title PauseGuard — Ruang Pengawas, the brake (feature 4)
/// @notice The fail-safe direction only: the machine may PAUSE (the relayer,
///         when its anomaly rules trip), but only the human (queen) may
///         UNPAUSE. The relayer refuses to submit any payment for a paused
///         agent. The hard on-chain stop stays the anipay policy revoke;
///         this guard is the fast, reversible brake on the gasless path.
/// @dev The relayer address is set by the queen after deploy.
contract PauseGuard {
    address public immutable owner;
    address public relayer;

    mapping(address agent => bool) private _paused;
    mapping(address agent => string) private _reason;
    mapping(address agent => uint64) private _pausedAt;
    mapping(address agent => address) private _pausedBy;

    event Paused(address indexed agent, string reason, address indexed by);
    event Unpaused(address indexed agent, address indexed by);
    event RelayerSet(address indexed relayer);

    error NotOwner(address caller);
    error NotRelayer(address caller);
    error ZeroAddress();
    error AlreadyPaused(address agent);
    error NotPaused(address agent);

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

    /// @notice The human pauses an agent (reason is recorded on-chain).
    function pause(address agent, string calldata reason) external onlyOwner {
        if (_paused[agent]) revert AlreadyPaused(agent);
        _setPaused(agent, reason, msg.sender);
    }

    /// @notice The human releases the brake. Only the human can do this.
    function unpause(address agent) external onlyOwner {
        if (!_paused[agent]) revert NotPaused(agent);
        _paused[agent] = false;
        _reason[agent] = "";
        emit Unpaused(agent, msg.sender);
    }

    /// @notice The relayer's anomaly rules trip: pause the agent NOW, with
    ///         the reason on-chain. The relayer can never unpause.
    function autoPause(address agent, string calldata reason) external {
        if (msg.sender != relayer) revert NotRelayer(msg.sender);
        if (_paused[agent]) return; // idempotent
        _setPaused(agent, reason, msg.sender);
    }

    function paused(address agent) external view returns (bool) {
        return _paused[agent];
    }

    function pauseInfo(address agent)
        external
        view
        returns (bool isPaused, string memory reason, uint64 pausedAt, address pausedBy)
    {
        return (_paused[agent], _reason[agent], _pausedAt[agent], _pausedBy[agent]);
    }

    function _setPaused(address agent, string memory reason, address by) internal {
        _paused[agent] = true;
        _reason[agent] = reason;
        _pausedAt[agent] = uint64(block.timestamp);
        _pausedBy[agent] = by;
        emit Paused(agent, reason, by);
    }
}
