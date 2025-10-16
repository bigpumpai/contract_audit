// SPDX-License-Identifier: MIT
pragma solidity 0.7.6;

import "@openzeppelin/contracts/introspection/IERC165.sol";
import "@openzeppelin/contracts/math/SafeMath.sol";
import "./IERC405.sol";
import "./ERC20.sol";
import "./ERC1155.sol";
import "./Ownable.sol";

abstract contract ERC405 is ERC20, ERC1155, Ownable {
    using SafeMath for uint256;
    uint256 private _conversionRate;
    uint256 private _inscriptionTotalSupply;
    uint256 private _inscriptionTotalMinted;
    uint256 public constant _nftId = 405;
    uint256 public constant buyTaxRate = 0;
    uint256 public constant sellTaxRate = 0;

    event Burn(address from, uint256 amount, uint256 when);
    event TransferData(bytes data);

    constructor(
        string memory _name,
        string memory _symbol,
        uint256 _decimals,
        uint256 initialSupply
    ) ERC20(_name, _symbol, _decimals, initialSupply) {}

    function initialize(
        uint256 _initialConversionRate,
        string memory _name,
        string memory _symbol,
        uint256 _inscriptionSupply,
        uint256 _decimals,
        string memory _uri
    ) internal {
        ERC20._initialize(
            _name,
            _symbol,
            _decimals,
            _initialConversionRate.mul(_inscriptionSupply)
        );
        _conversionRate = _initialConversionRate;
        _inscriptionTotalSupply = _inscriptionSupply;
        ERC1155.setURI(_uri);
    }

    function onERC1155Received(
        address,
        address,
        uint256,
        uint256,
        bytes memory
    ) external pure returns (bytes4) {
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(
        address,
        address,
        uint256[] memory,
        uint256[] memory,
        bytes memory
    ) external pure returns (bytes4) {
        return this.onERC1155BatchReceived.selector;
    }

    function totalMinted() public view returns (uint256) {
        return _inscriptionTotalMinted;
    }

    function _getFullDecimals() internal view returns (uint256) {
        return 10 ** ERC20.decimals;
    }

    function safeMint(address to, uint256 amount) internal virtual {
        require(
            totalMinted().add(amount) <= _inscriptionTotalSupply,
            "Total Supply Exceeded."
        );
        _inscriptionTotalMinted = _inscriptionTotalMinted.add(amount);
        ERC1155.mint(to, _nftId, amount);
        ERC20.mint(to, amount.mul(_conversionRate).mul(_getFullDecimals()));
    }

    function transfer(address recipient, uint256 amount) public returns (bool) {
        require(ERC20.balanceOf(msg.sender) >= amount, "Insufficient Balance.");
        _beforeTokenTransfer(msg.sender, recipient, amount);
        ERC20._transfer(msg.sender, recipient, amount);
        _checkAndTransferNFT(msg.sender, recipient);
        return true;
    }

    function transferFrom(
        address sender,
        address recipient,
        uint256 amount
    ) public returns (bool) {
        _beforeTokenTransfer(sender, recipient, amount);
        ERC20._transferFrom(sender, recipient, amount);
        _checkAndTransferNFT(sender, recipient);
        return true;
    }

    function safeTransferFrom(
        address from,
        address to,
        uint256 id,
        uint256 value,
        bytes calldata data
    ) public {
        uint256 transferAmount = value.mul(_conversionRate).mul(
            _getFullDecimals()
        );
        _beforeTokenTransfer(from, to, transferAmount);
        ERC1155._safeTransferFrom(from, to, id, value);
        ERC20._transfer(from, to, transferAmount);
        emit TransferData(data);
    }

    function safeBatchTransferFrom(
        address from,
        address to,
        uint256[] calldata ids,
        uint256[] calldata values,
        bytes calldata data
    ) public {
        require(ids.length <= 1 && ids[0] == _nftId, "Insufficient Balance.");
        uint256 transferAmount = values[0].mul(_conversionRate).mul(
            _getFullDecimals()
        );
        _beforeTokenTransfer(from, to, transferAmount);
        ERC1155._safeBatchTransferFrom(from, to, ids, values);
        ERC20._transfer(from, to, transferAmount);
        emit TransferData(data);
    }

    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 amount
    ) internal virtual {}

    function _checkAndTransferNFT(
        address sender,
        address receiver
    ) internal returns (bool) {
        uint256 _nftSenderBalance = ERC1155.balanceOf(sender, _nftId);
        uint256 _erc20TokenSenderBalance = ERC20.balanceOf(sender);

        uint256 _nftReceiverBalance = ERC1155.balanceOf(receiver, _nftId);
        uint256 _erc20TokenReceiverBalance = ERC20.balanceOf(receiver);

        uint256 _expectedSenderNFT = _erc20TokenSenderBalance
            .div(_conversionRate)
            .div(_getFullDecimals());
        uint256 _expectedReceiverNFT = _erc20TokenReceiverBalance
            .div(_conversionRate)
            .div(_getFullDecimals());

        if (_expectedSenderNFT < _nftSenderBalance) {
            uint256 _senderMinusNFT = _nftSenderBalance.sub(_expectedSenderNFT);
            ERC1155._transferFrom(
                sender,
                address(this),
                _nftId,
                _senderMinusNFT
            );
        }
        if (_expectedReceiverNFT > _nftReceiverBalance) {
            uint256 _receiverAddNFT = _expectedReceiverNFT -
                _nftReceiverBalance;
            uint256 _nftThisBalance = ERC1155.balanceOf(address(this), _nftId);

            require(
                _nftThisBalance >= _receiverAddNFT,
                "ERC405: Insufficient NFT reserve"
            );

            ERC1155._transferFrom(
                address(this),
                receiver,
                _nftId,
                _receiverAddNFT
            );
        }
        return true;
    }

    function _burn(uint256 amount) internal virtual {
        require(ERC20.balanceOf(msg.sender) >= amount, "Insufficient Balance.");
        _beforeTokenTransfer(msg.sender, address(0), amount);
        ERC20._transfer(msg.sender, address(0), amount);

        uint256 _nftSenderBalance = ERC1155.balanceOf(msg.sender, _nftId);
        uint256 _erc20TokenSenderBalance = ERC20.balanceOf(msg.sender);

        uint256 _expectedSenderNFT = _erc20TokenSenderBalance
            .div(_conversionRate)
            .div(_getFullDecimals());

        if (_expectedSenderNFT < _nftSenderBalance) {
            ERC1155._transferFrom(
                msg.sender,
                address(this),
                _nftId,
                _nftSenderBalance.sub(_expectedSenderNFT)
            );
        }

        emit Burn(msg.sender, amount, block.timestamp);
    }

    function supportsInterface(
        bytes4 interfaceId
    ) public view virtual returns (bool) {
        return
            interfaceId == type(IERC405).interfaceId ||
            interfaceId == type(IERC165).interfaceId;
    }
}
