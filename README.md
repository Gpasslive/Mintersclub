# BYB NFT V1 Specification

## Purpose

BYB is the primary onchain position NFT for MINTERSCLUB entry and future economic-right routing. Each BYB token represents one unique position. The token is minted only on approved collateral deposit and is tagged at issuance with the relevant Network Operating Director context and Global Pool context.

This V1 focuses only on the BYB NFT and the minimum market/vault behavior required to support buy and redeem flows safely.

* * *

## Terminology

### Core naming

* **BYB Token ID**: the primary onchain position identity.
* **NOD**: Network Operating Director.
* **Global Pool ID**: the accounting bucket attached to a NOD profile.
* **Treasury**: protocol-owned address that receives redeemed BYB inventory.
* **Vault/Market**: contract logic that receives collateral, issues BYB, and handles protocol redemption.

### Business meaning

* BYB is a **position NFT**, not a collectible NFT.
* BYB ownership represents control of that specific position.
* Future rights may follow the current owner, but already-accrued or already-paid amounts do not transfer.

* * *

## Design Model

### Recommended V1 architecture

Use a two-layer structure:

1. **BYBPositionNFT**
  * ERC-721 contract
  * stores token metadata, state, and token-level business tags
2. **BYBMarketVault**
  * receives collateral token deposit
  * mints or reissues BYB
  * stores collateral reserves
  * handles eligible redemption
  * routes settlement according to V1 rules

This separation keeps NFT identity stable while allowing business logic to evolve later.

* * *

## Supply Model

* Maximum BYB inventory cap: **50,000,000**
* The cap should be treated as a **position inventory cap**, not a strict lifetime-minted cap.
* Redeemed BYBs move to Treasury inventory and may be reissued later.
* Reissue should reuse an existing token ID from Treasury inventory when available.

### Why

If redeemed BYBs are not reusable, the contract can permanently exhaust supply over time even when positions are returned.

* * *

## Asset Standard

* BYB should be implemented as **ERC-721**.
* One BYB = one unique position.
* Token transfers are allowed subject to business restrictions and emergency controls.

* * *

## Core Business Rules

### Buy

A user buys BYB by depositing the configured collateral token into the vault.

On successful buy:

1. system validates that the chosen Global Pool context is active and valid
2. system determines current phase and price
3. system receives collateral
4. system records all mint-time business tags
5. system mints a new BYB or reissues one from Treasury inventory
6. system transfers the BYB to the buyer

### Redeem

Use the term **Redeem**, not Refund.

On successful redeem:

1. holder submits eligible BYB
2. system verifies redemption lock has expired
3. system verifies token class is redemption-eligible
4. system transfers the BYB to Treasury inventory
5. system pays the stored redemption value according to the token’s mint-time backing rule

### Redemption lock

* Minimum holding period before protocol redemption: **90 days from mint/reissue activation timestamp**

### Redemption eligibility

For V1, safest logic is:

* **Admin-direct class may be protocol redeemable after the lock period**
* **Referred class is not protocol redeemable through the contract**
* Referred holders exit through transfer, resale, or private settlement outside protocol redemption

This avoids breaking already-settled referral economics.

* * *

## Mint Source Classes

Each BYB must record the mint source class.

Recommended values:

* `ADMIN_DIRECT`
* `REFERRED`
* `TREASURY_REISSUE_ADMIN`
* `TREASURY_REISSUE_REFERRED`

At minimum for V1, keep:

* `ADMIN_DIRECT`
* `REFERRED`

### Meaning

* `ADMIN_DIRECT`: eligible for protocol redemption after lock if redemption is enabled
* `REFERRED`: no protocol redemption path; settlement is final from protocol side

* * *

## Economic-Right Tagging

Each BYB should carry an onchain business tag for future settlement and rights routing.

### Principle

BYB Token ID is the primary position key.The token should be tagged at mint with:

* NOD context
* Global Pool ID
* economic-right class
* settlement lineage context

### Recommended token business fields

* `tokenId`
* `globalPoolId`
* `nodProfileId` or `networkOperatorTag`
* `mintSource`
* `economicRightClass`
* `collateralToken`
* `collateralAmount`
* `mintedAt`
* `activatedAt`
* `redeemEligibleAt`
* `seriesId`
* `status`
* `originalBuyer`
* `currentRedemptionAllowed`

Optional future-facing fields:

* `referrerAddress`
* `referrerPositionId`
* `settlementContextHash`

### Important rule

