// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title FortisToken ($FORTIS)
 * @notice The native utility token of the Fortis Network ecosystem.
 *
 * Total supply: 1,000,000,000 FORTIS (1 billion)
 *
 * Token allocation:
 * - 25% Ecosystem & Developer Grants (250M) — vested over 5 years
 * - 20% Public Sale / IDO (200M) — unlocked at TGE
 * - 20% Staking Rewards (200M) — emitted over 10 years
 * - 15% Team & Founders (150M) — 4-year vest, 1-year cliff
 * - 10% Treasury & Operations (100M) — governance controlled
 * - 5%  Advisors & Partners (50M) — 2-year vest, 6-month cliff
 * - 5%  Liquidity & Exchange Listings (50M) — unlocked at TGE
 *
 * Features:
 * - ERC-20 standard with burn capability
 * - EIP-2612 permit (gasless approvals)
 * - Deflationary via marketplace fee burns
 * - Owner can mint up to max supply for scheduled emissions only
 */
contract FortisToken is ERC20, ERC20Burnable, ERC20Permit, Ownable {
    uint256 public constant MAX_SUPPLY = 1_000_000_000 * 10 ** 18; // 1 billion
    uint256 public constant INITIAL_MINT = 250_000_000 * 10 ** 18; // 250M at TGE (Public Sale + Liquidity)

    uint256 public totalBurned;

    event TokensBurned(address indexed from, uint256 amount, uint256 totalBurned);

    constructor(address initialOwner)
        ERC20("Fortis", "FORTIS")
        ERC20Permit("Fortis")
        Ownable(initialOwner)
    {
        _mint(initialOwner, INITIAL_MINT);
    }

    /**
     * @notice Mint new tokens (for scheduled emissions only: staking rewards, grants, etc.)
     * @dev Cannot exceed MAX_SUPPLY. Only owner (governance multisig).
     */
    function mint(address to, uint256 amount) external onlyOwner {
        require(totalSupply() + amount <= MAX_SUPPLY, "Fortis: would exceed max supply");
        _mint(to, amount);
    }

    /**
     * @notice Burn tokens and track total burned (for deflationary mechanics).
     */
    function burn(uint256 amount) public override {
        super.burn(amount);
        totalBurned += amount;
        emit TokensBurned(msg.sender, amount, totalBurned);
    }

    /**
     * @notice Burn tokens from another account (with allowance) and track.
     */
    function burnFrom(address account, uint256 amount) public override {
        super.burnFrom(account, amount);
        totalBurned += amount;
        emit TokensBurned(account, amount, totalBurned);
    }

    /**
     * @notice View the circulating supply (total supply minus burned).
     */
    function circulatingSupply() external view returns (uint256) {
        return totalSupply();
    }

    /**
     * @notice View remaining mintable supply.
     */
    function remainingMintable() external view returns (uint256) {
        return MAX_SUPPLY - totalSupply();
    }
}
