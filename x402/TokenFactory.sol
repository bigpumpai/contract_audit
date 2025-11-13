// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {TokenImplementation} from "./TokenImplementation.sol";
import {TokenImplementationV2} from "./TokenImplementationV2.sol";

/**
 * @title TokenFactory
 * @notice Factory contract for creating minimal proxy clones of TokenImplementation
 * @dev Uses EIP-1167 minimal proxy pattern to save gas on deployment
 * All created tokens share the same implementation code but have different states
 */
contract TokenFactory is Ownable, AccessControl {
    using Clones for address;

    /// @notice Role for addresses that can create tokens
    bytes32 public constant CREATOR_ROLE = keccak256("CREATOR_ROLE");

    /// @notice The implementation contract that all proxies will point to
    address public immutable implementation;

    /// @notice Mapping from token address to creator address
    mapping(address => address) public tokenCreator;

    /// @notice Array of all created token addresses
    address[] public allTokens;

    /// @notice Emitted when a new token is created
    event TokenCreated(
        address indexed tokenAddress,
        address indexed creator,
        string name,
        string symbol,
        string metadata,
        uint256 indexed timestamp
    );

    /// @notice Emitted when the implementation is upgraded
    event ImplementationUpgraded(address indexed oldImplementation, address indexed newImplementation);

    /**
     * @notice Constructor
     * @param _implementation Address of the TokenImplementation contract
     */
    constructor(address _implementation, address _creator) Ownable(msg.sender) {
        require(_implementation != address(0), "Invalid implementation address");
        implementation = _implementation;
        
        // Grant the contract deployer the default admin role and creator role
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(CREATOR_ROLE, msg.sender);
        _grantRole(CREATOR_ROLE, _creator);
    }

    /**
     * @notice Creates a new token using minimal proxy pattern
     * @param params Initialization parameters for the token
     * @return token Address of the newly created token
     */
    function createToken(
        TokenImplementation.InitializeParams memory params
    ) external onlyRole(CREATOR_ROLE) returns (address token) {
        // Create minimal proxy clone
        token = implementation.clone();

        // Initialize the cloned token
        TokenImplementation(token).initialize(params);

        // Record creator and add to list
        tokenCreator[token] = msg.sender;
        allTokens.push(token);

        emit TokenCreated(token, msg.sender, params.name, params.symbol, params.metadata, block.timestamp);
    }

    /**
     * @notice Creates a new token with deterministic address using CREATE2
     * @param params Initialization parameters for the token
     * @param salt Salt for deterministic address generation
     * @return token Address of the newly created token
     */
    function createTokenDeterministic(
        TokenImplementation.InitializeParams memory params,
        bytes32 salt
    ) external onlyRole(CREATOR_ROLE) returns (address token) {
        // Create minimal proxy clone with deterministic address
        token = implementation.cloneDeterministic(salt);

        // Initialize the cloned token
        TokenImplementation(token).initialize(params);

        // Record creator and add to list
        tokenCreator[token] = msg.sender;
        allTokens.push(token);

        emit TokenCreated(token, msg.sender, params.name, params.symbol, params.metadata, block.timestamp);
    }

    /**
     * @notice Predicts the address of a token created with createTokenDeterministic
     * @param salt Salt used for address generation
     * @return predicted The predicted address of the token
     */
    function predictDeterministicAddress(bytes32 salt) external view returns (address predicted) {
        return implementation.predictDeterministicAddress(salt, address(this));
    }

    /**
     * @notice Get total number of tokens created by this factory
     * @return Total number of tokens
     */
    function totalTokens() external view returns (uint256) {
        return allTokens.length;
    }

    /**
     * @notice Get token address at specific index
     * @param index Index in the tokens array
     * @return Token address
     */
    function getToken(uint256 index) external view returns (address) {
        require(index < allTokens.length, "Index out of bounds");
        return allTokens[index];
    }

    /**
     * @notice Get all tokens created by a specific creator
     * @param creator Address of the creator
     * @return tokens Array of token addresses created by the creator
     */
    function getTokensByCreator(address creator) external view returns (address[] memory tokens) {
        uint256 count = 0;
        
        // First pass: count tokens by creator
        for (uint256 i = 0; i < allTokens.length; i++) {
            if (tokenCreator[allTokens[i]] == creator) {
                count++;
            }
        }

        // Second pass: fill the array
        tokens = new address[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < allTokens.length; i++) {
            if (tokenCreator[allTokens[i]] == creator) {
                tokens[index] = allTokens[i];
                index++;
            }
        }

        return tokens;
    }

    /**
     * @notice Batch create multiple tokens in a single transaction
     * @param paramsArray Array of initialization parameters for each token
     * @return tokens Array of created token addresses
     */
    function batchCreateTokens(
        TokenImplementation.InitializeParams[] memory paramsArray
    ) external onlyRole(CREATOR_ROLE) returns (address[] memory tokens) {
        tokens = new address[](paramsArray.length);
        
        for (uint256 i = 0; i < paramsArray.length; i++) {
            // Create minimal proxy clone
            address token = implementation.clone();

            // Initialize the cloned token
            TokenImplementation(token).initialize(paramsArray[i]);

            // Record creator and add to list
            tokenCreator[token] = msg.sender;
            allTokens.push(token);
            tokens[i] = token;

            emit TokenCreated(
                token, 
                msg.sender, 
                paramsArray[i].name, 
                paramsArray[i].symbol, 
                paramsArray[i].metadata,
                block.timestamp
            );
        }

        return tokens;
    }

    // ============ TokenImplementationV2 Functions ============

    /**
     * @notice Creates a new token V2 using minimal proxy pattern
     * @param params Initialization parameters for the token V2
     * @return token Address of the newly created token
     */
    function createTokenV2(
        TokenImplementationV2.InitializeParams memory params
    ) external onlyRole(CREATOR_ROLE) returns (address token) {
        // Create minimal proxy clone
        token = implementation.clone();

        // Initialize the cloned token
        TokenImplementationV2(token).initialize(params);

        // Record creator and add to list
        tokenCreator[token] = msg.sender;
        allTokens.push(token);

        emit TokenCreated(token, msg.sender, params.name, params.symbol, params.metadata, block.timestamp);
    }

    /**
     * @notice Creates a new token V2 with deterministic address using CREATE2
     * @param params Initialization parameters for the token V2
     * @param salt Salt for deterministic address generation
     * @return token Address of the newly created token
     */
    function createTokenDeterministicV2(
        TokenImplementationV2.InitializeParams memory params,
        bytes32 salt
    ) external onlyRole(CREATOR_ROLE) returns (address token) {
        // Create minimal proxy clone with deterministic address
        token = implementation.cloneDeterministic(salt);

        // Initialize the cloned token
        TokenImplementationV2(token).initialize(params);

        // Record creator and add to list
        tokenCreator[token] = msg.sender;
        allTokens.push(token);

        emit TokenCreated(token, msg.sender, params.name, params.symbol, params.metadata, block.timestamp);
    }

    /**
     * @notice Batch create multiple tokens V2 in a single transaction
     * @param paramsArray Array of initialization parameters for each token V2
     * @return tokens Array of created token addresses
     */
    function batchCreateTokensV2(
        TokenImplementationV2.InitializeParams[] memory paramsArray
    ) external onlyRole(CREATOR_ROLE) returns (address[] memory tokens) {
        tokens = new address[](paramsArray.length);
        
        for (uint256 i = 0; i < paramsArray.length; i++) {
            // Create minimal proxy clone
            address token = implementation.clone();

            // Initialize the cloned token
            TokenImplementationV2(token).initialize(paramsArray[i]);

            // Record creator and add to list
            tokenCreator[token] = msg.sender;
            allTokens.push(token);
            tokens[i] = token;

            emit TokenCreated(
                token, 
                msg.sender, 
                paramsArray[i].name, 
                paramsArray[i].symbol, 
                paramsArray[i].metadata,
                block.timestamp
            );
        }

        return tokens;
    }

    function getInitCH() public view returns (bytes32) {
        bytes memory bytecode = abi.encodePacked(
            hex"3d602d80600a3d3981f3363d3d373d3d3d363d73",
            implementation,
            hex"5af43d82803e903d91602b57fd5bf3"
        );
        return keccak256(bytecode);
    }
}

