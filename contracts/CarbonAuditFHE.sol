// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import { FHE, euint32, ebool } from "@fhevm/solidity/lib/FHE.sol";
import { SepoliaConfig } from "@fhevm/solidity/config/ZamaConfig.sol";

contract GodotFHEGameSDK is SepoliaConfig {
    struct EncryptedGameState {
        uint256 id;
        euint32 encryptedScore;
        euint32 encryptedLevel;
        euint32 encryptedCurrency;
        uint256 timestamp;
    }

    struct DecryptedGameState {
        uint32 score;
        uint32 level;
        uint32 currency;
        bool isRevealed;
    }

    uint256 public gameStateCount;
    mapping(uint256 => EncryptedGameState) public encryptedStates;
    mapping(uint256 => DecryptedGameState) public decryptedStates;

    mapping(string => euint32) private encryptedStatCounters;
    string[] private statCategories;

    mapping(uint256 => uint256) private requestToStateId;

    event StateSubmitted(uint256 indexed id, uint256 timestamp);
    event DecryptionRequested(uint256 indexed id);
    event StateDecrypted(uint256 indexed id);

    modifier onlyPlayer(uint256 stateId) {
        _;
    }

    function submitEncryptedState(
        euint32 encryptedScore,
        euint32 encryptedLevel,
        euint32 encryptedCurrency
    ) public {
        gameStateCount += 1;
        uint256 newId = gameStateCount;

        encryptedStates[newId] = EncryptedGameState({
            id: newId,
            encryptedScore: encryptedScore,
            encryptedLevel: encryptedLevel,
            encryptedCurrency: encryptedCurrency,
            timestamp: block.timestamp
        });

        decryptedStates[newId] = DecryptedGameState({
            score: 0,
            level: 0,
            currency: 0,
            isRevealed: false
        });

        emit StateSubmitted(newId, block.timestamp);
    }

    function requestStateDecryption(uint256 stateId) public onlyPlayer(stateId) {
        EncryptedGameState storage state = encryptedStates[stateId];
        require(!decryptedStates[stateId].isRevealed, "Already decrypted");

        bytes32[] memory ciphertexts = new bytes32[](3);
        ciphertexts[0] = FHE.toBytes32(state.encryptedScore);
        ciphertexts[1] = FHE.toBytes32(state.encryptedLevel);
        ciphertexts[2] = FHE.toBytes32(state.encryptedCurrency);

        uint256 reqId = FHE.requestDecryption(ciphertexts, this.decryptState.selector);
        requestToStateId[reqId] = stateId;

        emit DecryptionRequested(stateId);
    }

    function decryptState(
        uint256 requestId,
        bytes memory cleartexts,
        bytes memory proof
    ) public {
        uint256 stateId = requestToStateId[requestId];
        require(stateId != 0, "Invalid request");

        EncryptedGameState storage eState = encryptedStates[stateId];
        DecryptedGameState storage dState = decryptedStates[stateId];
        require(!dState.isRevealed, "Already decrypted");

        FHE.checkSignatures(requestId, cleartexts, proof);

        uint32[] memory results = abi.decode(cleartexts, (uint32[]));
        dState.score = results[0];
        dState.level = results[1];
        dState.currency = results[2];
        dState.isRevealed = true;

        emit StateDecrypted(stateId);
    }

    function getDecryptedState(uint256 stateId) public view returns (
        uint32 score,
        uint32 level,
        uint32 currency,
        bool isRevealed
    ) {
        DecryptedGameState storage s = decryptedStates[stateId];
        return (s.score, s.level, s.currency, s.isRevealed);
    }

    function requestStatDecryption(string memory category) public {
        euint32 count = encryptedStatCounters[category];
        require(FHE.isInitialized(count), "Category not found");

        bytes32[] memory ciphertexts = new bytes32[](1);
        ciphertexts[0] = FHE.toBytes32(count);

        uint256 reqId = FHE.requestDecryption(ciphertexts, this.decryptStatCount.selector);
        requestToStateId[reqId] = bytes32ToUint(keccak256(abi.encodePacked(category)));
    }

    function decryptStatCount(
        uint256 requestId,
        bytes memory cleartexts,
        bytes memory proof
    ) public {
        uint256 catHash = requestToStateId[requestId];
        string memory category = getCategoryFromHash(catHash);

        FHE.checkSignatures(requestId, cleartexts, proof);

        uint32 count = abi.decode(cleartexts, (uint32));
    }

    function bytes32ToUint(bytes32 b) private pure returns (uint256) {
        return uint256(b);
    }

    function getCategoryFromHash(uint256 hash) private view returns (string memory) {
        for (uint i = 0; i < statCategories.length; i++) {
            if (bytes32ToUint(keccak256(abi.encodePacked(statCategories[i]))) == hash) {
                return statCategories[i];
            }
        }
        revert("Category not found");
    }
}