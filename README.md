# Fortis Network Smart Contracts

Solidity smart contracts powering the Fortis Network ecosystem.

## Contracts

### FortisToken.sol
ERC-20 token with burn capability and EIP-2612 permit.
- Total supply: 1,000,000,000 $FORTIS
- Initial mint: 250,000,000 (Public Sale + Liquidity)
- Remaining minted via scheduled emissions (staking, grants)
- Burn tracking for deflationary mechanics

### FortisMarketplace.sol
App marketplace payment processor.
- 15% commission (10% treasury, 5% burned)
- One-time and subscription payments
- Revenue splits for Brainbank partnerships
- License management (access gating)

### FortisBrainbank.sol
Bounty escrow for the idea marketplace.
- Idea creation with bounty deposit
- Developer claiming and delivery flow
- Creator approval releases funds
- 10% fee (7% treasury, 3% burned)
- Dispute resolution mechanism

### FortisVesting.sol
Token vesting for team, advisors, and grants.
- Configurable cliff and linear vesting
- Multiple beneficiaries
- Revocable schedules (for employee departures)
- View vested/releasable amounts

## Deployment

Contracts are designed for Ethereum mainnet (or Base/Arbitrum L2).
When Fortis L1 launches, token will migrate from ERC-20 to native.

## Dependencies

- OpenZeppelin Contracts v5.x
- Solidity ^0.8.20

## Audit Status

**Not yet audited.** Smart contract audit required before mainnet deployment.

## License

MIT
