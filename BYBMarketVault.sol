// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/security/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {IBYBPositionNFT} from "./IBYBPositionNFT.sol";

contract BYBMarketVault is AccessControl, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    bytes32 public constant TREASURY_MANAGER_ROLE = keccak256("TREASURY_MANAGER_ROLE");
    bytes32 public constant PHASE_MANAGER_ROLE = keccak256("PHASE_MANAGER_ROLE");
    bytes32 public constant POOL_MANAGER_ROLE = keccak256("POOL_MANAGER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    struct PhaseBand {
        uint32 phaseId;
        uint32 startSupplyInclusive;
        uint32 endSupplyExclusive;
        uint32 priceGPASS;
        bool active;
    }

    IERC20 public immutable gpassToken;
    IBYBPositionNFT public immutable bybNft;
    address public treasury;
    uint256 public redeemLockPeriod;

    uint256 public immutable maxSupply;
    uint256 public totalMintedEver;
    bool public buyEnabled = true;
    bool public redeemEnabled = true;

    PhaseBand[] public phaseBands;

    mapping(uint256 => bool) public activeGlobalPool;
    mapping(uint256 => bool) public activeNodProfile;
    mapping(uint256 => uint256) public globalPoolToNodProfile;
    mapping(uint256 => bool) public inTreasuryInventory;

    uint256[] internal treasuryInventory;

    event BYBDirectPurchased(
        uint256 indexed tokenId,
        address indexed buyer,
        uint256 indexed globalPoolId,
        uint256 nodProfileId,
        uint256 phaseId,
        uint256 priceGPASS,
        uint8 sourceType
    );

    event BYBRedeemed(uint256 indexed tokenId, address indexed owner, uint256 redeemAmountGPASS);
    event BYBClaimReleased(uint256 indexed tokenId, address indexed to, bool accountAccessMustBeRevoked);
    event BYBPayoutTagged(
        uint256 indexed tokenId,
        address indexed beneficiary,
        uint8 indexed payoutType,
        uint256 amount,
        bytes32 contextHash
    );
    event PhaseConfigured(
        uint256 indexed phaseId,
        uint256 startSupply,
        uint256 endSupply,
        uint256 priceGPASS,
        bool active
    );
    event TreasurySet(address indexed oldTreasury, address indexed newTreasury);
    event BuyStatusSet(bool enabled);
    event RedeemStatusSet(bool enabled);
    event RedeemLockSet(uint256 oldLockPeriod, uint256 newLockPeriod);
    event GlobalPoolStatusSet(uint256 indexed globalPoolId, bool active);
    event NODProfileStatusSet(uint256 indexed nodProfileId, bool active);
    event GlobalPoolLinked(uint256 indexed globalPoolId, uint256 indexed nodProfileId);

    error BuyDisabled();
    error RedeemDisabled();
    error InvalidTreasury();
    error InvalidPool();
    error InvalidNOD();
    error PoolNODMismatch();
    error SupplyCapReached();
    error InvalidPhaseConfiguration();
    error NoActivePhase();
    error NotTokenOwner();
    error TokenNotRedeemable();
    error InsufficientVaultBalance();
    error ZeroAddress();
    error InvalidRedeemLock();
    error NumericIdOverflow();

    constructor(
        address admin,
        address gpassToken_,
        address bybNft_,
        address treasury_,
        uint256 maxSupply_,
        uint256 redeemLockPeriod_
    ) {
        if (admin == address(0) || gpassToken_ == address(0) || bybNft_ == address(0)) revert ZeroAddress();
        if (treasury_ == address(0)) revert InvalidTreasury();
        if (maxSupply_ == 0) revert InvalidPhaseConfiguration();
        if (redeemLockPeriod_ < 90 days) revert InvalidRedeemLock();

        gpassToken = IERC20(gpassToken_);
        bybNft = IBYBPositionNFT(bybNft_);
        treasury = treasury_;
        maxSupply = maxSupply_;
        redeemLockPeriod = redeemLockPeriod_;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(TREASURY_MANAGER_ROLE, admin);
        _grantRole(PHASE_MANAGER_ROLE, admin);
        _grantRole(POOL_MANAGER_ROLE, admin);
        _grantRole(PAUSER_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);

        if (maxSupply_ == 50_000_000) {
            _seedDefaultPhases();
        }
    }

    function buyDirect(uint256 globalPoolId, uint256 nodProfileId)
        external
        nonReentrant
        whenNotPaused
        returns (uint256 tokenId)
    {
        tokenId = _buyInternal(msg.sender, msg.sender, globalPoolId, nodProfileId, uint8(IBYBPositionNFT.SourceType.ADMIN_DIRECT));
    }

    function buyToCustodial(
        address custodialWallet,
        address payer,
        uint256 globalPoolId,
        uint256 nodProfileId
    ) external onlyRole(OPERATOR_ROLE) nonReentrant whenNotPaused returns (uint256 tokenId) {
        if (custodialWallet == address(0) || payer == address(0)) revert ZeroAddress();
        tokenId = _buyInternal(custodialWallet, payer, globalPoolId, nodProfileId, uint8(IBYBPositionNFT.SourceType.CUSTODIAL_DIRECT));
    }

    function redeemUnused(uint256 tokenId) external nonReentrant whenNotPaused {
        if (!redeemEnabled) revert RedeemDisabled();
        if (bybNft.ownerOf(tokenId) != msg.sender) revert NotTokenOwner();

        IBYBPositionNFT.BYBData memory data = bybNft.getBYBData(tokenId);

        bool sourceOk = data.sourceType == uint8(IBYBPositionNFT.SourceType.ADMIN_DIRECT);
        bool neverActivated = !data.activatedOnce;
        bool notClaimed = !data.currentlyClaimed;
        bool notDisabled = !data.redeemDisabled;
        bool activeState = data.tokenState == uint8(IBYBPositionNFT.TokenState.ACTIVE);
        bool lockSatisfied = block.timestamp >= uint256(data.mintedAt) + redeemLockPeriod;

        if (!(sourceOk && neverActivated && notClaimed && notDisabled && activeState && lockSatisfied)) {
            revert TokenNotRedeemable();
        }

        uint256 redeemAmount = data.mintPriceGPASS;
        if (gpassToken.balanceOf(address(this)) < redeemAmount) revert InsufficientVaultBalance();

        bybNft.moveToTreasury(tokenId, treasury);
        if (!inTreasuryInventory[tokenId]) {
            inTreasuryInventory[tokenId] = true;
            treasuryInventory.push(tokenId);
        }

        gpassToken.safeTransfer(msg.sender, redeemAmount);
        emit BYBRedeemed(tokenId, msg.sender, redeemAmount);
    }

    function markClaimedForCustodialActivation(uint256 tokenId) external onlyRole(OPERATOR_ROLE) whenNotPaused {
        bybNft.markActivated(tokenId);
    }

    function releaseClaimedToken(uint256 tokenId, address to) external onlyRole(OPERATOR_ROLE) whenNotPaused {
        if (to == address(0)) revert ZeroAddress();
        address currentOwner = bybNft.ownerOf(tokenId);
        bybNft.markUnclaimed(tokenId);
        bybNft.forceTransfer(currentOwner, to, tokenId);
        emit BYBClaimReleased(tokenId, to, true);
    }

    function tagPayout(
        uint256 tokenId,
        address beneficiary,
        uint8 payoutType,
        uint256 amount,
        bytes32 contextHash
    ) external onlyRole(OPERATOR_ROLE) {
        emit BYBPayoutTagged(tokenId, beneficiary, payoutType, amount, contextHash);
    }

    function quoteCurrentPrice() external view returns (uint256 priceGPASS, uint256 phaseId) {
        PhaseBand memory phase = _currentPhase();
        return (phase.priceGPASS, phase.phaseId);
    }

    function getTreasuryInventoryCount() external view returns (uint256) {
        return treasuryInventory.length;
    }

    function phaseCount() external view returns (uint256) {
        return phaseBands.length;
    }

    function setTreasury(address newTreasury) external onlyRole(TREASURY_MANAGER_ROLE) {
        if (newTreasury == address(0)) revert InvalidTreasury();
        address old = treasury;
        treasury = newTreasury;
        emit TreasurySet(old, newTreasury);
    }

    function setRedeemLockPeriod(uint256 newLockPeriod) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (newLockPeriod < 90 days) revert InvalidRedeemLock();
        uint256 oldLock = redeemLockPeriod;
        redeemLockPeriod = newLockPeriod;
        emit RedeemLockSet(oldLock, newLockPeriod);
    }

    function setBuyEnabled(bool enabled) external onlyRole(DEFAULT_ADMIN_ROLE) {
        buyEnabled = enabled;
        emit BuyStatusSet(enabled);
    }

    function setRedeemEnabled(bool enabled) external onlyRole(DEFAULT_ADMIN_ROLE) {
        redeemEnabled = enabled;
        emit RedeemStatusSet(enabled);
    }

    function setGlobalPoolStatus(uint256 globalPoolId, bool active) external onlyRole(POOL_MANAGER_ROLE) {
        activeGlobalPool[globalPoolId] = active;
        emit GlobalPoolStatusSet(globalPoolId, active);
    }

    function setNODProfileStatus(uint256 nodProfileId, bool active) external onlyRole(POOL_MANAGER_ROLE) {
        activeNodProfile[nodProfileId] = active;
        emit NODProfileStatusSet(nodProfileId, active);
    }

    function linkGlobalPoolToNOD(uint256 globalPoolId, uint256 nodProfileId) external onlyRole(POOL_MANAGER_ROLE) {
        globalPoolToNodProfile[globalPoolId] = nodProfileId;
        emit GlobalPoolLinked(globalPoolId, nodProfileId);
    }

    function replaceAllPhases(PhaseBand[] calldata newBands) external onlyRole(PHASE_MANAGER_ROLE) {
        delete phaseBands;
        uint256 len = newBands.length;
        if (len == 0) revert InvalidPhaseConfiguration();

        uint32 lastEnd = 0;
        for (uint256 i = 0; i < len; i++) {
            PhaseBand calldata b = newBands[i];
            if (b.endSupplyExclusive <= b.startSupplyInclusive) revert InvalidPhaseConfiguration();
            if (i == 0 && b.startSupplyInclusive != 0) revert InvalidPhaseConfiguration();
            if (i > 0 && b.startSupplyInclusive != lastEnd) revert InvalidPhaseConfiguration();
            phaseBands.push(b);
            lastEnd = b.endSupplyExclusive;
            emit PhaseConfigured(b.phaseId, b.startSupplyInclusive, b.endSupplyExclusive, b.priceGPASS, b.active);
        }

        if (lastEnd != maxSupply) revert InvalidPhaseConfiguration();
    }

    function seedDefaultPhases() external onlyRole(PHASE_MANAGER_ROLE) {
        if (phaseBands.length != 0) revert InvalidPhaseConfiguration();
        _seedDefaultPhases();
    }

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    function _buyInternal(
        address receiver,
        address payer,
        uint256 globalPoolId,
        uint256 nodProfileId,
        uint8 sourceType
    ) internal returns (uint256 tokenId) {
        if (!buyEnabled) revert BuyDisabled();
        if (receiver == address(0) || payer == address(0)) revert ZeroAddress();
        if (!activeGlobalPool[globalPoolId]) revert InvalidPool();
        if (!activeNodProfile[nodProfileId]) revert InvalidNOD();
        if (globalPoolToNodProfile[globalPoolId] != nodProfileId) revert PoolNODMismatch();
        if (globalPoolId > type(uint32).max || nodProfileId > type(uint32).max) revert NumericIdOverflow();

        PhaseBand memory phase = _currentPhase();
        gpassToken.safeTransferFrom(payer, address(this), phase.priceGPASS);

        IBYBPositionNFT.MintInput memory input = IBYBPositionNFT.MintInput({
            phaseId: phase.phaseId,
            mintPriceGPASS: phase.priceGPASS,
            // forge-lint: disable-next-line(unsafe-typecast)
            globalPoolNumericId: uint32(globalPoolId),
            // forge-lint: disable-next-line(unsafe-typecast)
            nodProfileNumericId: uint32(nodProfileId),
            sourceType: sourceType,
            originalBuyer: payer
        });

        bool hasInventory;
        if (treasuryInventory.length > 0) {
            (hasInventory, tokenId) = _consumeTreasuryInventory();
        }

        if (hasInventory) {
            bybNft.reissueFromTreasury(receiver, tokenId, input);
        } else {
            if (totalMintedEver >= maxSupply) revert SupplyCapReached();
            tokenId = bybNft.mintTo(receiver, input);
            unchecked {
                totalMintedEver += 1;
            }
        }

        emit BYBDirectPurchased(tokenId, payer, globalPoolId, nodProfileId, phase.phaseId, phase.priceGPASS, sourceType);
    }

    function _consumeTreasuryInventory() internal returns (bool found, uint256 tokenId) {
        while (treasuryInventory.length > 0) {
            tokenId = treasuryInventory[treasuryInventory.length - 1];
            treasuryInventory.pop();
            if (!inTreasuryInventory[tokenId]) continue;
            inTreasuryInventory[tokenId] = false;
            return (true, tokenId);
        }
        return (false, 0);
    }

    function _currentPhase() internal view returns (PhaseBand memory phase) {
        uint256 sold = totalMintedEver;
        uint256 len = phaseBands.length;
        for (uint256 i = 0; i < len; i++) {
            PhaseBand memory b = phaseBands[i];
            if (!b.active) continue;
            if (sold >= b.startSupplyInclusive && sold < b.endSupplyExclusive) {
                return b;
            }
        }
        revert NoActivePhase();
    }

    function _seedDefaultPhases() internal {
        phaseBands.push(PhaseBand({phaseId: 1, startSupplyInclusive: 0, endSupplyExclusive: 10_000_000, priceGPASS: 100, active: true}));
        phaseBands.push(PhaseBand({phaseId: 2, startSupplyInclusive: 10_000_000, endSupplyExclusive: 11_000_000, priceGPASS: 115, active: true}));
        phaseBands.push(PhaseBand({phaseId: 3, startSupplyInclusive: 11_000_000, endSupplyExclusive: 12_000_000, priceGPASS: 130, active: true}));
        phaseBands.push(PhaseBand({phaseId: 4, startSupplyInclusive: 12_000_000, endSupplyExclusive: 13_000_000, priceGPASS: 145, active: true}));
        phaseBands.push(PhaseBand({phaseId: 5, startSupplyInclusive: 13_000_000, endSupplyExclusive: 14_000_000, priceGPASS: 160, active: true}));
        phaseBands.push(PhaseBand({phaseId: 6, startSupplyInclusive: 14_000_000, endSupplyExclusive: 15_000_000, priceGPASS: 175, active: true}));
        phaseBands.push(PhaseBand({phaseId: 7, startSupplyInclusive: 15_000_000, endSupplyExclusive: 16_000_000, priceGPASS: 190, active: true}));
        phaseBands.push(PhaseBand({phaseId: 8, startSupplyInclusive: 16_000_000, endSupplyExclusive: 17_000_000, priceGPASS: 205, active: true}));
        phaseBands.push(PhaseBand({phaseId: 9, startSupplyInclusive: 17_000_000, endSupplyExclusive: 18_000_000, priceGPASS: 220, active: true}));
        phaseBands.push(PhaseBand({phaseId: 10, startSupplyInclusive: 18_000_000, endSupplyExclusive: 19_000_000, priceGPASS: 235, active: true}));
        phaseBands.push(PhaseBand({phaseId: 11, startSupplyInclusive: 19_000_000, endSupplyExclusive: 20_000_000, priceGPASS: 250, active: true}));
        phaseBands.push(PhaseBand({phaseId: 12, startSupplyInclusive: 20_000_000, endSupplyExclusive: 50_000_000, priceGPASS: 250, active: true}));

        for (uint256 i = 0; i < phaseBands.length; i++) {
            PhaseBand memory b = phaseBands[i];
            emit PhaseConfigured(b.phaseId, b.startSupplyInclusive, b.endSupplyExclusive, b.priceGPASS, b.active);
        }
    }
}
