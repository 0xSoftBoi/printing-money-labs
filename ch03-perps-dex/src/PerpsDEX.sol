// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title  PerpsDEX — VULNERABLE
/// @dev    The house is the counterparty to every trade.
///         BUG: funding rate paid by longs to shorts is never collected
///         from losers — it's minted from thin air, draining the protocol.
///         Also: liquidation threshold lets positions go negative,
///         leaving bad debt the protocol absorbs silently.
contract PerpsDEX {
    address public owner;

    struct Position {
        address trader;
        bool    isLong;
        uint256 collateral;  // in ETH
        uint256 size;        // notional in ETH
        uint256 entryPrice;  // 18-decimal USD price
        uint256 openedAt;
    }

    mapping(uint256 => Position) public positions;
    uint256 public nextId;

    uint256 public totalLongSize;
    uint256 public totalShortSize;
    uint256 public protocolCollateral;

    // BUG: funding rate accrues but is never actually collected from positions
    // It's just emitted as an event — losers don't pay, winners still get paid
    uint256 public fundingRate = 1e14; // 0.01% per hour
    uint256 public lastFundingTime;

    // Mock price oracle — owner controlled
    uint256 public price = 2000e18; // $2000 ETH

    event PositionOpened(uint256 indexed id, address trader, bool isLong, uint256 size);
    event PositionClosed(uint256 indexed id, uint256 pnl, bool profit);
    event FundingPaid(uint256 longsPaid, uint256 shortsReceived);
    event Liquidated(uint256 indexed id);

    constructor() payable {
        owner = msg.sender;
        protocolCollateral = msg.value;
        lastFundingTime    = block.timestamp;
    }

    function setPrice(uint256 _price) external {
        require(msg.sender == owner, "not owner");
        price = _price;
    }

    function openPosition(bool isLong, uint256 leverage) external payable {
        require(msg.value > 0, "no collateral");
        require(leverage >= 1 && leverage <= 20, "bad leverage");

        uint256 size = msg.value * leverage;
        uint256 id   = nextId++;

        positions[id] = Position({
            trader:     msg.sender,
            isLong:     isLong,
            collateral: msg.value,
            size:       size,
            entryPrice: price,
            openedAt:   block.timestamp
        });

        if (isLong) totalLongSize  += size;
        else        totalShortSize += size;

        emit PositionOpened(id, msg.sender, isLong, size);
    }

    function closePosition(uint256 id) external {
        Position storage pos = positions[id];
        require(pos.trader == msg.sender, "not your position");

        int256 pnl = _computePnl(pos);
        delete positions[id];

        if (pos.isLong) totalLongSize  -= pos.size;
        else            totalShortSize -= pos.size;

        uint256 payout;
        if (pnl >= 0) {
            payout = pos.collateral + uint256(pnl);
            // BUG: pays winners from protocol collateral without checking solvency
            protocolCollateral -= uint256(pnl);
        } else {
            uint256 loss = uint256(-pnl);
            payout = loss >= pos.collateral ? 0 : pos.collateral - loss;
            protocolCollateral += loss < pos.collateral ? loss : pos.collateral;
        }

        if (payout > 0) payable(msg.sender).transfer(payout);
        emit PositionClosed(id, payout, pnl >= 0);
    }

    /// BUG: funding is emitted as an event but never deducted from positions
    function settleFunding() external {
        uint256 elapsed   = block.timestamp - lastFundingTime;
        uint256 funding   = (totalLongSize * fundingRate * elapsed) / (1 hours * 1e18);
        lastFundingTime   = block.timestamp;
        // Missing: actually deduct from long positions and credit to shorts
        emit FundingPaid(funding, funding);
    }

    function _computePnl(Position storage pos) internal view returns (int256) {
        int256 priceDelta = int256(price) - int256(pos.entryPrice);
        int256 pnl = (int256(pos.size) * priceDelta) / int256(pos.entryPrice);
        return pos.isLong ? pnl : -pnl;
    }

    function liquidate(uint256 id) external {
        Position storage pos = positions[id];
        require(pos.trader != address(0), "no position");
        int256 pnl = _computePnl(pos);
        // BUG: liquidation threshold is 0 — only liquidates after collateral
        // is fully wiped out, allowing bad debt to accumulate
        require(pnl < 0 && uint256(-pnl) >= pos.collateral, "not liquidatable");
        delete positions[id];
        emit Liquidated(id);
    }

    receive() external payable { protocolCollateral += msg.value; }
}
