//SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

contract CommonStructs {
    struct Pool {
        uint256 poolId;
        address creator;
        address tokenAddress;
        uint256 tokenDecimals;
        string nftName;
        string nftTicker;
        string uri;
        string nftDescription;
        uint256 conversionRate;
        uint256 tokenSupply;
        uint256 tokenBalance;
        uint256 ethBalance;
        uint256 nftPrice;
        uint256 feeRate;
        uint256 mintable;
        uint256 lpAmount;
        uint256 time;
    }

    struct PoolParams {
        string nftName;
        string nftTicker;
        string nftDescription;
        uint256 supplyId;
        uint256 nftPrice;
        string uri;
        uint256 feeRate;
    }

    struct Trade {
        uint256 poolId;
        address trader;
        address sender;
        address tokenAddress;
        string tokenName;
        string tokenTicker;
        string tokenUri;
        uint256 quoteAmount;
        uint256 baseAmount;
        uint256 fee;
        uint256 side; // 1 buy sell 2
        uint256 poolEthBalance;
        uint256 poolTokenBalance;
        uint256 time;
    }

    struct LiquidityParams {
        address token0;
        address token1;
        uint160 sqrtPriceX96;
        uint256 amount0Desired;
        uint256 amount1Desired;
    }

    struct TradeParams {
        uint256 tokens;
        uint256 updatedEthBalance;
        uint256 updatedTokenBalance;
        uint256 totalFee;
        uint256 privateFee;
        uint256 creatorFee;
        uint256 leftAmount;
    }

    struct Deposit {
        uint256 tokenId;
        address token;
        address eth;
    }

    struct CreateToken {
        uint256 conversionRate;
        string nftName;
        string nftTicker;
        uint256 nftSupply; 
        uint256 tokenDecimals;
        string uri;
        address mintTo;
    }

    struct TradeResult {
        uint256 tokens;
        uint256 updatedEthBalance;
        uint256 updatedTokenBalance;
        uint256 totalFee;
        uint256 privateFee;
        uint256 creatorFee;
        uint256 leftAmount;
    }

    struct PoolUpdateParams {
        uint256 updatedEthBalance;
        uint256 updatedTokenBalance;
        uint256 privateFee;
        uint256 creatorFee;
        uint256 leftAmount;
        uint256 tokens;
        uint256 side;
    }

}
