//SPDX-License-Identifier: MIT
pragma solidity 0.8.28;


import "./utils/Clones.sol";
import "./405/Ownable.sol";
import "./NFT405.sol";
import "./CommonStructs.sol";

contract CloneFactory is Ownable {
    address immutable tokenImplementation;
    
    mapping(address => uint256) private _allowed;

    event TokenCreated(address indexed token, address indexed creator, bool isVanity);
    event VanitySuffixUpdated(string newSuffix);
    event VanityFeeUpdated(uint256 newFee);

    modifier onlyAllowed() {
        require(_allowed[msg.sender] == 1, "Unauthorized.");
        _;
    }

    constructor() {
        tokenImplementation = address(new NFT405());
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

    function createVanityToken(
        CommonStructs.CreateToken memory createParams,
        bytes32 salt,
        address _feeAddress,
        uint256 _vanityFee,
        string memory _vanitySuffix
    ) external payable onlyAllowed returns (address) {
        require(msg.value >= _vanityFee, "Insufficient fee");
        require(_feeAddress != address(0), "Invalid feeAddress");
        
        address predictedAddress = Clones.predictDeterministicAddress(
            tokenImplementation,
            salt,
            address(this)
        );
        require(_checkAddressSuffix(predictedAddress, _vanitySuffix), "Invalid salt");
      
        address clone = Clones.cloneDeterministic(tokenImplementation, salt);
        
        NFT405(clone).initialize(
            createParams.conversionRate,
            createParams.nftName,
            createParams.nftTicker,
            createParams.nftSupply,
            createParams.tokenDecimals,
            createParams.uri,
            createParams.mintTo
        );
        
        (bool success, ) = payable(address(_feeAddress)).call{value: msg.value}("");
        
        require(success, "Fee transfer failed");
        
        emit TokenCreated(clone, msg.sender, true);
        
        return clone;
    }
    
    function _setAllowed(address account, uint256 status) external onlyOwner {
        require(status == 1 || status == 2, "Invalid status");
        _allowed[account] = status;
    }

    function _checkAddressSuffix(address addr, string memory suffix) internal pure returns (bool) {
        bytes memory suffixBytes = bytes(suffix);
        if (suffixBytes.length == 0) return true;
        
        uint256 addrInt = uint256(uint160(addr));
        
        for (uint256 i = 0; i < suffixBytes.length; i++) {
            uint256 shift = (suffixBytes.length - 1 - i) * 4;
            uint256 nibble = (addrInt >> shift) & 0xf;
            
            bytes1 addrChar = nibble < 10 ? 
                bytes1(uint8(0x30 + nibble)) :      // 0-9
                bytes1(uint8(0x61 + nibble - 10));  // a-f
                
            bytes1 suffixChar = suffixBytes[i];
            
            if (suffixChar >= 0x41 && suffixChar <= 0x5A) {
                suffixChar = bytes1(uint8(suffixChar) + 32);
            }
            
            if (addrChar != suffixChar) {
                return false;
            }
        }
        
        return true;
    }
}
