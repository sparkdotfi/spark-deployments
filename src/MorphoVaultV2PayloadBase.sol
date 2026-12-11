// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    IMorphoChainlinkOracleV2FactoryLike,
    IMorphoChainlinkOracleV2Like,
    IMorphoLike,
    IMorphoOracleLike,
    MarketParams
} from "./interfaces/IMorphoLike.sol";

import {
    IMorphoMarketV1AdapterV2FactoryLike,
    IMorphoMarketV1AdapterV2Like,
    IVaultV2FactoryLike,
    IVaultV2Like
} from "./interfaces/IMorphoVaultV2Like.sol";

interface IERC20MinimalLike {

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

    function transfer(address to, uint256 amount) external returns (bool);

}

interface IERC4626MinimalLike {

    function asset() external view returns (address);

    function convertToAssets(uint256 shares) external view returns (uint256);

    function deposit(uint256 assets, address receiver) external returns (uint256 shares);

    function mint(uint256 shares, address receiver) external returns (uint256 assets);

    function previewMint(uint256 shares) external view returns (uint256 assets);

}

/**
 * @title  MorphoVaultV2PayloadBase
 * @notice Step-level helpers for one-shot payloads that create a Morpho Vault V2 with a Morpho
 *         Market V1 adapter V2, and the Morpho Blue markets it lends to, in their constructor.
 *         Each payload's constructor calls them in order, with literal arguments, so it reads as
 *         the deployment itself:
 *           1. oracles and markets, which need no vault role;
 *           2. `_createVault`, `_createAdapter`;
 *           3. owner settings: `setCurator(address(this))`, `setName`, `setSymbol`;
 *           4. curator settings, while every timelock is 0;
 *           5. allocator settings, with the payload as a temporary allocator;
 *           6. `_seedVault`;
 *           7. `_lockAdapter`, `_lockVault`;
 *           8. sentinels, then `_handOver`.
 * @dev    A helper keeps the rules of its own step: a fee recipient before its fee, a relative cap
 *         with every absolute cap, abdications before `abdicate`'s timelock and each contract's
 *         `increaseTimelock` last, and the owner handed over last. Calling steps out of order mostly
 *         reverts by itself: a curator call after `_lockVault` fails its timelock, one before
 *         `setCurator(address(this))` or after `_handOver` fails its role check, and `_handOver`
 *         refuses a vault or adapter that is not locked.
 *         Helpers only wrap a call where they keep a rule or remove the submit-and-execute noise.
 *         Anything else is a direct call in the payload, and `_submitAndExecute` stays available
 *         for a setting no helper covers.
 */