Admin changing the default collateral token later must affect **future mints only**. Each BYB must remember the exact collateral token and amount associated with its own issuance.

* * *

## NOD and Global Pool Mapping

### Locked rule

* A dedicated **Global Pool ID** is attached to a **NOD profile**
* Only **ADMIN** or an approved **NOD** can create/run a Global Pool
* BYB does not create a pool
* BYB is only tagged to an **existing active Global Pool ID** at issuance

### Invariant

* `globalPoolId` should be fixed on the BYB at mint/reissue activation
* later transfer of the BYB should **not** rewrite its original pool tag

This preserves contribution lineage and future accounting clarity.

* * *

## PARTNER NFT Future Provision

This is future-facing only, but storage should be reserved now.

Provision to support later logic:

* a NOD profile has one dedicated `globalPoolId`
* when the NOD deposits an active **PARTNER NFT**, that NOD becomes eligible for **1 share** in monthly Global Pool payout
* Global Pool share calculation and monthly distribution should be handled in a separate payout engine, not in BYB buy/redeem logic

BYB only needs enough tagging to support that future engine.

* * *

## Phase Pricing

### Requirement

Price should be able to auto-increase according to a phase table.

### Recommended V1 method

Use **supply-band phase pricing**, not time-based pricing.

Example structure:

* Phase 1: sold inventory band A -> price X
* Phase 2: sold inventory band B -> price Y
* Phase 3: sold inventory band C -> price Z

### Rule

At issuance time, store:

* `seriesId` or `phaseId`
* actual `collateralAmount`

That means a BYB always remembers the backing/value rule it was issued under.

### Benefit

* onchain transparent
* deterministic
* no timezone/date ambiguity
* easy to audit

* * *

## Redemption Value Logic

For V1, the cleanest rule is:

* each BYB remembers its own `collateralToken` and `collateralAmount`
* redemption value comes from the token’s stored issuance backing rule

This prevents confusion when future phases or collateral tokens change.

* * *

## Treasury Inventory Model

When a token is redeemed:

* token goes to Treasury inventory
* token is not burned
* Treasury inventory may be reissued later

### Reissue principle

* same token ID can be reused
* new owner receives only future rights from the new activation onward
* no historical payouts or backlog move to the new owner

* * *

## State Model

Recommended token states:

* `ACTIVE`
* `LOCKED_REDEEM` (optional explicit pre-maturity state)
* `REDEEMABLE`
* `TREASURY_HELD`
* `PAUSED_RESTRICTED` (optional emergency state if needed)

### Simplified V1

If keeping it minimal:

* `ACTIVE`
* `REDEEMABLE`
* `TREASURY_HELD`

State transition idea:

1. buy or reissue -> `ACTIVE`
2. after 90 days and if eligible -> `REDEEMABLE`
3. redeem -> `TREASURY_HELD`
4. reissue from treasury -> `ACTIVE`

* * *

## Transfer Rules

### V1 recommendation

* transfers allowed while token is active
* Treasury-held inventory is non-circulating until reissued
* emergency pause should exist

### Important note

Transfer of BYB changes current position owner, but should not erase original issuance tags like Global Pool ID, series, or original mint source.

* * *

## Settlement Safety

This is a critical V1 rule.

### Conflict to avoid

If referral commission is settled immediately onchain at buy time, then protocol-wide free redemption cannot be safely offered to all buyers, because the original collateral has already been distributed.

### Therefore

* referred purchases should be final from protocol redemption side
* admin-direct eligible class may redeem after the lock period if configured

This keeps buy-side settlement stable.

* * *

## Collateral Token Configuration

### Requirement

Admin may change the BYB collateral token contract address in future.

### Safe implementation rule

* changing default collateral token affects **future mints only**
* old tokens continue using the collateral token and amount stored in their own token record

### Admin controls required

* set default collateral token
* activate/deactivate accepted collateral token
* set phase table for future issues

* * *

## Admin Controls

Recommended V1 admin capabilities:

* set Treasury address
* set Vault address
* set default collateral token for future mints
* set/activate/deactivate phase table
* set redemption lock period
* enable/disable buy
* enable/disable redeem for eligible class
* pause/unpause system
* approve/revoke pool validity
* approve/revoke NOD operator validity
* update metadata base URI
* recover unsupported tokens accidentally sent to contract

### Strong recommendation

Use role-based access control and emergency pause protection.

* * *

## Validation Rules at Buy Time

At minimum, buy should fail if:

