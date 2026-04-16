// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title FortisMarketplace
 * @notice Handles app payments, subscription management, and commission splits.
 *
 * Fee structure:
 * - 15% marketplace commission on all transactions
 *   - 10% to treasury
 *   - 5% burned (deflationary)
 *
 * Supports:
 * - One-time payments
 * - Subscription payments
 * - Revenue splits (for Brainbank idea partnerships)
 */
contract FortisMarketplace is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable fortisToken;
    address public treasury;

    uint256 public constant COMMISSION_BPS = 1500;  // 15% total
    uint256 public constant BURN_BPS = 500;          // 5% burned
    uint256 public constant TREASURY_BPS = 1000;     // 10% to treasury
    uint256 public constant BPS_DENOMINATOR = 10000;

    struct App {
        address developer;
        uint256 price;
        bool isSubscription;
        uint256 subscriptionPeriod; // in seconds (e.g. 30 days = 2592000)
        bool active;
    }

    struct License {
        uint256 appId;
        uint256 expiresAt;
        bool active;
    }

    struct RevenueSplit {
        address[] recipients;
        uint256[] shares; // in BPS (must sum to BPS_DENOMINATOR - COMMISSION_BPS)
    }

    mapping(uint256 => App) public apps;
    mapping(address => mapping(uint256 => License)) public licenses;
    mapping(uint256 => RevenueSplit) public revenueSplits;

    uint256 public nextAppId = 1;
    uint256 public totalVolume;
    uint256 public totalBurned;

    event AppRegistered(uint256 indexed appId, address indexed developer, uint256 price, bool isSubscription);
    event PaymentProcessed(uint256 indexed appId, address indexed buyer, uint256 amount, uint256 commission, uint256 burned);
    event LicenseGranted(uint256 indexed appId, address indexed user, uint256 expiresAt);
    event RevenueSplitSet(uint256 indexed appId, address[] recipients, uint256[] shares);

    constructor(address _fortisToken, address _treasury, address _owner)
        Ownable(_owner)
    {
        fortisToken = IERC20(_fortisToken);
        treasury = _treasury;
    }

    /**
     * @notice Register a new app on the marketplace.
     */
    function registerApp(
        uint256 price,
        bool isSubscription,
        uint256 subscriptionPeriod
    ) external returns (uint256) {
        uint256 appId = nextAppId++;
        apps[appId] = App({
            developer: msg.sender,
            price: price,
            isSubscription: isSubscription,
            subscriptionPeriod: subscriptionPeriod,
            active: true
        });

        emit AppRegistered(appId, msg.sender, price, isSubscription);
        return appId;
    }

    /**
     * @notice Purchase an app or renew a subscription.
     */
    function purchase(uint256 appId) external nonReentrant {
        App storage app = apps[appId];
        require(app.active, "App not active");
        require(app.price > 0, "App is free");

        uint256 amount = app.price;
        uint256 burnAmount = (amount * BURN_BPS) / BPS_DENOMINATOR;
        uint256 treasuryAmount = (amount * TREASURY_BPS) / BPS_DENOMINATOR;
        uint256 developerAmount = amount - burnAmount - treasuryAmount;

        // Transfer from buyer
        fortisToken.safeTransferFrom(msg.sender, address(this), amount);

        // Check for revenue splits (Brainbank partnerships)
        RevenueSplit storage split = revenueSplits[appId];
        if (split.recipients.length > 0) {
            _distributeWithSplit(appId, developerAmount, split);
        } else {
            fortisToken.safeTransfer(app.developer, developerAmount);
        }

        // Treasury
        fortisToken.safeTransfer(treasury, treasuryAmount);

        // Burn
        // Note: requires the token contract to have a burn function
        // For simplicity, we send to dead address
        fortisToken.safeTransfer(address(0xdead), burnAmount);

        // Grant license
        uint256 expiresAt = 0;
        if (app.isSubscription) {
            License storage existing = licenses[msg.sender][appId];
            uint256 startFrom = (existing.active && existing.expiresAt > block.timestamp)
                ? existing.expiresAt
                : block.timestamp;
            expiresAt = startFrom + app.subscriptionPeriod;
        }

        licenses[msg.sender][appId] = License({
            appId: appId,
            expiresAt: expiresAt,
            active: true
        });

        totalVolume += amount;
        totalBurned += burnAmount;

        emit PaymentProcessed(appId, msg.sender, amount, treasuryAmount + burnAmount, burnAmount);
        emit LicenseGranted(appId, msg.sender, expiresAt);
    }

    /**
     * @notice Check if a user has a valid license for an app.
     */
    function hasValidLicense(address user, uint256 appId) external view returns (bool) {
        License storage lic = licenses[user][appId];
        if (!lic.active) return false;
        if (lic.expiresAt == 0) return true; // one-time purchase
        return lic.expiresAt > block.timestamp;
    }

    /**
     * @notice Set a revenue split for a Brainbank app (idea creator + developer).
     * @dev Shares must sum to (BPS_DENOMINATOR - COMMISSION_BPS).
     */
    function setRevenueSplit(
        uint256 appId,
        address[] calldata recipients,
        uint256[] calldata shares
    ) external {
        require(msg.sender == apps[appId].developer || msg.sender == owner(), "Not authorized");
        require(recipients.length == shares.length, "Length mismatch");

        uint256 totalShares = 0;
        for (uint256 i = 0; i < shares.length; i++) {
            totalShares += shares[i];
        }
        require(totalShares == BPS_DENOMINATOR - COMMISSION_BPS, "Shares must sum to 8500 BPS");

        revenueSplits[appId] = RevenueSplit({ recipients: recipients, shares: shares });
        emit RevenueSplitSet(appId, recipients, shares);
    }

    /**
     * @notice Update treasury address.
     */
    function setTreasury(address _treasury) external onlyOwner {
        treasury = _treasury;
    }

    /**
     * @notice Deactivate an app.
     */
    function deactivateApp(uint256 appId) external {
        require(msg.sender == apps[appId].developer || msg.sender == owner(), "Not authorized");
        apps[appId].active = false;
    }

    /**
     * @notice Update app price.
     */
    function updateAppPrice(uint256 appId, uint256 newPrice) external {
        require(msg.sender == apps[appId].developer, "Not developer");
        apps[appId].price = newPrice;
    }

    // ============================================
    // INTERNAL
    // ============================================

    function _distributeWithSplit(
        uint256,
        uint256 amount,
        RevenueSplit storage split
    ) internal {
        for (uint256 i = 0; i < split.recipients.length; i++) {
            uint256 share = (amount * split.shares[i]) / (BPS_DENOMINATOR - COMMISSION_BPS);
            fortisToken.safeTransfer(split.recipients[i], share);
        }
    }
}
