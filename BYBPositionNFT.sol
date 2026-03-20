// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/security/Pausable.sol";
import {IBYBPositionNFT} from "./IBYBPositionNFT.sol";

contract BYBPositionNFT is ERC721, AccessControl, Pausable, IBYBPositionNFT {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant STATE_ROLE = keccak256("STATE_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant URI_MANAGER_ROLE = keccak256("URI_MANAGER_ROLE");

    uint256 private _nextTokenId = 1;
    string private _baseTokenURI;

    mapping(uint256 => BYBData) private _bybData;
    mapping(uint256 => address) public originalBuyerOf;

    event BYBMinted(
        uint256 indexed tokenId,
        address indexed to,
        uint256 indexed globalPoolId,
        uint256 nodProfileId,
        uint256 phaseId,
        uint256 mintPriceGPASS,
        uint8 sourceType
    );

    event BYBReissued(
        uint256 indexed tokenId,
        address indexed to,
        uint256 indexed globalPoolId,
        uint256 nodProfileId,
        uint256 phaseId,
        uint256 mintPriceGPASS,
        uint8 sourceType
    );

    event BYBClaimed(uint256 indexed tokenId, uint256 activatedAt);
    event BYBUnclaimed(uint256 indexed tokenId);
    event BYBMovedToTreasury(uint256 indexed tokenId, address indexed treasury);
    event BYBTokenRedeemDisabled(uint256 indexed tokenId, bool disabled);
    event BaseURIUpdated(string newBaseURI);

    error InvalidSourceType();
    error TokenNotActive();
    error TokenAlreadyClaimed();
    error TokenNotClaimed();
    error TokenAlreadyTreasuryHeld();
    error TokenNotTreasuryHeld();
    error TransferBlockedWhileClaimed();
    error TransferBlockedForTreasuryHeld();
    error ZeroAddress();

    constructor(address admin, string memory baseURI_) ERC721("Believe Your Best", "BYB") {
        if (admin == address(0)) revert ZeroAddress();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(PAUSER_ROLE, admin);
        _grantRole(URI_MANAGER_ROLE, admin);
        _baseTokenURI = baseURI_;
    }

    function mintTo(address to, MintInput calldata input)
        external
        onlyRole(MINTER_ROLE)
        whenNotPaused
        returns (uint256 tokenId)
    {
        if (to == address(0)) revert ZeroAddress();
        tokenId = _nextTokenId++;
        _safeMint(to, tokenId);
        _setMintData(tokenId, input, false);
        originalBuyerOf[tokenId] = input.originalBuyer;

        emit BYBMinted(
            tokenId,
            to,
            input.globalPoolNumericId,
            input.nodProfileNumericId,
            input.phaseId,
            input.mintPriceGPASS,
            input.sourceType
        );
    }

    function reissueFromTreasury(address to, uint256 tokenId, MintInput calldata input)
        external
        onlyRole(MINTER_ROLE)
        whenNotPaused
    {
        if (to == address(0)) revert ZeroAddress();
        BYBData storage data = _bybData[tokenId];
        if (TokenState(data.tokenState) != TokenState.TREASURY_HELD) revert TokenNotTreasuryHeld();

        address currentOwner = ownerOf(tokenId);
        _safeTransfer(currentOwner, to, tokenId, "");
        _setMintData(tokenId, input, true);
        originalBuyerOf[tokenId] = input.originalBuyer;

        emit BYBReissued(
            tokenId,
            to,
            input.globalPoolNumericId,
            input.nodProfileNumericId,
            input.phaseId,
            input.mintPriceGPASS,
            input.sourceType
        );
    }

    function moveToTreasury(uint256 tokenId, address treasury)
        external
        onlyRole(STATE_ROLE)
        whenNotPaused
    {
        if (treasury == address(0)) revert ZeroAddress();
        BYBData storage data = _bybData[tokenId];
        if (TokenState(data.tokenState) == TokenState.TREASURY_HELD) revert TokenAlreadyTreasuryHeld();

        address holder = ownerOf(tokenId);
        _safeTransfer(holder, treasury, tokenId, "");

        data.currentlyClaimed = false;
        data.tokenState = uint8(TokenState.TREASURY_HELD);
        data.lastTransferAt = uint40(block.timestamp);

        emit BYBMovedToTreasury(tokenId, treasury);
    }

    function markActivated(uint256 tokenId) external onlyRole(STATE_ROLE) whenNotPaused {
        BYBData storage data = _bybData[tokenId];
        if (TokenState(data.tokenState) != TokenState.ACTIVE) revert TokenNotActive();
        if (data.currentlyClaimed) revert TokenAlreadyClaimed();

        data.currentlyClaimed = true;
        if (!data.activatedOnce) {
            data.activatedOnce = true;
            data.activatedAt = uint40(block.timestamp);
        }

        emit BYBClaimed(tokenId, data.activatedAt);
    }

    function markUnclaimed(uint256 tokenId) external onlyRole(STATE_ROLE) whenNotPaused {
        BYBData storage data = _bybData[tokenId];
        if (!data.currentlyClaimed) revert TokenNotClaimed();
        data.currentlyClaimed = false;
        emit BYBUnclaimed(tokenId);
    }

    function setTokenRedeemDisabled(uint256 tokenId, bool disabled) external onlyRole(STATE_ROLE) {
        _bybData[tokenId].redeemDisabled = disabled;
        emit BYBTokenRedeemDisabled(tokenId, disabled);
    }

    function forceTransfer(address from, address to, uint256 tokenId) external onlyRole(STATE_ROLE) whenNotPaused {
        if (to == address(0)) revert ZeroAddress();
        _safeTransfer(from, to, tokenId, "");
    }

    function getBYBData(uint256 tokenId) external view returns (BYBData memory) {
        return _bybData[tokenId];
    }

    function isTreasuryHeld(uint256 tokenId) external view returns (bool) {
        return TokenState(_bybData[tokenId].tokenState) == TokenState.TREASURY_HELD;
    }

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    function setBaseURI(string calldata newBaseURI) external onlyRole(URI_MANAGER_ROLE) {
        _baseTokenURI = newBaseURI;
        emit BaseURIUpdated(newBaseURI);
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    function ownerOf(uint256 tokenId) public view override(ERC721, IBYBPositionNFT) returns (address) {
        return super.ownerOf(tokenId);
    }

    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }

    function _setMintData(uint256 tokenId, MintInput calldata input, bool isReissue) internal {
        if (input.sourceType > uint8(SourceType.OTHER)) revert InvalidSourceType();

        BYBData storage data = _bybData[tokenId];
        data.mintedAt = uint40(block.timestamp);
        data.lastTransferAt = uint40(block.timestamp);
        data.phaseId = input.phaseId;
        data.mintPriceGPASS = input.mintPriceGPASS;
        data.globalPoolNumericId = input.globalPoolNumericId;
        data.nodProfileNumericId = input.nodProfileNumericId;
        data.sourceType = input.sourceType;
        data.tokenState = uint8(TokenState.ACTIVE);
        data.currentlyClaimed = false;
        data.redeemDisabled = false;

        if (!isReissue) {
            data.activatedOnce = false;
            data.activatedAt = 0;
        }
    }

    function _beforeTokenTransfer(address from, address to, uint256 tokenId, uint256 batchSize)
        internal
        override
        whenNotPaused
    {
        super._beforeTokenTransfer(from, to, tokenId, batchSize);

        BYBData storage data = _bybData[tokenId];
        bool roleManagedTransfer = hasRole(STATE_ROLE, _msgSender()) || hasRole(MINTER_ROLE, _msgSender());

        if (TokenState(data.tokenState) == TokenState.TREASURY_HELD && to != address(0) && !roleManagedTransfer) {
            revert TransferBlockedForTreasuryHeld();
        }

        if (data.currentlyClaimed && to != address(0) && !roleManagedTransfer) {
            revert TransferBlockedWhileClaimed();
        }
    }

    function _afterTokenTransfer(address from, address to, uint256 tokenId, uint256 batchSize) internal override {
        super._afterTokenTransfer(from, to, tokenId, batchSize);
        if (to != address(0)) {
            BYBData storage data = _bybData[tokenId];
            data.lastTransferAt = uint40(block.timestamp);
        }
    }
}
