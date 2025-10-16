//SPDX-License-Identifier: MIT
pragma solidity 0.7.6;
pragma abicoder v2;

import "@openzeppelin/contracts/proxy/Clones.sol";
import "./405/Ownable.sol";
import "./NFT405.sol";
import "./CommonStructs.sol";

contract NFT405Clone is Ownable {
    address immutable tokenImplementation;
    
    mapping(address => uint256) private _allowed;

    modifier onlyAllowed() {
        require(_allowed[msg.sender] == 1, "Unauthorized.");
        _;
    }

    constructor() {
        tokenImplementation = address(new NFT405());
    }

    function _setAllowed(address account, uint256 status) external onlyOwner {
        require(status == 1 || status == 2, "Invalid status");
        _allowed[account] = status;
    }

    function createToken(
       CommonStructs.CreateToken memory createParams
    ) external onlyAllowed returns (address) {
        address clone = Clones.clone(tokenImplementation);
        NFT405(clone).initialize(
            createParams.conversionRate,
            createParams.nftName,
            createParams.nftTicker,
            createParams.nftSupply,
            createParams.tokenDecimals,
            createParams.uri,
            createParams.mintTo
        );

        return clone;
    }
}
