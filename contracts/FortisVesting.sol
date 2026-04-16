// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title FortisVesting
 * @notice Token vesting for team, advisors, and ecosystem grants.
 *
 * Supports:
 * - Cliff period (tokens locked until cliff ends)
 * - Linear vesting after cliff
 * - Multiple beneficiaries
 * - Revocable by owner (for employee departures)
 */
contract FortisVesting is Ownable {
    using SafeERC20 for IERC20;

    IERC20 public immutable fortisToken;

    struct VestingSchedule {
        address beneficiary;
        uint256 totalAmount;
        uint256 released;
        uint256 startTime;
        uint256 cliffDuration;
        uint256 vestingDuration;
        bool revocable;
        bool revoked;
    }

    mapping(uint256 => VestingSchedule) public schedules;
    uint256 public nextScheduleId = 1;
    uint256 public totalVesting;

    event ScheduleCreated(uint256 indexed scheduleId, address indexed beneficiary, uint256 amount);
    event TokensReleased(uint256 indexed scheduleId, address indexed beneficiary, uint256 amount);
    event ScheduleRevoked(uint256 indexed scheduleId, uint256 refund);

    constructor(address _fortisToken, address _owner) Ownable(_owner) {
        fortisToken = IERC20(_fortisToken);
    }

    /**
     * @notice Create a vesting schedule.
     * @param beneficiary Who receives the tokens
     * @param amount Total tokens to vest
     * @param cliffDuration Seconds until first tokens unlock
     * @param vestingDuration Total seconds for full vesting (including cliff)
     * @param revocable Can the schedule be revoked by owner?
     */
    function createSchedule(
        address beneficiary,
        uint256 amount,
        uint256 cliffDuration,
        uint256 vestingDuration,
        bool revocable
    ) external onlyOwner returns (uint256) {
        require(beneficiary != address(0), "Zero address");
        require(amount > 0, "Amount must be > 0");
        require(vestingDuration > 0, "Duration must be > 0");
        require(vestingDuration >= cliffDuration, "Cliff > duration");

        fortisToken.safeTransferFrom(msg.sender, address(this), amount);

        uint256 scheduleId = nextScheduleId++;
        schedules[scheduleId] = VestingSchedule({
            beneficiary: beneficiary,
            totalAmount: amount,
            released: 0,
            startTime: block.timestamp,
            cliffDuration: cliffDuration,
            vestingDuration: vestingDuration,
            revocable: revocable,
            revoked: false
        });

        totalVesting += amount;
        emit ScheduleCreated(scheduleId, beneficiary, amount);
        return scheduleId;
    }

    /**
     * @notice Release vested tokens to the beneficiary.
     */
    function release(uint256 scheduleId) external {
        VestingSchedule storage schedule = schedules[scheduleId];
        require(!schedule.revoked, "Schedule revoked");

        uint256 vested = _vestedAmount(schedule);
        uint256 releasable = vested - schedule.released;
        require(releasable > 0, "Nothing to release");

        schedule.released += releasable;
        fortisToken.safeTransfer(schedule.beneficiary, releasable);

        emit TokensReleased(scheduleId, schedule.beneficiary, releasable);
    }

    /**
     * @notice Revoke a vesting schedule (owner only, if revocable).
     * Unreleased tokens returned to owner. Already vested tokens sent to beneficiary.
     */
    function revoke(uint256 scheduleId) external onlyOwner {
        VestingSchedule storage schedule = schedules[scheduleId];
        require(schedule.revocable, "Not revocable");
        require(!schedule.revoked, "Already revoked");

        uint256 vested = _vestedAmount(schedule);
        uint256 releasable = vested - schedule.released;
        uint256 refund = schedule.totalAmount - vested;

        schedule.revoked = true;

        if (releasable > 0) {
            schedule.released += releasable;
            fortisToken.safeTransfer(schedule.beneficiary, releasable);
        }
        if (refund > 0) {
            fortisToken.safeTransfer(owner(), refund);
        }

        emit ScheduleRevoked(scheduleId, refund);
    }

    /**
     * @notice View how many tokens are currently vested for a schedule.
     */
    function vestedAmount(uint256 scheduleId) external view returns (uint256) {
        return _vestedAmount(schedules[scheduleId]);
    }

    /**
     * @notice View how many tokens are releasable right now.
     */
    function releasableAmount(uint256 scheduleId) external view returns (uint256) {
        VestingSchedule storage schedule = schedules[scheduleId];
        if (schedule.revoked) return 0;
        return _vestedAmount(schedule) - schedule.released;
    }

    function _vestedAmount(VestingSchedule storage schedule) internal view returns (uint256) {
        if (block.timestamp < schedule.startTime + schedule.cliffDuration) {
            return 0; // Still in cliff period
        }

        uint256 elapsed = block.timestamp - schedule.startTime;
        if (elapsed >= schedule.vestingDuration) {
            return schedule.totalAmount; // Fully vested
        }

        return (schedule.totalAmount * elapsed) / schedule.vestingDuration;
    }
}
