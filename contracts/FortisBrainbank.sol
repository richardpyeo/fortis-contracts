// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title FortisBrainbank
 * @notice Escrow contract for Brainbank idea bounties.
 *
 * Flow:
 * 1. Idea creator deposits bounty into escrow
 * 2. Developer claims the idea and builds it
 * 3. Creator approves delivery → funds released to developer
 * 4. If dispute → admin can resolve
 *
 * Fee: 10% on bounty payout (7% treasury, 3% burned)
 */
contract FortisBrainbank is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable fortisToken;
    address public treasury;

    uint256 public constant FEE_BPS = 1000;        // 10% total
    uint256 public constant BURN_BPS = 300;          // 3% burned
    uint256 public constant TREASURY_BPS = 700;      // 7% to treasury
    uint256 public constant BPS_DENOMINATOR = 10000;

    enum IdeaStatus { Open, Claimed, Delivered, Completed, Disputed, Cancelled }

    struct Idea {
        address creator;
        address developer;
        uint256 bounty;
        IdeaStatus status;
        uint256 createdAt;
        uint256 deadline;
    }

    mapping(uint256 => Idea) public ideas;
    uint256 public nextIdeaId = 1;
    uint256 public totalBountiesPaid;

    event IdeaCreated(uint256 indexed ideaId, address indexed creator, uint256 bounty);
    event IdeaClaimed(uint256 indexed ideaId, address indexed developer);
    event IdeaDelivered(uint256 indexed ideaId);
    event IdeaCompleted(uint256 indexed ideaId, uint256 developerPayout, uint256 fee);
    event IdeaCancelled(uint256 indexed ideaId, uint256 refund);
    event IdeaDisputed(uint256 indexed ideaId);

    constructor(address _fortisToken, address _treasury, address _owner)
        Ownable(_owner)
    {
        fortisToken = IERC20(_fortisToken);
        treasury = _treasury;
    }

    /**
     * @notice Create a new idea with a bounty. Bounty is held in escrow.
     */
    function createIdea(uint256 bounty, uint256 deadline) external nonReentrant returns (uint256) {
        require(bounty > 0, "Bounty must be > 0");
        require(deadline > block.timestamp, "Deadline must be in future");

        fortisToken.safeTransferFrom(msg.sender, address(this), bounty);

        uint256 ideaId = nextIdeaId++;
        ideas[ideaId] = Idea({
            creator: msg.sender,
            developer: address(0),
            bounty: bounty,
            status: IdeaStatus.Open,
            createdAt: block.timestamp,
            deadline: deadline
        });

        emit IdeaCreated(ideaId, msg.sender, bounty);
        return ideaId;
    }

    /**
     * @notice Developer claims an idea to work on it.
     */
    function claimIdea(uint256 ideaId) external {
        Idea storage idea = ideas[ideaId];
        require(idea.status == IdeaStatus.Open, "Not open");
        require(block.timestamp < idea.deadline, "Deadline passed");

        idea.developer = msg.sender;
        idea.status = IdeaStatus.Claimed;

        emit IdeaClaimed(ideaId, msg.sender);
    }

    /**
     * @notice Developer marks the idea as delivered.
     */
    function markDelivered(uint256 ideaId) external {
        Idea storage idea = ideas[ideaId];
        require(msg.sender == idea.developer, "Not developer");
        require(idea.status == IdeaStatus.Claimed, "Not claimed");

        idea.status = IdeaStatus.Delivered;
        emit IdeaDelivered(ideaId);
    }

    /**
     * @notice Creator approves delivery and releases the bounty.
     */
    function approveDelivery(uint256 ideaId) external nonReentrant {
        Idea storage idea = ideas[ideaId];
        require(msg.sender == idea.creator, "Not creator");
        require(idea.status == IdeaStatus.Delivered, "Not delivered");

        uint256 bounty = idea.bounty;
        uint256 burnAmount = (bounty * BURN_BPS) / BPS_DENOMINATOR;
        uint256 treasuryAmount = (bounty * TREASURY_BPS) / BPS_DENOMINATOR;
        uint256 developerPayout = bounty - burnAmount - treasuryAmount;

        idea.status = IdeaStatus.Completed;

        fortisToken.safeTransfer(idea.developer, developerPayout);
        fortisToken.safeTransfer(treasury, treasuryAmount);
        fortisToken.safeTransfer(address(0xdead), burnAmount);

        totalBountiesPaid += bounty;

        emit IdeaCompleted(ideaId, developerPayout, burnAmount + treasuryAmount);
    }

    /**
     * @notice Creator cancels an open (unclaimed) idea and gets refunded.
     */
    function cancelIdea(uint256 ideaId) external nonReentrant {
        Idea storage idea = ideas[ideaId];
        require(msg.sender == idea.creator, "Not creator");
        require(idea.status == IdeaStatus.Open, "Not open");

        idea.status = IdeaStatus.Cancelled;
        fortisToken.safeTransfer(idea.creator, idea.bounty);

        emit IdeaCancelled(ideaId, idea.bounty);
    }

    /**
     * @notice Raise a dispute (creator or developer).
     */
    function raiseDispute(uint256 ideaId) external {
        Idea storage idea = ideas[ideaId];
        require(
            msg.sender == idea.creator || msg.sender == idea.developer,
            "Not involved"
        );
        require(
            idea.status == IdeaStatus.Claimed || idea.status == IdeaStatus.Delivered,
            "Cannot dispute"
        );

        idea.status = IdeaStatus.Disputed;
        emit IdeaDisputed(ideaId);
    }

    /**
     * @notice Admin resolves a dispute. Can split bounty between creator and developer.
     */
    function resolveDispute(
        uint256 ideaId,
        uint256 creatorShare,
        uint256 developerShare
    ) external onlyOwner nonReentrant {
        Idea storage idea = ideas[ideaId];
        require(idea.status == IdeaStatus.Disputed, "Not disputed");
        require(creatorShare + developerShare == idea.bounty, "Shares must equal bounty");

        idea.status = IdeaStatus.Completed;

        if (creatorShare > 0) {
            fortisToken.safeTransfer(idea.creator, creatorShare);
        }
        if (developerShare > 0) {
            fortisToken.safeTransfer(idea.developer, developerShare);
        }
    }

    /**
     * @notice Update treasury address.
     */
    function setTreasury(address _treasury) external onlyOwner {
        treasury = _treasury;
    }
}
