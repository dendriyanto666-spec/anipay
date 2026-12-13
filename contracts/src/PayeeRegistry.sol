// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title PayeeRegistry — Ruang Penjaga (feature 2)
/// @notice Confirmation of Payee, on-chain, in our own contract (the QDay
///         ERC-8004 registry is still internal testing and the docs tell
///         builders to keep the name→address mapping in their own contract).
///         Anyone registers their own address with a name + business type +
///         website (self-attestation); the queen verifies merchants she has
///         checked and flags suspicious ones. Agents resolve a name BEFORE
///         signing, so a typo'd address or an impersonator is caught before
///         money moves. The relayer warns (never silently passes) when the
///         merchant of a payment is unknown or unverified.
/// @dev Names are first-come, first-served, exact-match. The queen may seed
///      known merchants (registerFor) for the demo.
contract PayeeRegistry {
    struct Payee {
        address addr;
        string name;
        string businessType;
        string website;
        bool verified;
        bool flagged;
        string flagReason;
        bool exists;
    }

    address public immutable owner;

    mapping(address => Payee) private _payees;
    mapping(string => address) private _byName;
    address[] private _registered;

    event Registered(address indexed addr, string name, string businessType, string website);
    event Verified(address indexed addr, bool verified);
    event Flagged(address indexed addr, bool flagged, string reason);

    error NotOwner(address caller);
    error ZeroAddress();
    error EmptyName();
    error NameTaken(string name);
    error UnknownPayee(address addr);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    /// @notice Register your own address under a name.
    function register(string calldata name, string calldata businessType, string calldata website)
        external
        returns (address)
    {
        return _register(msg.sender, name, businessType, website);
    }

    /// @notice The queen seeds a known merchant (demo / migration only).
    function registerFor(
        address who,
        string calldata name,
        string calldata businessType,
        string calldata website
    ) external onlyOwner returns (address) {
        return _register(who, name, businessType, website);
    }

    function _register(address who, string memory name, string memory businessType, string memory website)
        internal
        returns (address)
    {
        if (who == address(0)) revert ZeroAddress();
        if (bytes(name).length == 0) revert EmptyName();
        address takenBy = _byName[name];
        if (takenBy != address(0) && takenBy != who) revert NameTaken(name);
        bool isNew = !_payees[who].exists;
        if (isNew) _registered.push(who);
        _payees[who] = Payee({
            addr: who,
            name: name,
            businessType: businessType,
            website: website,
            verified: _payees[who].verified,
            flagged: _payees[who].flagged,
            flagReason: _payees[who].flagReason,
            exists: true
        });
        _byName[name] = who;
        emit Registered(who, name, businessType, website);
        return who;
    }

    /// @notice Mark a merchant verified (the queen checked it) or un-verify it.
    function verify(address who, bool verified) external onlyOwner {
        if (!_payees[who].exists) revert UnknownPayee(who);
        _payees[who].verified = verified;
        emit Verified(who, verified);
    }

    /// @notice Flag a merchant as suspicious (keeps the record, warns payers).
    function flag(address who, bool flagged, string calldata reason) external onlyOwner {
        if (!_payees[who].exists) revert UnknownPayee(who);
        _payees[who].flagged = flagged;
        _payees[who].flagReason = reason;
        emit Flagged(who, flagged, reason);
    }

    /// @notice Resolve a name to an address (address(0) when unknown).
    function resolve(string calldata name) external view returns (address) {
        return _byName[name];
    }

    function lookup(address who) external view returns (Payee memory) {
        return _payees[who];
    }

    function isKnown(address who) external view returns (bool) {
        return _payees[who].exists;
    }

    function isVerified(address who) external view returns (bool) {
        return _payees[who].exists && _payees[who].verified && !_payees[who].flagged;
    }

    function registeredCount() external view returns (uint256) {
        return _registered.length;
    }

    function registeredAt(uint256 i) external view returns (address) {
        return _registered[i];
    }
}