* pool does not exist
* pool is inactive
* NOD profile is invalid where required
* chosen collateral token is not approved for the active phase
* payment amount is incorrect
* max inventory cap would be exceeded
* buying is paused

* * *

## Validation Rules at Redeem Time

Redeem should fail if:

* caller is not owner or approved operator
* token is Treasury-held
* redemption lock has not expired
* token class is not redemption-eligible
* redeem is globally paused
* vault has insufficient reserved collateral for that eligible redemption class

* * *

## Required Events

Recommended V1 events:

* `BYBPurchased(tokenId, buyer, globalPoolId, nodProfileId, collateralToken, collateralAmount, phaseId, mintSource)`
* `BYBRedeemed(tokenId, owner, treasury, collateralToken, redeemAmount)`
* `BYBReissued(tokenId, buyer, globalPoolId, nodProfileId, collateralToken, collateralAmount, phaseId, mintSource)`
* `CollateralTokenUpdated(oldToken, newToken)`
* `PhaseConfigured(phaseId, supplyStart, supplyEnd, collateralToken, price, active)`
* `TreasuryUpdated(oldTreasury, newTreasury)`
* `GlobalPoolStatusUpdated(globalPoolId, active)`
* `NODProfileStatusUpdated(nodProfileId, active)`
* `RedeemLockUpdated(oldValue, newValue)`
* `BuyStatusUpdated(active)`
* `RedeemStatusUpdated(active)`
* `EmergencyPause(status)`

* * *

## Function Set for V1

Recommended external/user functions:

* `buy(uint256 quantity, bytes buyContext)`
* `redeem(uint256[] tokenIds)`
* `quoteBuy(uint256 quantity)`
* `quoteRedeem(uint256[] tokenIds)`
* `isRedeemable(uint256 tokenId)`
* `getTokenBusinessData(uint256 tokenId)`

Recommended admin functions:

* `setTreasury(address treasury)`
* `setDefaultCollateralToken(address token)`
* `configurePhase(...)`
* `setGlobalPoolStatus(bytes32 globalPoolId, bool active)`
* `setNODProfileStatus(bytes32 nodProfileId, bool active)`
* `setRedeemLock(uint256 duration)`
* `setBuyEnabled(bool enabled)`
* `setRedeemEnabled(bool enabled)`
* `pause()`
* `unpause()`

* * *

## What V1 Should Not Try to Do Yet

To keep V1 safe and focused, do **not** include the following in the first release:

* full P2P marketplace listing/bidding/auction logic
* monthly Global Pool payout engine
* full referral network commission engine inside BYB NFT contract
* automatic historical payout reassignment on transfer
* complex off-chain identity or KYC linkage

These can be layered later.

* * *

## Locked V1 Summary

### Core position logic

* BYB is an ERC-721 position NFT
* BYB Token ID is the primary onchain identity
* max inventory cap is 50,000,000
* buy mints or reissues BYB only on approved collateral deposit
* redeem transfers the BYB to Treasury inventory instead of burning it
* Treasury-held inventory can later be reissued

### Tagging logic

* each BYB is tagged with NOD context and Global Pool ID
* Global Pool ID belongs to a NOD profile, not to the BYB
* only ADMIN or approved NOD can create/run Global Pools
* BYB only references an existing active Global Pool ID

### Redemption logic

* use the term `Redeem`, not `Refund`
* minimum redemption lock is 90 days
* safest V1 logic: only admin-direct class is protocol redeemable
* referred class is final from protocol redemption side

### Price and collateral logic

* phase pricing should auto-increase by supply bands
* each token stores its own phase, collateral token, and collateral amount
* admin collateral-token changes affect future mints only

### Future provision

* reserve future compatibility for PARTNER NFT monthly share logic tied to NOD and Global Pool ID
* payout engine should be separate from BYB core contract

* * *

## Payout Tracking and Buyer Verification

### Locked payout-history rule

* all BYB-linked payouts should be tagged onchain with the relevant `tokenId` context
* the platform UX ledger should index and display that payout history for each BYB
* a future buyer should be able to review historical payout activity, usage history, activation status, and other value signals before buying
* the buyer should also be able to cross-verify those records against onchain data

### Important interpretation rule

* historical payout records remain attached to the BYB token lineage for valuation and transparency
* already-paid historical payouts do **not** move again or become claimable again by a new owner
* resale transfers current status and future economic rights only

### Recommended implementation approach

For V1, keep the source of truth split cleanly:

