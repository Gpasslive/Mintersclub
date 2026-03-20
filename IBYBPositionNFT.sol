// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IBYBPositionNFT {
    enum SourceType {
        ADMIN_DIRECT,
        CUSTODIAL_DIRECT,
        P2P_REISSUE,
        OTHER
    }

    enum TokenState {
        ACTIVE,
        TREASURY_HELD,
        PAUSED_RESTRICTED
    }

    struct MintInput {
        uint32 phaseId;
        uint32 mintPriceGPASS;
        uint32 globalPoolNumericId;
        uint32 nodProfileNumericId;
        uint8 sourceType;
        address originalBuyer;
    }

    struct BYBData {
        uint40 mintedAt;
        uint40 activatedAt;
        uint40 lastTransferAt;
        uint32 phaseId;
        uint32 mintPriceGPASS;
        uint32 globalPoolNumericId;
        uint32 nodProfileNumericId;
        uint8 sourceType;
        uint8 tokenState;
        bool activatedOnce;
        bool currentlyClaimed;
        bool redeemDisabled;
    }

    function mintTo(address to, MintInput calldata input) external returns (uint256 tokenId);
    function reissueFromTreasury(address to, uint256 tokenId, MintInput calldata input) external;
    function moveToTreasury(uint256 tokenId, address treasury) external;
    function markActivated(uint256 tokenId) external;
    function markUnclaimed(uint256 tokenId) external;
    function setTokenRedeemDisabled(uint256 tokenId, bool disabled) external;
    function forceTransfer(address from, address to, uint256 tokenId) external;
    function getBYBData(uint256 tokenId) external view returns (BYBData memory);
    function isTreasuryHeld(uint256 tokenId) external view returns (bool);
    function ownerOf(uint256 tokenId) external view returns (address);
}
