// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @notice EIP-3009 (USDC-style) signed transfers. tUSD8 on Aevum implements this.
interface IERC3009 {
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
}

/// @title anipay
/// @notice Gasless, capped stablecoin payments for AI agents on Aevum testnet.
///         Extends the starter kit's Checkout with an on-chain policy registry:
///         per-payment cap, daily cap, merchant allowlist, expiry and instant
///         revoke — so a leaked agent signing key cannot drain anything.
///         The kit's `isPaid` hole is closed: a payment is keyed by
///         keccak256(payer, orderId), so paying someone else's order with a
///         dust amount can no longer mark it paid.
/// @dev Shanghai-safe (evm_version shanghai): no transient storage, no MCOPY.
contract anipay {
    using SafeERC20 for IERC20;

    struct Payment {
        address payer;
        address merchant;
        uint64 paidAt;
        uint256 amount;
    }

    struct Policy {
        uint256 perPaymentCap; // max tUSD8 (raw, 6 decimals) per single payment
        uint256 dailyCap; // max tUSD8 (raw) per UTC day
        uint64 expiresAt; // 0 = never expires
        bool revoked;
        bool exists;
    }

    /// @dev EIP-3009 authorization fields, packed so the outer call stays stack-safe.
    struct Auth {
        bytes32 orderId;
        address from;
        uint256 amount;
        uint256 validAfter;
        uint256 validBefore;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    IERC20 public immutable token;
    address public immutable owner;

    mapping(address agent => Policy) public policies;
    mapping(address agent => mapping(address merchant => bool)) public merchantAllowed;
    mapping(address agent => mapping(uint256 day => uint256 spent)) public spentPerDay;
    mapping(bytes32 orderId => Payment) private _payments;
    mapping(bytes32 key => bool) private _paidKeys;

    uint256 public constant MAX_SIGNATURE_WINDOW = 1 hours;

    event Paid(bytes32 indexed orderId, address indexed payer, address indexed merchant, uint256 amount);
    event PolicySet(address indexed agent, uint256 perPaymentCap, uint256 dailyCap, uint64 expiresAt);
    event MerchantAllowed(address indexed agent, address indexed merchant, bool allowed);
    event Revoked(address indexed agent);
    event PolicyRestored(address indexed agent);

    error AlreadyPaid(bytes32 orderId, address payer);
    error ZeroAmount();
    error ZeroAddress();
    error NotOwner(address caller);
    error NoPolicy(address agent);
    error PolicyRevoked(address agent);
    error PolicyExpired(address agent, uint64 expiresAt);
    error MerchantNotAllowed(address agent, address merchant);
    error ExceedsPerPaymentCap(uint256 amount, uint256 cap);
    error ExceedsDailyCap(uint256 total, uint256 cap);
    error SignatureWindowTooLong(uint256 window);
    error SignatureExpired(uint256 validBefore);
    error SignatureNotYetValid(uint256 validAfter);

    constructor(IERC20 token_) {
        if (address(token_) == address(0)) revert ZeroAddress();
        token = token_;
        owner = msg.sender;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    /// @notice Set (or replace) an agent's spending policy. Resets revoked.
    function setPolicy(address agent, uint256 perPaymentCap, uint256 dailyCap, uint64 expiresAt)
        external
        onlyOwner
    {
        if (agent == address(0)) revert ZeroAddress();
        policies[agent] = Policy({
            perPaymentCap: perPaymentCap,
            dailyCap: dailyCap,
            expiresAt: expiresAt,
            revoked: false,
            exists: true
        });
        emit PolicySet(agent, perPaymentCap, dailyCap, expiresAt);
        emit PolicyRestored(agent);
    }

    function setMerchantAllowed(address agent, address merchant, bool allowed) external onlyOwner {
        if (agent == address(0) || merchant == address(0)) revert ZeroAddress();
        merchantAllowed[agent][merchant] = allowed;
        emit MerchantAllowed(agent, merchant, allowed);
    }

    /// @notice Instantly revoke an agent's spending power. Restore with setPolicy.
    function revoke(address agent) external onlyOwner {
        policies[agent].revoked = true;
        emit Revoked(agent);
    }

    /// @notice Pay for `orderId` to `merchant` with tokens approved to this contract.
    function pay(bytes32 orderId, address merchant, uint256 amount) external {
        _enforcePolicy(msg.sender, merchant, amount);
        _record(orderId, msg.sender, merchant, amount);
        token.safeTransferFrom(msg.sender, merchant, amount);
    }

    /// @notice Pay for `orderId` with an EIP-3009 `ReceiveWithAuthorization` signed by `from`.
    /// @dev The signed nonce must be `authorizationNonce(orderId)` and `to` must be this
    ///      contract. The signature window is capped at 1 hour by this contract.
    function payWithAuthorization(
        bytes32 orderId,
        address from,
        address merchant,
        uint256 amount,
        uint256 validAfter,
        uint256 validBefore,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        _enforcePolicy(from, merchant, amount);
        if (validBefore - validAfter > MAX_SIGNATURE_WINDOW) {
            revert SignatureWindowTooLong(validBefore - validAfter);
        }
        if (validBefore <= block.timestamp) revert SignatureExpired(validBefore);
        if (validAfter > block.timestamp) revert SignatureNotYetValid(validAfter);
        _record(orderId, from, merchant, amount);
        _receive(
            Auth({
                orderId: orderId,
                from: from,
                amount: amount,
                validAfter: validAfter,
                validBefore: validBefore,
                v: v,
                r: r,
                s: s
            })
        );
        token.safeTransfer(merchant, amount);
    }

    /// @notice EIP-3009 call, isolated so the 9-argument outer function stays stack-safe.
    function _receive(Auth memory a) private {
        IERC3009(address(token)).receiveWithAuthorization(
            a.from, address(this), a.amount, a.validAfter, a.validBefore, authorizationNonce(a.orderId), a.v, a.r, a.s
        );
    }

    /// @notice The EIP-3009 nonce a buyer must sign to pay `orderId` through this contract.
    function authorizationNonce(bytes32 orderId) public view returns (bytes32) {
        return keccak256(abi.encode(address(this), orderId));
    }

    function paymentOf(bytes32 orderId) external view returns (Payment memory) {
        return _payments[orderId];
    }

    /// @notice True only if THIS payer paid THIS order (keyed by payer + orderId).
    function isPaid(bytes32 orderId, address payer) external view returns (bool) {
        return _paidKeys[_paymentKey(payer, orderId)];
    }

    function policyOf(address agent) external view returns (Policy memory) {
        return policies[agent];
    }

    function spentToday(address agent) external view returns (uint256) {
        return spentPerDay[agent][block.timestamp / 1 days];
    }

    function _paymentKey(address payer, bytes32 orderId) internal pure returns (bytes32) {
        return keccak256(abi.encode(payer, orderId));
    }

    function _enforcePolicy(address agent, address merchant, uint256 amount) internal view {
        Policy memory p = policies[agent];
        if (!p.exists) revert NoPolicy(agent);
        if (p.revoked) revert PolicyRevoked(agent);
        if (p.expiresAt != 0 && block.timestamp > p.expiresAt) revert PolicyExpired(agent, p.expiresAt);
        if (!merchantAllowed[agent][merchant]) revert MerchantNotAllowed(agent, merchant);
        if (amount == 0) revert ZeroAmount();
        if (amount > p.perPaymentCap) revert ExceedsPerPaymentCap(amount, p.perPaymentCap);
        uint256 total = spentPerDay[agent][block.timestamp / 1 days] + amount;
        if (total > p.dailyCap) revert ExceedsDailyCap(total, p.dailyCap);
    }

    function _record(bytes32 orderId, address payer, address merchant, uint256 amount) private {
        bytes32 key = _paymentKey(payer, orderId);
        if (_paidKeys[key]) revert AlreadyPaid(orderId, payer);
        _paidKeys[key] = true;
        spentPerDay[payer][block.timestamp / 1 days] += amount;
        _payments[orderId] =
            Payment({payer: payer, merchant: merchant, paidAt: uint64(block.timestamp), amount: amount});
        emit Paid(orderId, payer, merchant, amount);
    }
}
