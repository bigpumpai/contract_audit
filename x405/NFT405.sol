//SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "./405/ERC405.sol";

contract NFT405 is ERC405 {
    bool private initialized;

    uint256 public constant MODE_NORMAL = 0;
    uint256 public constant MODE_TRANSFER_RESTRICTED = 1;
    uint256 public _mode;
    address private _poolState;

    constructor() ERC405("", "", 6, 1) {}

    modifier onlyPool() {
        require(msg.sender != address(0) && _poolState != address(0) && msg.sender == _poolState, "Unauthorized.");
        _;
    }

    function initialize(
        uint256 _initialConversionRate,
        string memory _name,
        string memory _symbol,
        uint256 _inscriptionSupply,
        uint256 _decimals,
        string memory _uri,
        address mintTo
    ) public {
        require(!initialized, "NFT405 Already initialized");
        require(mintTo != address(0), "Invalid mintTo");
        
        initialized = true;
        _poolState = mintTo;

        ERC405.initialize(
            _initialConversionRate,
            _name,
            _symbol,
            _inscriptionSupply,
            _decimals,
            _uri
        );
        ERC405.safeMint(mintTo, _inscriptionSupply);
        _mode = MODE_TRANSFER_RESTRICTED;
    }

    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 amount
    ) internal virtual override {
        ERC405._beforeTokenTransfer(from, to, amount);
        // only allow poolState to transfer
        if (msg.sender != _poolState) {
            require(_mode != MODE_TRANSFER_RESTRICTED, 'MODE_TRANSFER_RESTRICTED: Can not transfer at current mode!');
        }
    }
    
    // only allow poolState to set mode
    function setMode(uint256 v) public onlyPool {
        if (_mode != MODE_NORMAL) {
            _mode = v;
        }
    }
}
