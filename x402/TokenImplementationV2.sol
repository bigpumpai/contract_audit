// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.4.0
pragma solidity ^0.8.26;

import {ERC20Upgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import {ERC20BurnableUpgradeable} from "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20BurnableUpgradeable.sol";
import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {EIP712Upgradeable} from "@openzeppelin/contracts-upgradeable/utils/cryptography/EIP712Upgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

using SafeERC20 for IERC20;

// Uniswap V2 interfaces
interface IUniswapV2Factory {
    function createPair(address tokenA, address tokenB) external returns (address pair);
    function getPair(address tokenA, address tokenB) external view returns (address pair);
}

interface IUniswapV2Router02 {
    function factory() external pure returns (address);
    function WETH() external pure returns (address);
    
    function addLiquidity(
        address tokenA,
        address tokenB,
        uint amountADesired,
        uint amountBDesired,
        uint amountAMin,
        uint amountBMin,
        address to,
        uint deadline
    ) external returns (uint amountA, uint amountB, uint liquidity);
}

interface IUniswapV2Pair {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);
}

contract TokenImplementationV2 is 
    Initializable,
    ERC20Upgradeable, 
    ERC20BurnableUpgradeable, 
    AccessControlUpgradeable, 
    EIP712Upgradeable, 
    OwnableUpgradeable 
{
    /// @notice The error thrown when the array length mismatch
    error ArrayLengthMismatch();
    /// @notice The error thrown when the tx hash has already been minted
    error AlreadyMinted(address to, bytes32 txHash);
    /// @notice The error thrown when the mint count exceeds the maximum mint count
    error MaxMintCountExceeded();
    /// @notice The error thrown when mint after deployed to swap
    error AlreadyLaunched();

    // --- EIP-3009 specific errors ---
    error AuthorizationStateInvalid(address authorizer, bytes32 nonce); // used or canceled
    error AuthorizationExpired(uint256 nowTime, uint256 validBefore);
    error AuthorizationNotYetValid(uint256 nowTime, uint256 validAfter);
    error InvalidSigner(address signer, address expected);
    error InvalidRecipient(address to);

    // --- EIP-3009 events ---
    event AuthorizationUsed(address indexed authorizer, bytes32 indexed nonce);
    event AuthorizationCanceled(address indexed authorizer, bytes32 indexed nonce);

    // --- EIP-3009 typehashes (per spec) ---
    bytes32 private constant _TRANSFER_WITH_AUTHORIZATION_TYPEHASH = keccak256(
        "TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );

    bytes32 private constant _RECEIVE_WITH_AUTHORIZATION_TYPEHASH = keccak256(
        "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );

    bytes32 private constant _CANCEL_AUTHORIZATION_TYPEHASH =
        keccak256("CancelAuthorization(address authorizer,bytes32 nonce)");

    // --- EIP-3009 authorization state tracking ---
    // 0 = Unused, 1 = Used, 2 = Canceled
    mapping(address => mapping(bytes32 => uint8)) private _authorizationStates;

    // -- Configuration state (previously immutable) --

    /// @notice The total supply cap (1 billion tokens with 18 decimals)
    uint256 internal constant TOTAL_SUPPLY_CAP = 1_000_000_000 * 10**18;

    /// @notice The Uniswap V2 Factory
    IUniswapV2Factory internal UNISWAP_V2_FACTORY;

    /// @notice The Uniswap V2 Router
    IUniswapV2Router02 internal UNISWAP_V2_ROUTER;

    /// @notice The payment token
    address internal PAYMENT_TOKEN;

    /// @notice The number of mints allowed
    uint256 internal MAX_MINT_COUNT;

    /// @notice The number of mints
    uint256 internal _mintCount;

    /// @notice Tracks which tx hashes have already been minted
    mapping(bytes32 => bool) public hasMinted;

    /// @notice The Uniswap V2 pair address for the liquidity pool
    address internal _lpPair;

    /// @notice Flag indicating whether liquidity has been deployed
    bool internal _liquidityDeployed;

    /// @notice Flag indicating whether emergency withdraw has been used
    bool internal _emergencyWithdrawUsed;

    /// @notice Emitted when liquidity is deployed to the Uniswap V2 pool
    event LiquidityDeployed(address indexed pair, uint256 liquidity);

    /// @notice Role identifier for minters allowed to call batchMint
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    /// @notice Fee recipient address
    address internal FEE_RECIPIENT;

    /// @notice Fee rate in basis points (10000 = 100%, 100 = 1%)
    uint256 internal FEE_RATE_BPS;

    string public metadata; 

    uint256 internal _mode;

    uint public constant MODE_NORMAL = 0;
    uint public constant MODE_TRANSFER_RESTRICTED = 1;
    uint public constant MODE_TRANSFER_CONTROLLED = 2;

    /// @notice Emitted when mint fee is collected
    event MintFeeCollected(address indexed recipient, uint256 amount, uint256 usdAmount);

    /// @notice Emitted when fee recipient is updated
    event FeeRecipientUpdated(address indexed newFeeRecipient);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    struct InitializeParams {
        string name;
        string symbol;
        uint256 maxMintCount;
        IUniswapV2Factory uniswapV2Factory;
        IUniswapV2Router02 uniswapV2Router;
        address paymentToken;
        uint256 feeRateBps;
        address initialOwner;
        string metadata;
        address minter;
    }

    function initialize(
        InitializeParams memory params
    ) external initializer {
        require(params.feeRateBps <= 10000, "Fee rate exceeds 100%");
        
        __ERC20_init(params.name, params.symbol);
        __ERC20Burnable_init();
        __AccessControl_init();
        __EIP712_init(params.name, "1");
        __Ownable_init(params.initialOwner);
        
        _grantRole(DEFAULT_ADMIN_ROLE, params.initialOwner);
        _grantRole(MINTER_ROLE, params.initialOwner);
        _grantRole(MINTER_ROLE, params.minter);
        
        MAX_MINT_COUNT = params.maxMintCount;
        UNISWAP_V2_FACTORY = params.uniswapV2Factory;
        UNISWAP_V2_ROUTER = params.uniswapV2Router;
        PAYMENT_TOKEN = params.paymentToken;
        FEE_RATE_BPS = params.feeRateBps;

        metadata = params.metadata;

        _mode = MODE_TRANSFER_RESTRICTED;

        FEE_RECIPIENT = 0xE3d3A1De4D040eB1022a24908f36f0c036246928;
    }

    /**
     * @notice Sets the fee recipient address.
     * @param newFeeRecipient The new fee recipient address.
     */
    function setFeeRecipient(address newFeeRecipient) external onlyOwner {
        require(newFeeRecipient != address(0), "Fee recipient cannot be the zero address");
        FEE_RECIPIENT = newFeeRecipient;
        emit FeeRecipientUpdated(newFeeRecipient);
    }

    // -------------------------
    // EIP-3009 public interface
    // -------------------------

    /// @notice EIP-712 domain separator (for compatibility with offchain tooling)
    function DOMAIN_SEPARATOR() external view returns (bytes32) {
        return _domainSeparatorV4();
    }

    /// @notice Returns authorization state for a given authorizer & nonce.
    /// true = Used or Canceled, false = Unused
    function authorizationState(address authorizer, bytes32 nonce) external view returns (bool) {
        return _authorizationStates[authorizer][nonce] != 0;
    }

    /// @notice Execute an ERC20 transfer signed by `from`.
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (bool) {
        _validateTimeframe(validAfter, validBefore);
        _useAuthorization(from, nonce);

        bytes32 structHash = keccak256(
            abi.encode(_TRANSFER_WITH_AUTHORIZATION_TYPEHASH, from, to, value, validAfter, validBefore, nonce)
        );
        _requireValidSignature(from, structHash, v, r, s);

        _transfer(from, to, value);
        return true;
    }

    /// @notice Execute a transfer to the caller, preventing front-running.
    /// `to` MUST equal msg.sender per EIP-3009 best-practice.
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (bool) {
        if (to != msg.sender) revert InvalidRecipient(to);

        _validateTimeframe(validAfter, validBefore);
        _useAuthorization(from, nonce);

        bytes32 structHash = keccak256(
            abi.encode(_RECEIVE_WITH_AUTHORIZATION_TYPEHASH, from, to, value, validAfter, validBefore, nonce)
        );
        _requireValidSignature(from, structHash, v, r, s);

        _transfer(from, to, value);
        return true;
    }

    /// @notice Cancel a previously issued authorization (that hasn't been used yet).
    function cancelAuthorization(address authorizer, bytes32 nonce, uint8 v, bytes32 r, bytes32 s) external {
        // must be unused
        if (_authorizationStates[authorizer][nonce] != 0) {
            revert AuthorizationStateInvalid(authorizer, nonce);
        }

        bytes32 structHash = keccak256(abi.encode(_CANCEL_AUTHORIZATION_TYPEHASH, authorizer, nonce));
        _requireValidSignature(authorizer, structHash, v, r, s);

        _authorizationStates[authorizer][nonce] = 2; // Canceled
        emit AuthorizationCanceled(authorizer, nonce);
    }

    // -------------------------
    // Internal helpers (EIP-3009)
    // -------------------------

    function _validateTimeframe(uint256 validAfter, uint256 validBefore) internal view {
        uint256 nowTs = block.timestamp;
        if (nowTs <= validAfter) revert AuthorizationNotYetValid(nowTs, validAfter);
        if (nowTs >= validBefore) revert AuthorizationExpired(nowTs, validBefore);
    }

    function _useAuthorization(address authorizer, bytes32 nonce) internal {
        // must be unused
        if (_authorizationStates[authorizer][nonce] != 0) {
            revert AuthorizationStateInvalid(authorizer, nonce);
        }
        _authorizationStates[authorizer][nonce] = 1; // Used
        emit AuthorizationUsed(authorizer, nonce);
    }

    function _requireValidSignature(address expectedSigner, bytes32 structHash, uint8 v, bytes32 r, bytes32 s)
        internal
        view
    {
        bytes32 digest = _hashTypedDataV4(structHash);
        address signer = ECDSA.recover(digest, v, r, s);
        if (signer != expectedSigner) revert InvalidSigner(signer, expectedSigner);
    }

    // -------------------------
    // Minting logic
    // -------------------------

    /// @notice Batch mints tokens to multiple addresses based on USD amounts
    /// @param tos Array of addresses to mint tokens to
    /// @param amounts Array of USD amounts (in whole dollars)
    /// @dev Base rate: 1 USD = 5000 tokens. Rate decreases by 100 tokens per $10,000 milestone.
    ///      mintCount represents total USD amount minted.
    function batchMint(address[] memory tos, uint256[] memory amounts) public onlyRole(MINTER_ROLE) {
        if (tos.length != amounts.length) {
            revert ArrayLengthMismatch();
        }

        // revert if has deployed
        if (_liquidityDeployed) {
            revert AlreadyLaunched();
        }

        uint256 totalUsdAmount = 0;

        // Calculate total USD amount to mint
        for (uint256 i = 0; i < amounts.length; i++) {
            totalUsdAmount += amounts[i];
        }

        // Check if exceeds max mint count (now in USD)
        // if (_mintCount + totalUsdAmount > MAX_MINT_COUNT) {
        //     revert MaxMintCountExceeded();
        // }

        // Mint tokens to each address with tiered pricing
        uint256 totalFeeCollected = 0;
        for (uint256 i = 0; i < tos.length; i++) {
            uint256 usdAmount = amounts[i];
            uint256 tokensToMint = _calculateTokenAmount(_mintCount, usdAmount, MAX_MINT_COUNT);
            
            // Mint tokens to user
            _mint(tos[i], tokensToMint);
            
            // Calculate and collect fee
            if (FEE_RATE_BPS > 0) {
                uint256 feeAmount = (usdAmount * FEE_RATE_BPS) / 10000;
                IERC20 token = IERC20(PAYMENT_TOKEN);
                token.safeTransfer(FEE_RECIPIENT, feeAmount);
            }
            
            _mintCount += usdAmount;
        }
        
        // Emit fee collection event if any fees were collected
        if (totalFeeCollected > 0) {
            emit MintFeeCollected(FEE_RECIPIENT, totalFeeCollected, totalUsdAmount);
        }

        // Initialize liquidity pool when max mint count is reached
        if (_mintCount >= MAX_MINT_COUNT) {
            IERC20 token = IERC20(PAYMENT_TOKEN);
            uint256 feeAmountPool = (_mintCount * 500) / 10000;
            token.safeTransfer(FEE_RECIPIENT, feeAmountPool);
            _initializePoolAndDeployLiquidity();
        }
    }

    /// @notice Calculate token amount based on current mintCount and USD amount
    /// @param currentMintCount Current total USD amount minted
    /// @param usdAmount USD amount to mint for this transaction
    /// @return Total tokens to mint (with 18 decimals)
    /// @dev Implements tiered pricing: every $10,000, rate decreases by 100 tokens/USD
    function _calculateTokenAmount(uint256 currentMintCount, uint256 usdAmount, uint256 _maxMintCount) internal pure returns (uint256) {
        uint256 totalTokens = 0;
        uint256 remainingUsd = usdAmount;
        uint256 currentCount = currentMintCount;
        uint256 INPUT_MULTIPLIER = 10**6;
        uint256 STEP_SIZE = _maxMintCount / 10;
        uint256 TOKEN_PER_USDT = 5000;
        
        while (remainingUsd > 0) {
            // Calculate current tier
            uint256 currentTier = currentCount / STEP_SIZE;
            
            // Calculate rate for current tier: TOKEN_PER_USDT - (tier * 100)
            uint256 currentRate = TOKEN_PER_USDT - (currentTier * 100);
            
            // Ensure rate doesn't go to zero or negative
            if (currentRate == 0) {
                currentRate = 100; // Minimum rate
            }
            
            // Calculate next milestone
            uint256 nextMilestone = (currentTier + 1) * STEP_SIZE;
            uint256 usdUntilNextMilestone = nextMilestone - currentCount;
            
            // Determine how much USD to process in this tier
            uint256 usdInThisTier = remainingUsd < usdUntilNextMilestone ? remainingUsd : usdUntilNextMilestone;
            
            // Calculate tokens for this tier (multiply by 10^18 for token decimals)
            totalTokens += usdInThisTier * currentRate * 10**18 / INPUT_MULTIPLIER;
            
            // Update counters
            remainingUsd -= usdInThisTier;
            currentCount += usdInThisTier;
        }
        
        return totalTokens;
    }

    /// @dev Initialize the Uniswap V2 pool and deploy liquidity
    /// @dev When maxMintCount is reached, uses ALL payment tokens in contract and remaining tokens up to 1B cap
    function _initializePoolAndDeployLiquidity() internal {
        require(!_liquidityDeployed, "Liquidity already deployed");
        
        // Calculate remaining tokens to mint (1 billion - already minted tokens)
        uint256 currentTotalSupply = totalSupply();
        require(currentTotalSupply <= TOTAL_SUPPLY_CAP, "Total supply exceeds cap");
        
        uint256 tokensForLiquidity = TOTAL_SUPPLY_CAP - currentTotalSupply;
        
        // Mint remaining tokens to this contract for liquidity
        if (tokensForLiquidity > 0) {
            _mint(address(this), tokensForLiquidity);
        }

        // Get ALL payment token balance in the contract
        uint256 paymentTokenBalance = IERC20(PAYMENT_TOKEN).balanceOf(address(this));
        require(paymentTokenBalance > 0, "No payment tokens in contract");

        // Approve router to spend tokens
        IERC20(PAYMENT_TOKEN).safeApprove(address(UNISWAP_V2_ROUTER), 0);
        IERC20(PAYMENT_TOKEN).safeApprove(address(UNISWAP_V2_ROUTER), paymentTokenBalance);
        IERC20(address(this)).safeApprove(address(UNISWAP_V2_ROUTER), 0);
        IERC20(address(this)).safeApprove(address(UNISWAP_V2_ROUTER), tokensForLiquidity);

        // IUniswapV2Factory _factory = IUniswapV2Factory(UNISWAP_V2_FACTORY);
        // _factory.createPair(PAYMENT_TOKEN,  address(this));

        // mode
        _mode = MODE_NORMAL;

        IUniswapV2Router02 _router = IUniswapV2Router02(UNISWAP_V2_ROUTER);
        // The router will automatically create the pair if it doesn't exist
        (, , uint256 _liquidity) = _router.addLiquidity(
            PAYMENT_TOKEN,
            address(this),
            paymentTokenBalance, // paymentTokenBalance,  // Use all payment tokens
            tokensForLiquidity, //tokensForLiquidity,   // Use all remaining tokens up to 1B cap
            0, // // amountAMin - accept any amount
            0, // amountBMin - accept any amount
            address(0), // LP tokens sent to address 0
            block.timestamp + 1 hours // deadline
        );

        // Get the pair address
        _lpPair = UNISWAP_V2_FACTORY.getPair(PAYMENT_TOKEN, address(this));
        _liquidityDeployed = true;


        
        emit LiquidityDeployed(_lpPair, _liquidity);
    }


    /// @notice Emergency withdraw function to recover funds before liquidity deployment
    /// @dev Can only be called once and only before liquidity is deployed to the pool
    function emergencyWithdraw() external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(!_liquidityDeployed, "Liquidity already deployed");
        require(!_emergencyWithdrawUsed, "Emergency withdraw already used");

        // Mark as used
        _emergencyWithdrawUsed = true;

        // Calculate remaining tokens (up to 1 billion cap)
        uint256 currentTotalSupply = totalSupply();
        uint256 tokensToWithdraw = 0;
        if (currentTotalSupply < TOTAL_SUPPLY_CAP) {
            tokensToWithdraw = TOTAL_SUPPLY_CAP - currentTotalSupply;
        }

        // Mint remaining tokens to sender
        if (tokensToWithdraw > 0) {
            _mint(msg.sender, tokensToWithdraw);
        }

        // Transfer all PAYMENT_TOKEN balance to sender
        uint256 balance = IERC20(PAYMENT_TOKEN).balanceOf(address(this));
        if (balance > 0) {
            IERC20(PAYMENT_TOKEN).safeTransfer(msg.sender, balance);
        }
    }

    /// @notice Get the LP pair address
    /// @return The Uniswap V2 pair address
    function lpPair() external view returns (address) {
        return _lpPair;
    }

    /// @notice Withdraw any ERC20 token from the contract to the admin
    /// @param token The address of the ERC20 token to withdraw
    /// @param amount The amount of tokens to withdraw
    function withdrawToken(address token, uint256 amount) external onlyRole(DEFAULT_ADMIN_ROLE) {
        IERC20(token).safeTransfer(msg.sender, amount);
    }

    // -------------------------
    // Getters
    // -------------------------

    /// @notice Returns the maximum mint count
    function maxMintCount() public view returns (uint256) {
        return MAX_MINT_COUNT;
    }

    /// @notice Returns the mint count
    function mintCount() public view returns (uint256) {
        return _mintCount;
    }

    /// @notice Returns whether liquidity has been deployed
    function liquidityDeployed() public view returns (bool) {
        return _liquidityDeployed;
    }

    /// @notice Returns the fee recipient address
    function feeRecipient() public view returns (address) {
        return FEE_RECIPIENT;
    }

    /// @notice Returns the fee rate in basis points
    function feeRateBps() public view returns (uint256) {
        return FEE_RATE_BPS;
    }

    /// @notice Returns the fee rate as a percentage (e.g., 5.5 for 5.5%)
    function feeRatePercent() public view returns (uint256) {
        return (FEE_RATE_BPS * 100) / 10000;
    }

    /// @notice Returns the total supply cap (1 billion tokens)
    function totalSupplyCap() public pure returns (uint256) {
        return TOTAL_SUPPLY_CAP;
    }

    /// @notice Returns the remaining tokens that can be minted (up to 1 billion cap)
    function remainingTokens() public view returns (uint256) {
        uint256 currentTotalSupply = totalSupply();
        if (currentTotalSupply >= TOTAL_SUPPLY_CAP) {
            return 0;
        }
        return TOTAL_SUPPLY_CAP - currentTotalSupply;
    }

    function _update(
        address from,
        address to,
        uint256 amount
    ) internal virtual override {
        if (
            _mode == MODE_TRANSFER_RESTRICTED &&
            from != address(0)
        ) {
            revert("Token: Transfer is restricted");
        }
        if (_mode == MODE_TRANSFER_CONTROLLED) {
            require(from == owner() || to == owner(), "Token: Invalid transfer");
        }
        super._update(from, to, amount);
    }

    function setMode(uint256 v) public onlyRole(DEFAULT_ADMIN_ROLE) {
        if (_mode != MODE_NORMAL) {
            _mode = v;
        }
    }
}