* smart contracts emit structured events tagged with `tokenId`
* the UX ledger indexes those events and presents readable BYB history
* projected future payout scope should be shown in UX as an estimate based on current status and business rules, not as an onchain guaranteed claim unless explicitly supported by contract state

### Final Contract Blueprint

### Contract split

Use two contracts for V1:

1. **BYBPositionNFT**
  
  * ERC-721 position NFT
  * owns token identity
  * stores token business state
  * allows controlled mint/reissue and transfer rules
2. **BYBMarketVault**
  
  * accepts GPASS collateral
  * handles direct buy flow
  * handles protocol redeem for eligible unused admin-direct BYB
  * holds collateral reserves for redeemable inventory
  * manages phase pricing
  * reissues treasury-held BYB inventory

This keeps NFT identity stable and business logic modular.

* * *

## Contract 1: BYBPositionNFT

### Standard

* ERC-721
* enumerable optional
* URI storage optional if metadata is static by base URI
* access control required
* pause support recommended

### Primary purpose

* represent each BYB as one unique token position
* persist token-level business tags
* expose token business data to market contract and UX

### Core token storage

Each token should maintain a compact onchain record.

Recommended struct:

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

### Field meaning

* `mintedAt`: initial mint/reissue timestamp
* `activatedAt`: first custodial activation timestamp, zero if never activated
* `lastTransferAt`: latest transfer timestamp
* `phaseId`: phase/pricing band at mint or reissue
* `mintPriceGPASS`: actual buy price paid in GPASS
* `globalPoolNumericId`: active Global Pool reference at issuance
* `nodProfileNumericId`: active NOD reference at issuance
* `sourceType`: class of issuance
* `tokenState`: ACTIVE / TREASURY_HELD / PAUSED_RESTRICTED etc
* `activatedOnce`: irreversible flag; once true, token is never protocol-redeemable again
* `currentlyClaimed`: token is currently deposited in custodial wallet and activating an account
* `redeemDisabled`: explicit kill switch for token-level redemption if ever required by admin/compliance logic

### Source type enum recommendation

    enum SourceType {
        ADMIN_DIRECT,
        CUSTODIAL_DIRECT,
        P2P_REISSUE,
        OTHER
    }

For minimal V1, `ADMIN_DIRECT` and `CUSTODIAL_DIRECT` are enough.

### Token state enum recommendation

    enum TokenState {
        ACTIVE,
        TREASURY_HELD,
        PAUSED_RESTRICTED
    }

### NFT roles

* `DEFAULT_ADMIN_ROLE`
* `MINTER_ROLE` -> only market/vault contract
* `STATE_ROLE` -> allowed backend/operator contract for claim/unclaim state updates
* `PAUSER_ROLE`
* `URI_MANAGER_ROLE`

### Core NFT functions

#### Admin / operator

* `mintTo(address to, MintInput calldata input) returns (uint256 tokenId)`
* `reissueFromTreasury(address to, uint256 tokenId, MintInput calldata input)`
* `moveToTreasury(uint256 tokenId)`
* `markActivated(uint256 tokenId)`
* `markUnclaimed(uint256 tokenId)`
* `setTokenRedeemDisabled(uint256 tokenId, bool disabled)`
* `setBaseURI(string calldata newBaseURI)`
* `pause()`
* `unpause()`

#### Public / view

* `getBYBData(uint256 tokenId) external view returns (BYBData memory)`
* `isCurrentlyClaimed(uint256 tokenId) external view returns (bool)`
* `wasEverActivated(uint256 tokenId) external view returns (bool)`
* `isTreasuryHeld(uint256 tokenId) external view returns (bool)`

### Claim / activation logic

#### Locked rule

When a BYB is deposited into custodial wallet for account activation:

* set `currentlyClaimed = true`
* if first time, set `activatedOnce = true` and `activatedAt = block.timestamp`

When claimed BYB is withdrawn out of custodial wallet:

* set `currentlyClaimed = false`
* account access should be revoked offchain / in linked business logic
* `activatedOnce` remains `true` forever

### Transfer logic

* normal owner transfers allowed while token state is ACTIVE and not custodial-locked by platform rules
* treasury-held tokens are non-circulating
* after each transfer, `lastTransferAt` updates
* transfer does not erase pool, NOD, phase, or activation lineage

### Hooks / restrictions

* block public transfer if token is treasury-held
* optional: block public transfer when token is currently claimed in custodial wallet, unless platform first unclaims it

This is recommended to prevent mismatch between wallet ownership and active custodial status.