abstract contract MorphoVaultV2PayloadBase {

    /**********************************************************************************************/
    /*** Constants                                                                              ***/
    /**********************************************************************************************/

    address internal constant DEAD = 0x000000000000000000000000000000000000dEaD;

    uint256 internal constant WAD = 1e18;

    // Morpho Blue prices collateral in loan tokens scaled by 1e36.
    uint256 internal constant ORACLE_PRICE_SCALE = 1e36;

    uint256 internal constant BPS = 10_000;

    /**********************************************************************************************/
    /*** Step 1: Oracles                                                                        ***/
    /**********************************************************************************************/

    /**
     * @dev Returns `expected`, creating it through the Morpho Chainlink oracle factory if it has no
     *      code yet, as an oracle that prices `baseVault` shares by `convertToAssets` alone. The
     *      factory deploys with CREATE2 from its own address, so the oracle's address depends only
     *      on the inputs and the salt, not on the caller: anyone creating it first with the same
     *      inputs leaves the same oracle, which is then reused.
     */
    function _getOrCreateVaultOracle(
        address oracleFactory,
        address expected,
        address baseVault,
        uint256 conversionSample,
        uint256 baseTokenDecimals,
        uint256 quoteTokenDecimals,
        bytes32 salt
    )
        internal returns (address oracle)
    {
        if (expected.code.length != 0) return expected;

        oracle = IMorphoChainlinkOracleV2FactoryLike(oracleFactory).createMorphoChainlinkOracleV2(
            baseVault, conversionSample, address(0), address(0), baseTokenDecimals,
            address(0), 1,               address(0), address(0), quoteTokenDecimals,
            salt
        );

        require(oracle == expected, "MorphoVaultV2PayloadBase/unexpected-oracle-address");
    }

    // Requires `oracle` to be made by the factory, so its inputs are immutable.
    function _checkFactoryOracle(address oracleFactory, address oracle) internal view {
        require(
            IMorphoChainlinkOracleV2FactoryLike(oracleFactory).isMorphoChainlinkOracleV2(oracle),
            "MorphoVaultV2PayloadBase/oracle-not-from-factory"
        );
    }

    /**
     * @dev Requires `oracle` to be factory-made and to price `baseVault` shares by `convertToAssets`
     *      alone, with no feeds: the vault's asset is read 1:1 as the loan token. Assumes the
     *      vault's asset and the loan token have the same decimals.
     */
    function _checkVaultOracle(address oracleFactory, address oracle, address baseVault, uint256 conversionSample)
        internal view
    {
        _checkFactoryOracle(oracleFactory, oracle);

        IMorphoChainlinkOracleV2Like oracle_ = IMorphoChainlinkOracleV2Like(oracle);

        require(oracle_.BASE_VAULT()                    == baseVault,        "MorphoVaultV2PayloadBase/oracle-base-vault");
        require(oracle_.BASE_VAULT_CONVERSION_SAMPLE()  == conversionSample, "MorphoVaultV2PayloadBase/oracle-conversion-sample");
        require(oracle_.QUOTE_VAULT()                   == address(0),       "MorphoVaultV2PayloadBase/oracle-quote-vault");
        require(oracle_.QUOTE_VAULT_CONVERSION_SAMPLE() == 1,                "MorphoVaultV2PayloadBase/oracle-quote-sample");

        require(
            oracle_.BASE_FEED_1()  == address(0) && oracle_.BASE_FEED_2()  == address(0) &&
            oracle_.QUOTE_FEED_1() == address(0) && oracle_.QUOTE_FEED_2() == address(0),
            "MorphoVaultV2PayloadBase/oracle-feeds"
        );

        require(oracle_.SCALE_FACTOR() == ORACLE_PRICE_SCALE / conversionSample, "MorphoVaultV2PayloadBase/oracle-scale");

        require(
            oracle_.price() == oracle_.SCALE_FACTOR() * IERC4626MinimalLike(baseVault).convertToAssets(conversionSample),
            "MorphoVaultV2PayloadBase/oracle-price"
        );
    }

    // Requires `oracle` to be factory-made, to read exactly these feeds, no vaults, and this scale.
    function _checkFeedOracle(
        address oracleFactory,
        address oracle,
        address baseFeed1,
        address baseFeed2,
        address quoteFeed1,
        address quoteFeed2,
        uint256 scaleFactor
    )
        internal view
    {
        _checkFactoryOracle(oracleFactory, oracle);

        IMorphoChainlinkOracleV2Like oracle_ = IMorphoChainlinkOracleV2Like(oracle);

        require(
            oracle_.BASE_FEED_1()  == baseFeed1  && oracle_.BASE_FEED_2()  == baseFeed2 &&
            oracle_.QUOTE_FEED_1() == quoteFeed1 && oracle_.QUOTE_FEED_2() == quoteFeed2,
            "MorphoVaultV2PayloadBase/oracle-feeds"
        );

        require(
            oracle_.BASE_VAULT() == address(0) && oracle_.QUOTE_VAULT() == address(0),
            "MorphoVaultV2PayloadBase/oracle-vaults"
        );

        require(oracle_.SCALE_FACTOR() == scaleFactor, "MorphoVaultV2PayloadBase/oracle-scale");
    }

    /**********************************************************************************************/
    /*** Step 1: Markets                                                                        ***/
    /**********************************************************************************************/

    // Whether `_createAndSeedMarket` would seed the market: it has no supply, or does not exist.
    function _needsSeed(address morpho, MarketParams memory marketParams) internal view returns (bool) {
        ( uint128 totalSupplyAssets,,,,, ) = IMorphoLike(morpho).market(_marketId(marketParams));

        return totalSupplyAssets == 0;
    }

    /**
     * @dev Creates `marketParams` on Morpho Blue if it does not exist. If it has no supply, seeds it:
     *      supplies `supplyAssets` on behalf of `DEAD`, posts this contract's whole balance of the
     *      collateral token (at least `collateralValue` worth, in loan tokens, at the oracle price)
     *      and borrows `borrowAssets` to this contract. The borrow gives the market a utilization,
     *      so the AdaptiveCurveIrm rate does not decay from an empty market. The seed position stays
     *      with this contract, which holds no role afterwards.
     *      A market that already has supply is used as it is, so a market created or seeded by
     *      someone else beforehand cannot block the payload.
     * @return seeded Whether this call seeded the market.
     */
    function _createAndSeedMarket(
        address             morpho,
        MarketParams memory marketParams,
        uint256             supplyAssets,
        uint256             borrowAssets,
        uint256             collateralValue
    )
        internal returns (bool seeded)
    {
        ( uint128 totalSupplyAssets,,,, uint128 lastUpdate, ) = IMorphoLike(morpho).market(_marketId(marketParams));

        if (lastUpdate == 0) IMorphoLike(morpho).createMarket(marketParams);

        if (totalSupplyAssets != 0) return false;

        _approve(marketParams.loanToken, morpho, supplyAssets);
        IMorphoLike(morpho).supply(marketParams, supplyAssets, 0, DEAD, "");

        uint256 collateral = IERC20MinimalLike(marketParams.collateralToken).balanceOf(address(this));

        require(
            collateral >= _collateralFor(marketParams.oracle, collateralValue),
            "MorphoVaultV2PayloadBase/seed-collateral-not-funded"
        );

        _approve(marketParams.collateralToken, morpho, collateral);
        IMorphoLike(morpho).supplyCollateral(marketParams, collateral, address(this), "");
        IMorphoLike(morpho).borrow(marketParams, borrowAssets, 0, address(this), address(this));

        return true;
    }

    /**
     * @dev For a market whose collateral is an ERC4626 vault: mints exactly `shares`, paying the
     *      vault's asset. Use it when that asset is also the loan token, so the deposit takes only
     *      what the seed needs and the rest stays for the market supplies and the vault seed.
     */
    function _mintShares(address vault, uint256 shares) internal {
        address asset = IERC4626MinimalLike(vault).asset();

        _approve(asset, vault, IERC4626MinimalLike(vault).previewMint(shares));
        IERC4626MinimalLike(vault).mint(shares, address(this));
    }

    /**
     * @dev For a market whose collateral is an ERC4626 vault: deposits this contract's whole balance
     *      of the vault's asset, if any. Use it when that asset is used for nothing else, so any
     *      funding buffer becomes extra seed collateral.
     */
    function _depositAllInto(address vault) internal {
        address asset   = IERC4626MinimalLike(vault).asset();
        uint256 balance = IERC20MinimalLike(asset).balanceOf(address(this));

        if (balance == 0) return;

        _approve(asset, vault, balance);
        IERC4626MinimalLike(vault).deposit(balance, address(this));
    }

    // Collateral worth `value` loan tokens at the oracle price, rounded up.
    function _collateralFor(address oracle, uint256 value) internal view returns (uint256) {
        uint256 price = IMorphoOracleLike(oracle).price();

        return (value * ORACLE_PRICE_SCALE + price - 1) / price;
    }

    /**********************************************************************************************/
    /*** Step 1: Seed funding, read by the deploy script before the payload exists              ***/
    /**********************************************************************************************/

    /**
     * @dev The `vault` asset needed to mint collateral worth `value` loan tokens. Before a
     *      `convertToAssets` oracle exists, prices shares as it will: `value` worth of assets, with
     *      the asset read 1:1 as the loan token.
     */
    function _vaultCollateralAssets(address vault, address oracle, uint256 value) internal view returns (uint256) {
        uint256 shares;

        if (oracle.code.length != 0) {
            shares = _collateralFor(oracle, value);
        } else {
            uint256 assetsPerWad = IERC4626MinimalLike(vault).convertToAssets(WAD);

            shares = (value * WAD + assetsPerWad - 1) / assetsPerWad;
        }

        return IERC4626MinimalLike(vault).previewMint(shares);
    }

    // `amount` plus `bufferBps`, for price moves between funding and inclusion.
    function _withBuffer(uint256 amount, uint256 bufferBps) internal pure returns (uint256) {
        return amount * (BPS + bufferBps) / BPS;
    }

    /**********************************************************************************************/
    /*** Step 2: Vault and adapter                                                              ***/
    /**********************************************************************************************/

    // The vault's address depends on this contract's address, `asset` and `salt` only.
    function _createVault(address vaultFactory, address asset, bytes32 salt) internal returns (address vault) {
        vault = IVaultV2FactoryLike(vaultFactory).createVaultV2(address(this), asset, salt);
    }

    function _createAdapter(address adapterFactory, address vault, address irm) internal returns (address adapter) {
        adapter = IMorphoMarketV1AdapterV2FactoryLike(adapterFactory).createMorphoMarketV1AdapterV2(vault);

        require(
            IMorphoMarketV1AdapterV2Like(adapter).adaptiveCurveIrm() == irm,
            "MorphoVaultV2PayloadBase/adapter-irm-mismatch"
        );
    }

    /**********************************************************************************************/
    /*** Step 4: Curator settings, every timelock at 0                                          ***/
    /**********************************************************************************************/

    function _setAdapterRegistry(address vault, address adapterRegistry) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setAdapterRegistry, (adapterRegistry)));
    }

    function _addAdapter(address vault, address adapter) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.addAdapter, (adapter)));
    }

    function _addAllocator(address vault, address allocator) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (allocator, true)));
    }

    // The recipient first: a non-zero fee with no recipient reverts. A zero fee sets the recipient only.
    function _setPerformanceFee(address vault, uint256 fee, address recipient) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setPerformanceFeeRecipient, (recipient)));

        if (fee != 0) _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setPerformanceFee, (fee)));
    }

    function _setManagementFee(address vault, uint256 fee, address recipient) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setManagementFeeRecipient, (recipient)));

        if (fee != 0) _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setManagementFee, (fee)));
    }

    function _setForceDeallocatePenalty(address vault, address adapter, uint256 penalty) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setForceDeallocatePenalty, (adapter, penalty)));
    }

    // Allocation reverts on any id with a zero absolute cap, so every id an allocation touches gets
    // one. The relative cap is 100%: below that, deposits into a near-empty vault can revert.
    function _setCaps(address vault, bytes memory idData, uint256 absoluteCap) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseAbsoluteCap, (idData, absoluteCap)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseRelativeCap, (idData, WAD)));
    }

    function _setAdapterCaps(address vault, address adapter, uint256 absoluteCap) internal {
        _setCaps(vault, _adapterIdData(adapter), absoluteCap);
    }

    // The same cap on the market's collateral id and on the market id. Two markets with the same
    // collateral share the collateral id: give it the larger cap, or set it with `_setCaps`.
    function _setMarketCaps(address vault, address adapter, MarketParams memory marketParams, uint256 absoluteCap)
        internal
    {
        _setCaps(vault, _collateralIdData(marketParams.collateralToken), absoluteCap);
        _setCaps(vault, _marketIdData(adapter, marketParams),            absoluteCap);
    }

    /**********************************************************************************************/
    /*** Step 6: Vault seed                                                                     ***/
    /**********************************************************************************************/

    // Deposits this contract's whole balance of the vault's asset, the market seed borrows included,
    // on behalf of `DEAD`, so none is left in the payload.
    function _seedVault(address vault, uint256 minAssets) internal {
        address asset  = IVaultV2Like(vault).asset();
        uint256 assets = IERC20MinimalLike(asset).balanceOf(address(this));

        require(assets >= minAssets, "MorphoVaultV2PayloadBase/vault-seed-not-funded");

        _approve(asset, vault, assets);
        IVaultV2Like(vault).deposit(assets, DEAD);
    }

    /**********************************************************************************************/
    /*** Step 7: Timelocks and abdications, the Sky Atlas policy                                ***/
    /**********************************************************************************************/

    // A.2.2.10.1.1.1.3.3.2. `increaseTimelock` last: its own timelock blocks any later raise.
    function _lockAdapter(address adapter, uint256 shortTimelock, uint256 longTimelock) internal {
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.burnShares.selector,       shortTimelock);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.setSkimRecipient.selector, shortTimelock);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.abdicate.selector,         longTimelock);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.increaseTimelock.selector, longTimelock);
    }

    /**
     * @dev A.2.2.10.1.1.1.3.3.1. The abdications come before `abdicate`'s timelock is raised, and
     *      `increaseTimelock` is raised last. `setIsAllocator` and `setForceDeallocatePenalty` stay
     *      at 0, and `setSendAssetsGate` is timelocked rather than abdicated, as the Atlas requires.
     *      After this, every curator setting needs the timelock.
     */
    function _lockVault(address vault, uint256 shortTimelock, uint256 longTimelock) internal {
        _abdicate(vault, IVaultV2Like.setAdapterRegistry.selector);
        _abdicate(vault, IVaultV2Like.setReceiveSharesGate.selector);
        _abdicate(vault, IVaultV2Like.setSendSharesGate.selector);
        _abdicate(vault, IVaultV2Like.setReceiveAssetsGate.selector);

        _increaseTimelock(vault, IVaultV2Like.setPerformanceFee.selector,          shortTimelock);
        _increaseTimelock(vault, IVaultV2Like.setManagementFee.selector,           shortTimelock);
        _increaseTimelock(vault, IVaultV2Like.setPerformanceFeeRecipient.selector, shortTimelock);
        _increaseTimelock(vault, IVaultV2Like.setManagementFeeRecipient.selector,  shortTimelock);

        _increaseTimelock(vault, IVaultV2Like.addAdapter.selector,          longTimelock);
        _increaseTimelock(vault, IVaultV2Like.removeAdapter.selector,       longTimelock);
        _increaseTimelock(vault, IVaultV2Like.increaseAbsoluteCap.selector, longTimelock);
        _increaseTimelock(vault, IVaultV2Like.increaseRelativeCap.selector, longTimelock);
        _increaseTimelock(vault, IVaultV2Like.setSendAssetsGate.selector,   longTimelock);
        _increaseTimelock(vault, IVaultV2Like.abdicate.selector,            longTimelock);
        _increaseTimelock(vault, IVaultV2Like.increaseTimelock.selector,    longTimelock);
    }

    function _abdicate(address vault, bytes4 selector) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.abdicate, (selector)));
    }

    function _increaseTimelock(address vault, bytes4 selector, uint256 duration) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseTimelock, (selector, duration)));
    }

    function _increaseAdapterTimelock(address adapter, bytes4 selector, uint256 duration) internal {
        _submitAndExecuteOnAdapter(adapter, abi.encodeCall(IMorphoMarketV1AdapterV2Like.increaseTimelock, (selector, duration)));
    }

    /**********************************************************************************************/
    /*** Step 8: Handover                                                                       ***/
    /**********************************************************************************************/

    /**
     * @dev Removes this contract as allocator (`setIsAllocator` has no timelock), hands the curator
     *      role over and then the owner role, and checks this contract keeps no role. Add the
     *      sentinels before: they are owner-set. Refuses a vault or adapter whose `increaseTimelock`
     *      is still 0, so a payload cannot hand over a vault it forgot to lock.
     */
    function _handOver(address vault, address adapter, address curator, address owner) internal {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        require(vault_.timelock(IVaultV2Like.increaseTimelock.selector) != 0, "MorphoVaultV2PayloadBase/vault-not-locked");

        require(
            IMorphoMarketV1AdapterV2Like(adapter).timelock(IMorphoMarketV1AdapterV2Like.increaseTimelock.selector) != 0,
            "MorphoVaultV2PayloadBase/adapter-not-locked"
        );

        if (vault_.isAllocator(address(this))) {
            _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (address(this), false)));
        }

        vault_.setCurator(curator);
        vault_.setOwner(owner);

        require(vault_.owner()                    == owner,   "MorphoVaultV2PayloadBase/owner-not-set");
        require(vault_.curator()                  == curator, "MorphoVaultV2PayloadBase/curator-not-set");
        require(vault_.isAllocator(address(this)) == false,   "MorphoVaultV2PayloadBase/payload-still-allocator");
        require(vault_.isSentinel(address(this))  == false,   "MorphoVaultV2PayloadBase/payload-still-sentinel");
    }

    /**********************************************************************************************/
    /*** Timelocked calls                                                                       ***/
    /**********************************************************************************************/

    // Requires the timelock of `data`'s selector to be 0 and this contract to be the curator.
    function _submitAndExecute(address vault, bytes memory data) internal {
        IVaultV2Like(vault).submit(data);
        _call(vault, data);
    }

    // Requires the adapter timelock of `data`'s selector to be 0 and this contract to be the parent
    // vault's curator.
    function _submitAndExecuteOnAdapter(address adapter, bytes memory data) internal {
        IMorphoMarketV1AdapterV2Like(adapter).submit(data);
        _call(adapter, data);
    }

    function _call(address target, bytes memory data) private {
        ( bool success, bytes memory returnData ) = target.call(data);

        if (!success) {
            assembly ("memory-safe") {
                revert(add(returnData, 32), mload(returnData))
            }
        }
    }

    /**********************************************************************************************/
    /*** Ids                                                                                    ***/
    /**********************************************************************************************/

    // The id data the Morpho Market V1 adapter V2 returns for an allocation (adapter `ids`).

    function _adapterIdData(address adapter) internal pure returns (bytes memory) {
        return abi.encode("this", adapter);
    }

    function _collateralIdData(address collateralToken) internal pure returns (bytes memory) {
        return abi.encode("collateralToken", collateralToken);
    }

    function _marketIdData(address adapter, MarketParams memory marketParams) internal pure returns (bytes memory) {
        return abi.encode("this/marketParams", adapter, marketParams);
    }

    function _marketId(MarketParams memory marketParams) internal pure returns (bytes32) {
        return keccak256(abi.encode(marketParams));
    }

    /**********************************************************************************************/
    /*** Tokens                                                                                 ***/
    /**********************************************************************************************/

    /**
     * @dev Sends this contract's whole balance of `token` to `to`, if it has any. For a payload
     *      that seeds markets without a vault to absorb the seed borrows, so none is left behind.
     */
    function _transferAll(address token, address to) internal {
        uint256 balance = IERC20MinimalLike(token).balanceOf(address(this));

        if (balance == 0) return;

        ( bool success, bytes memory returnData ) =
            token.call(abi.encodeCall(IERC20MinimalLike.transfer, (to, balance)));

        require(
            success && (returnData.length == 0 || abi.decode(returnData, (bool))),
            "MorphoVaultV2PayloadBase/transfer-failed"
        );
    }

    // Tolerates tokens that return nothing from `approve`.
    function _approve(address token, address spender, uint256 amount) internal {
        ( bool success, bytes memory returnData ) =
            token.call(abi.encodeCall(IERC20MinimalLike.approve, (spender, amount)));

        require(
            success && (returnData.length == 0 || abi.decode(returnData, (bool))),
            "MorphoVaultV2PayloadBase/approve-failed"
        );
    }

}
