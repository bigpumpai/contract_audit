// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

struct CreateParams {
    string name;
    string symbol;
    uint256 maxMintCount;
    address uniswapV2Factory;
    address uniswapV2Router;
    address paymentToken;
    uint256 feeRateBps;
    address initialOwner;
    string metadata;
    address minter;
}

interface IUSDT {
    function balanceOf(address account) external view returns (uint256);

    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool);

    function transfer(address to, uint256 amount) external returns (bool);
}

interface IMintContract {
    function batchMint(address[] memory tos, uint256[] memory amounts) external;

    function createTokenDeterministicV2(
        CreateParams memory params,
        bytes32 salt
    ) external;
}

contract MinterManager {
    address public immutable owner;

    mapping(address => bool) public allowedCallers;

    constructor() {
        owner = msg.sender;

        allowedCallers[msg.sender] = true;
    }

    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner can call");
        _;
    }

    modifier onlyAllowed() {
        require(allowedCallers[msg.sender], "Not allowed");
        _;
    }

    function updateAllowedCaller(
        address[] memory callers,
        bool[] memory alloweds
    ) external onlyOwner {
        require(callers.length == alloweds.length, "Arrays length mismatch");

        for (uint256 i = 0; i < callers.length; i++) {
            require(callers[i] != address(0), "Invalid address");
            allowedCallers[callers[i]] = alloweds[i];
        }
    }

    function mint(
        address[][] memory tosArray,
        uint256[][] memory amountsArray,
        address[] memory mintContracts,
        address usdtToken,
        address usdtSource
    ) external onlyAllowed {
        require(
            tosArray.length == amountsArray.length,
            "Array length mismatch"
        );
        require(
            tosArray.length == mintContracts.length,
            "Contract length mismatch"
        );
        require(usdtToken != address(0), "Invalid USDT token");
        require(usdtSource != address(0), "Invalid USDT source");

        for (uint256 i = 0; i < mintContracts.length; i++) {
            require(mintContracts[i] != address(0), "Invalid mint contract");
            require(
                tosArray[i].length == amountsArray[i].length,
                "Length mismatch"
            );

            uint256 totalAmount = 0;
            for (uint256 j = 0; j < tosArray[i].length; j++) {
                totalAmount += amountsArray[i][j];
            }

            IUSDT(usdtToken).transferFrom(
                usdtSource,
                mintContracts[i],
                totalAmount
            );
            IMintContract(mintContracts[i]).batchMint(
                tosArray[i],
                amountsArray[i]
            );
        }
    }

    function create(
        CreateParams memory createParams,
        bytes32 salt,
        address mintContract
    ) external onlyAllowed {
        require(mintContract != address(0), "Invalid mint contract");
        IMintContract(mintContract).createTokenDeterministicV2(
            createParams,
            salt
        );
    }

    function withdrawUSDT(address usdtToken) external onlyOwner {
        uint256 balance = IUSDT(usdtToken).balanceOf(address(this));
        require(balance > 0, "No USDT balance");
        IUSDT(usdtToken).transfer(owner, balance);
    }

    function withdrawETH() external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No ETH balance");
        payable(owner).transfer(balance);
    }

    receive() external payable {}
}