* * *

## Contract 2: BYBMarketVault

### Primary purpose

* process direct BYB purchases using GPASS
* hold redeemable collateral reserve
* handle protocol redemption for unused admin-direct BYB
* maintain phase table and current pricing
* reuse treasury-held inventory when available

### Market roles

* `DEFAULT_ADMIN_ROLE`
* `TREASURY_MANAGER_ROLE`
* `PHASE_MANAGER_ROLE`
* `POOL_MANAGER_ROLE`
* `PAUSER_ROLE`

### Core vault storage

Recommended main variables:

    address public gpassToken;
    address public treasury;
    address public bybNft;
    uint256 public maxSupply;
    uint256 public totalIssued;
    uint256 public totalTreasuryHeld;
    bool public buyEnabled;
    bool public redeemEnabled;

### Phase table struct

    struct PhaseBand {
        uint32 phaseId;
        uint32 startSupplyInclusive;
        uint32 endSupplyExclusive;
        uint32 priceGPASS;
        bool active;
    }

### Locked pricing table

* `0 - 10,000,000` => `100 GPASS`
* `10,000,000 - 11,000,000` => `115 GPASS`
* `11,000,000 - 12,000,000` => `130 GPASS`
* `12,000,000 - 13,000,000` => `145 GPASS`
* `13,000,000 - 14,000,000` => `160 GPASS`
* `14,000,000 - 15,000,000` => `175 GPASS`
* `15,000,000 - 16,000,000` => `190 GPASS`
* `16,000,000 - 17,000,000` => `205 GPASS`
* `17,000,000 - 18,000,000` => `220 GPASS`
* `18,000,000 - 19,000,000` => `235 GPASS`
* `19,000,000 - 20,000,000` => `250 GPASS`
* `20,000,000 - 50,000,000` => `250 GPASS`

### Pool validation storage

Recommended:

    mapping(uint256 => bool) public activeGlobalPool;
    mapping(uint256 => bool) public activeNodProfile;
    mapping(uint256 => uint256) public globalPoolToNodProfile;

### Treasury inventory queue

For reissue, recommended minimal inventory queue:

    uint256[] internal treasuryInventory;
    uint256 internal treasuryCursor;

Alternative is a stack/pop model. Simpler is fine.

* * *

## Market flows

### 1. Direct buy flow

User buys BYB directly from system using GPASS.

Recommended function:

    function buyDirect(uint256 globalPoolId, uint256 nodProfileId) external returns (uint256 tokenId)

Flow:

1. verify buy enabled
2. verify current supply under 50M cap
3. verify `globalPoolId` is active
4. verify `nodProfileId` is active and matches pool
5. compute current phase price from `totalIssued`
6. pull exact GPASS from buyer
7. select token to issue:
  * if treasury inventory available -> reissue one tokenId
  * else mint new tokenId
8. create token data:
  * `sourceType = ADMIN_DIRECT` or `CUSTODIAL_DIRECT` according to entry route
  * `mintPriceGPASS = current phase price`
  * `activatedOnce = false`
  * `currentlyClaimed = false`
  * `tokenState = ACTIVE`
9. transfer NFT to buyer or custodial wallet according to route
10. increment `totalIssued` only on first-time mint, not on treasury reissue
11. emit buy event

### 2. Custodial purchase flow

If user does not already hold BYB, custodial backend may swap USDT to GPASS offchain/backend-side and call market using GPASS.

Contract view:

* market still receives GPASS only
* no onchain USDT swap logic in V1

Recommended function:

    function buyToCustodial(address custodialWallet, uint256 globalPoolId, uint256 nodProfileId) external returns (uint256 tokenId)

This may be restricted to trusted operator/backend.

### 3. Protocol redemption flow

Only for unused eligible direct-buy BYB.

Recommended function:

    function redeemUnused(uint256 tokenId) external

Redeem checks:

* redeem enabled
* caller owns token or is approved
* token state is ACTIVE
* `sourceType` is protocol-redeem-eligible class
* `activatedOnce == false`
* `currentlyClaimed == false`
* `redeemDisabled == false`

Redeem result:

1. move NFT to treasury
2. pay caller exact stored `mintPriceGPASS`
3. push tokenId into treasury inventory
4. emit redemption event

### Locked redemption rule

* direct buyer can redeem anytime before activation
* redemption amount is the exact original buy price stored in that token
* once token is ever activated, redemption is permanently disabled

### 4. Claim activation flow

Recommended function callable by trusted platform operator:

    function markClaimedForCustodialActivation(uint256 tokenId) external

Checks:

* token exists
* token not treasury-held
* token not already claimed

Effects:

* NFT contract marks `currentlyClaimed = true`
* if first time, also `activatedOnce = true`
* token becomes permanently non-redeemable by protocol

### 5. Unclaim / withdraw flow

Recommended function callable by trusted platform operator when holder withdraws from custodial wallet:

    function releaseClaimedToken(uint256 tokenId, address to) external

Effects:

* `currentlyClaimed = false`
* transfer token to destination wallet
* offchain/business layer revokes old account active access immediately

* * *

## Redemption matrix

| Source type | Activated once | Currently claimed | Protocol redeem? | Redeem amount |
| --- | --- | --- | --- | --- |
| ADMIN_DIRECT | No  | No  | Yes | Original buy price |
| ADMIN_DIRECT | Yes | Yes/No | No  | 0   |
| CUSTODIAL_DIRECT | Yes | Yes/No | No  | 0   |
| P2P_REISSUE | Yes/No | Yes/No | No  | 0   |

This is the safest locked V1 behavior.

* * *

## Events

### NFT contract events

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
    event BYBMovedToTreasury(uint256 indexed tokenId);
    event BYBTokenRedeemDisabled(uint256 indexed tokenId, bool disabled);

### Market/vault events

    event BYBDirectPurchased(
        uint256 indexed tokenId,
        address indexed buyer,
        uint256 indexed globalPoolId,
        uint256 nodProfileId,
        uint256 phaseId,
        uint256 priceGPASS
    );
    
    event BYBRedeemed(
        uint256 indexed tokenId,
        address indexed owner,
        uint256 redeemAmountGPASS
    );
    
    event PhaseConfigured(uint256 indexed phaseId, uint256 startSupply, uint256 endSupply, uint256 priceGPASS, bool active);
    event BuyStatusSet(bool enabled);
    event RedeemStatusSet(bool enabled);
    event TreasurySet(address indexed oldTreasury, address indexed newTreasury);
    event GlobalPoolStatusSet(uint256 indexed globalPoolId, bool active);
    event NODProfileStatusSet(uint256 indexed nodProfileId, bool active);

### Payout-history event suggestion for future linkage

To support BYB history verification in UX:

    event BYBPayoutTagged(
        uint256 indexed tokenId,
        address indexed beneficiary,
        uint8 indexed payoutType,
        uint256 amount,
        bytes32 contextHash
    );

UX ledger can index these by `tokenId` and display payout lineage.

* * *

## P2P marketplace scope

### Business rule locked

* claimed/used BYB may be resold
* resale moves current status and future economic rights
* historical payouts remain visible for valuation
* already-paid instant payouts do not become payable again

### V1 contract recommendation

Do **not** build full P2P escrow marketplace in the first Solidity release.

V1 should support:

* free transfer of non-custodial active BYB
* event/history continuity by tokenId

P2P listing/escrow/custom-price purchase can be phase 2.

* * *

## Metadata / UX fields

Recommended metadata-facing labels:

* `name`: BYB #tokenId
* `description`: Position NFT with Economic Rights
* `attributes`:
  * phase
  * mint price
  * current state
  * activated once
  * currently claimed
  * NOD tag
  * Global Pool ID
  * redemption eligible

History and projected future scope should come from indexed ledger + backend, not from immutable metadata JSON alone.

* * *

## Security requirements

* reentrancy guard on buy and redeem
* safe ERC20 transfer handling
* role-based access control
* pause on both contracts
* explicit treasury address validation
* no arbitrary admin withdrawal of reserved redeemable collateral without policy
* block accidental transfer of treasury-held tokens

* * *

## Open items intentionally deferred from V1 Solidity

* full NOD profile registry contract
* full Global Pool monthly payout engine
* onchain custom-price P2P escrow marketplace
* multi-token collateral support beyond future upgrade hooks
* detailed rights valuation logic onchain

* * *

## Recommended implementation sequence

1. BYBPositionNFT storage and role model
2. BYBMarketVault pricing table and buy/redeem flows
3. treasury inventory reissue logic
4. claim/unclaim integration hooks
5. payout-tag event schema
6. metadata + UX indexing support

* * *

## Recommended Next Step

After this blueprint, the next deliverable should be:

1. Solidity interface definitions
2. storage-efficient struct refinement
3. exact function signatures and access modifiers
4. custom errors and revert matrix
5. first implementation draft
