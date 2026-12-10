// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import {
    IMorphoChainlinkOracleV2FactoryLike,
    IMorphoChainlinkOracleV2Like,
    IMorphoLike,
    MarketParams
} from "../../interfaces/IMorphoLike.sol";

import {
    IMorphoMarketV1AdapterV2FactoryLike,
    IMorphoMarketV1AdapterV2Like,
    IVaultV2FactoryLike,
    IVaultV2Like
} from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC4626MinimalLike, MorphoVaultV2PayloadBase } from "../../MorphoVaultV2PayloadBase.sol";

interface IERC20Like {

    function balanceOf(address account) external view returns (uint256);

}

interface IERC4626Like {

    function convertToAssets(uint256 shares) external view returns (uint256);

}

/**
 * @title  XLayerSparkBlueChipUSDCVaultConfig
 * @notice Everything specific to this vault: addresses, roles, fees, timelocks, markets and seeds.
 *         The payload, Deploy.s.sol and the tests all read it from here.
 */
abstract contract XLayerSparkBlueChipUSDCVaultConfig is MorphoVaultV2PayloadBase {

    /**********************************************************************************************/
    /*** Morpho on X Layer. Not in spark-address-registry yet: hard-coded until they are added.   ***/
    /**********************************************************************************************/

    // morpho-org/sdks addresses.ts, as used by spark-spell-pipeline cycles/20261119/morpho-vault.

    address internal constant MORPHO           = 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5;
    address internal constant IRM              = 0x5688FF1aBC4089cB69dC0F56727E696A49D77E24;  // AdaptiveCurveIrm
    address internal constant VAULT_FACTORY    = 0x63D6eAc0d16D57dd131D9023ADb060277d3237d7;
    address internal constant ADAPTER_FACTORY  = 0xDD0FC0c74bd89A9C6623202473E75CbF472b33A4;
    address internal constant ADAPTER_REGISTRY = 0xe9F2A824Eb33B97D0F7b3266A569d71342104829;
    address internal constant ORACLE_FACTORY   = 0x625Eb26d759ef8077202d4a5A63098B4B28616Db;

    // Tokens and feeds not in spark-address-registry yet.

    address internal constant SPUSDG  = 0x79fa5824C20a769639d5F80A0B16ad29fF226Dfc;  // spark-deployments 20261202-xlayer-spark-spUSDG
    address internal constant XBTC    = 0xb7C00000bcDEeF966b20B3D884B98E64d2b06b4f;
    address internal constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;  // Chainlink BTC/USD

    /**********************************************************************************************/
    /*** Deployment configuration. Review every value for each new deployment.                ***/
    /**********************************************************************************************/

    // Vault

    address internal constant ASSET = XLayer.USDC;

    string  internal constant VAULT_NAME   = "Spark Blue Chip USDC";
    string  internal constant VAULT_SYMBOL = "sparkUSDCbc";
    bytes32 internal constant VAULT_SALT   = keccak256("spark.xlayer.sparkBlueChipUSDCVault");

    // Final roles

    address internal constant OWNER   = XLayer.SPARK_EXECUTOR;
    address internal constant CURATOR = 0x0f963A8A8c01042B69054e787E5763ABbB0646A3;  // 2-of-2: Spark 0x50c7…F9B2 and Soter Labs 0xAB57…38Eb

    address internal constant ALLOCATOR_RELAYER = XLayer.ALM_RELAYER_MULTISIG;
    address internal constant ALLOCATOR_PAU     = XLayer.SPUSDC_PAU_ADMINISTERED_AGENT;  // added on the live vault by GOV-385

    address internal constant SENTINEL_SOTER = 0xf5748bBeFa17505b2F7222B23ae11584932C908B;
    address internal constant SENTINEL_SPARK = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;

    // Fees and allocator settings

    uint256 internal constant PERFORMANCE_FEE           = 0.1e18;  // 10%
    address internal constant PERFORMANCE_FEE_RECIPIENT = XLayer.SPUSDC_PAU_ALM_PROXY;
    uint256 internal constant MANAGEMENT_FEE            = 0;
    address internal constant MANAGEMENT_FEE_RECIPIENT  = XLayer.SPUSDC_PAU_ALM_PROXY;
    uint256 internal constant FORCE_DEALLOCATE_PENALTY  = 0;

    // The maximum Morpho allows, 200% APR. 0 (the default) would distribute no interest.
    uint256 internal constant MAX_RATE = 200e16 / uint256(365 days);

    uint256 internal constant ADAPTER_ABSOLUTE_CAP = type(uint128).max;

    // Timelocks, the Sky Atlas minimums (A.2.2.10.1.1.1.3.3.1 vault, A.2.2.10.1.1.1.3.3.2 adapter)

    uint256 internal constant TIMELOCK_LONG  = 7 days;
    uint256 internal constant TIMELOCK_SHORT = 3 days;

    // Seeds. A market without supply gets MARKET_SEED_SUPPLY supplied on behalf of 0xdEaD and a
    // MARKET_SEED_BORROW borrow (90% utilization) against MARKET_SEED_COLLATERAL_VALUE of collateral.

    uint256 internal constant MARKET_SEED_SUPPLY           = 1e6;
    uint256 internal constant MARKET_SEED_BORROW           = 0.9e6;
    uint256 internal constant MARKET_SEED_COLLATERAL_VALUE = 1.8e6;
    uint256 internal constant VAULT_SEED_MIN_ASSETS        = 1e6;

    // Oracles

    // Existing factory oracles, reused: spUSDC by convertToAssets (sample 1e8); xBTC by Chainlink BTC/USD.
    address internal constant ORACLE_SPUSDC = 0xDe060edE08aDf62E923ef5861dBA115520980a5D;
    address internal constant ORACLE_XBTC   = 0x0ADB0ed5404025f4542ffB1c1Ef2693a27b727F6;

    uint256 internal constant ORACLE_SPUSDC_SAMPLE       = 1e8;
    uint256 internal constant ORACLE_XBTC_SCALE_FACTOR   = 1e26;

    // spUSDG by convertToAssets (sample 1e18), created by the payload if it does not exist yet. The
    // factory's CREATE2 address depends only on these inputs and the salt, so it is known in advance.
    address internal constant ORACLE_SPUSDG        = 0xAB23A425329b4885cA9D2fE5537b9C36E5aEdA2B;
    uint256 internal constant ORACLE_SPUSDG_SAMPLE = 1e18;
    bytes32 internal constant ORACLE_SPUSDG_SALT   = bytes32(0);

    // Markets

    struct Market {
        address collateralToken;
        address oracle;
        uint256 lltv;
        uint256 cap;            // absolute cap on both the collateral id and the market id, in USDC
        bool    vaultCollateral;  // the seed collateral is minted from the collateral vault's asset
    }

    function _markets() internal pure returns (Market[] memory markets) {
        markets = new Market[](3);

        markets[0] = Market(XLayer.SPARK_VAULT_V2_SPUSDC, ORACLE_SPUSDC, 0.965e18, 100_000_000e6, true);
        markets[1] = Market(XBTC,                         ORACLE_XBTC,   0.86e18,   10_000_000e6, false);
        markets[2] = Market(SPUSDG,                       ORACLE_SPUSDG, 0.945e18, 100_000_000e6, true);
    }

    function _allocators() internal pure returns (address[] memory allocators) {
        allocators = new address[](2);

        allocators[0] = ALLOCATOR_RELAYER;
        allocators[1] = ALLOCATOR_PAU;
    }

    function _sentinels() internal pure returns (address[] memory sentinels) {
        sentinels = new address[](2);

        sentinels[0] = SENTINEL_SOTER;
        sentinels[1] = SENTINEL_SPARK;
    }

    uint256 internal constant XLAYER = 196;

    /**********************************************************************************************/
    /*** Derived values                                                                         ***/
    /**********************************************************************************************/

    function _marketParams() internal pure returns (MarketParams[] memory marketParams) {
        Market[] memory markets = _markets();

        marketParams = new MarketParams[](markets.length);

        for (uint256 i; i < markets.length; ++i) {
            marketParams[i] = MarketParams({
                loanToken       : ASSET,
                collateralToken : markets[i].collateralToken,
                oracle          : markets[i].oracle,
                irm             : IRM,
                lltv            : markets[i].lltv
            });
        }
    }

    /**
     * @dev The tokens the payload needs at its address before it is deployed: for each market
     *      without supply, its net USDC (supply minus borrow) and its seed collateral, plus
     *      `collateralBufferBps` for moves before inclusion; and the vault seed. For a vault
     *      collateral (spUSDC, spUSDG) the funding is the vault's asset (USDC, USDG), which the
     *      payload deposits into the vault before posting the shares.
     *      A market whose oracle does not exist yet (spUSDG before its first deployment) is priced
     *      as the oracle will price it, `convertToAssets`, so 1 share is worth `convertToAssets(1)`.
     */
    function _seedFunding(uint256 collateralBufferBps)
        internal view returns (address[] memory tokens, uint256[] memory amounts)
    {
        require(VAULT_SEED_MIN_ASSETS >= MARKET_SEED_SUPPLY, "XLayerSparkBlueChipUSDCVaultConfig/vault-seed-below-market-supply");

        Market[]       memory markets      = _markets();
        MarketParams[] memory marketParams = _marketParams();

        tokens  = new address[](markets.length + 1);
        amounts = new uint256[](markets.length + 1);

        tokens[0]  = ASSET;
        amounts[0] = VAULT_SEED_MIN_ASSETS;

        for (uint256 i; i < markets.length; ++i) {
            tokens[i + 1] = markets[i].vaultCollateral
                ? IERC4626MinimalLike(markets[i].collateralToken).asset()
                : markets[i].collateralToken;

            if (!_needsSeed(marketParams[i])) continue;

            require(
                tokens[i + 1] != ASSET,
                "XLayerSparkBlueChipUSDCVaultConfig/cannot-seed-loan-token-vault-collateral"
            );

            amounts[0] += MARKET_SEED_SUPPLY - MARKET_SEED_BORROW;

            uint256 collateral;

            if (markets[i].vaultCollateral) {
                // Assets worth MARKET_SEED_COLLATERAL_VALUE: the oracle reads the vault's asset 1:1 as USDC.
                collateral = IERC4626Like(markets[i].collateralToken).convertToAssets(
                    markets[i].oracle.code.length == 0
                        ? _vaultSharesFor(markets[i].collateralToken, MARKET_SEED_COLLATERAL_VALUE)
                        : _collateralFor(markets[i].oracle, MARKET_SEED_COLLATERAL_VALUE)
                ) + 1;
            } else {
                collateral = _collateralFor(markets[i].oracle, MARKET_SEED_COLLATERAL_VALUE);
            }

            amounts[i + 1] = collateral * (10_000 + collateralBufferBps) / 10_000;
        }
    }

    // A market with no supply, which the payload seeds. A market not created yet has no supply.
    function _needsSeed(MarketParams memory marketParams) internal view returns (bool) {
        ( uint128 totalSupplyAssets,,,,, ) = IMorphoLike(MORPHO).market(_marketId(marketParams));

        return totalSupplyAssets == 0;
    }

    // Shares of `vault` worth `assets`, rounded up; the price an oracle reading convertToAssets gives.
    function _vaultSharesFor(address vault, uint256 assets) internal view returns (uint256) {
        uint256 assetsPerShare = IERC4626Like(vault).convertToAssets(1e18);

        return (assets * 1e18 + assetsPerShare - 1) / assetsPerShare;
    }

}

/**
 * @title  XLayerSparkBlueChipUSDCVaultPayload
 * @notice One-shot deployment payload for the Spark Blue Chip USDC Morpho Vault V2 on X Layer, in the
 *         configuration the live vault reached across three cycles: its deployment (2026-11-11,
 *         spUSDC and xBTC markets), the spUSDC PAU allocator (GOV-385) and the spUSDG market
 *         (GOV-392). In its constructor it:
 *           1. gets or creates the spUSDG oracle and checks all three oracles,
 *           2. creates and seeds the Morpho Blue markets that have no supply,
 *           3. creates the vault and its Morpho Market V1 adapter V2, with itself as owner,
 *           4. configures them while every timelock is 0 (curator `submit` then call),
 *           5. seeds the vault,
 *           6. raises the timelocks and abdicates,
 *           7. hands the allocator, sentinel, curator and owner roles over and keeps none.
 *         Any failure reverts the whole deployment.
 * @dev    The seeds are paid from tokens held by this contract, so the deployer transfers USDC and
 *         the seed collateral (USDG for spUSDG, USDC for spUSDC, xBTC) to the payload's
 *         deterministic address before deploying it (see Deploy.s.sol).
 */
contract XLayerSparkBlueChipUSDCVaultPayload is XLayerSparkBlueChipUSDCVaultConfig {

    /**********************************************************************************************/
    /*** Deployed contracts                                                                     ***/
    /**********************************************************************************************/

    struct Report {
        address   vault;
        address   adapter;
        bytes32[] marketIds;
        bool[]    marketSeeded;
    }

    Report internal _report;

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    constructor() {
        require(block.chainid == XLAYER, "XLayerSparkBlueChipUSDCVaultPayload/invalid-chain-id");

        // Step 1: Oracles

        _getOrCreateVaultOracle(ORACLE_FACTORY, ORACLE_SPUSDG, SPUSDG, ORACLE_SPUSDG_SAMPLE, 6, 6, ORACLE_SPUSDG_SALT);

        _checkOracles();

        // Step 2: Create the markets, and seed those without supply

        MarketParams[] memory marketParams = _createAndSeedMarkets();

        // Step 3: Create the vault, with the payload as owner, and its adapter

        address vault   = IVaultV2FactoryLike(VAULT_FACTORY).createVaultV2(address(this), ASSET, VAULT_SALT);
        address adapter = IMorphoMarketV1AdapterV2FactoryLike(ADAPTER_FACTORY).createMorphoMarketV1AdapterV2(vault);

        require(IMorphoMarketV1AdapterV2Like(adapter).adaptiveCurveIrm() == IRM, "XLayerSparkBlueChipUSDCVaultPayload/adapter-irm-mismatch");

        _report.vault   = vault;
        _report.adapter = adapter;

        // Step 4: Configure the vault with every timelock at 0, then seed it

        _configureOwner(vault);
        _configureCurator(vault, adapter, marketParams);
        _configureAllocator(vault);
        _seedVault(vault);

        // Step 5: Raise the timelocks and abdicate. Only after every setting above is in place,
        //         and each contract's own `increaseTimelock` last.

        _lockAdapter(adapter);
        _lockVault(vault);

        // Step 6: Hand over, owner last, and check the payload keeps no role

        _handOver(vault);
    }

    function report() external view returns (Report memory) {
        return _report;
    }

    /**********************************************************************************************/
    /*** Steps 1 and 2: Oracles and markets                                                     ***/
    /**********************************************************************************************/

    function _checkOracles() internal view {
        _checkVaultOracle(ORACLE_FACTORY, ORACLE_SPUSDC, XLayer.SPARK_VAULT_V2_SPUSDC, ORACLE_SPUSDC_SAMPLE);
        _checkVaultOracle(ORACLE_FACTORY, ORACLE_SPUSDG, SPUSDG,                       ORACLE_SPUSDG_SAMPLE);

        IMorphoChainlinkOracleV2Like xbtcOracle = IMorphoChainlinkOracleV2Like(ORACLE_XBTC);

        require(
            IMorphoChainlinkOracleV2FactoryLike(ORACLE_FACTORY).isMorphoChainlinkOracleV2(ORACLE_XBTC),
            "XLayerSparkBlueChipUSDCVaultPayload/xbtc-oracle-not-from-factory"
        );

        require(
            xbtcOracle.BASE_FEED_1()  == BTC_USD    && xbtcOracle.BASE_FEED_2()  == address(0) &&
            xbtcOracle.QUOTE_FEED_1() == address(0) && xbtcOracle.QUOTE_FEED_2() == address(0) &&
            xbtcOracle.BASE_VAULT()   == address(0) && xbtcOracle.QUOTE_VAULT()  == address(0),
            "XLayerSparkBlueChipUSDCVaultPayload/xbtc-oracle-inputs"
        );

        require(xbtcOracle.SCALE_FACTOR() == ORACLE_XBTC_SCALE_FACTOR, "XLayerSparkBlueChipUSDCVaultPayload/xbtc-oracle-scale");
    }

    function _createAndSeedMarkets() internal returns (MarketParams[] memory marketParams) {
        require(IMorphoLike(MORPHO).isIrmEnabled(IRM), "XLayerSparkBlueChipUSDCVaultPayload/irm-not-enabled");

        Market[] memory markets = _markets();

        marketParams = _marketParams();

        _report.marketIds    = new bytes32[](markets.length);
        _report.marketSeeded = new bool[](markets.length);

        for (uint256 i; i < markets.length; ++i) {
            require(IMorphoLike(MORPHO).isLltvEnabled(markets[i].lltv), "XLayerSparkBlueChipUSDCVaultPayload/lltv-not-enabled");

            // Mint the seed collateral from the collateral vault's asset, for a market about to be
            // seeded. Its asset must not be the loan token, or the deposit would take the USDC the
            // market supply and the vault seed need.
            if (markets[i].vaultCollateral && _needsSeed(marketParams[i])) {
                require(
                    IERC4626MinimalLike(markets[i].collateralToken).asset() != ASSET,
                    "XLayerSparkBlueChipUSDCVaultPayload/cannot-seed-loan-token-vault-collateral"
                );

                _depositAllInto(markets[i].collateralToken);
            }

            _report.marketIds[i]    = _marketId(marketParams[i]);
            _report.marketSeeded[i] = _createAndSeedMarket(
                MORPHO,
                marketParams[i],
                MARKET_SEED_SUPPLY,
                MARKET_SEED_BORROW,
                MARKET_SEED_COLLATERAL_VALUE
            );
        }
    }

    /**********************************************************************************************/
    /*** Step 4: Configuration, every timelock at 0                                             ***/
    /**********************************************************************************************/

    function _configureOwner(address vault) internal {
        IVaultV2Like(vault).setCurator(address(this));
        IVaultV2Like(vault).setName(VAULT_NAME);
        IVaultV2Like(vault).setSymbol(VAULT_SYMBOL);
    }

    function _configureCurator(address vault, address adapter, MarketParams[] memory marketParams) internal {
        // Adapter

        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setAdapterRegistry, (ADAPTER_REGISTRY)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.addAdapter,         (adapter)));

        // Allocators. The payload is a temporary allocator for `setMaxRate`, removed in `_handOver`.

        address[] memory allocators = _allocators();

        for (uint256 i; i < allocators.length; ++i) {
            _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (allocators[i], true)));
        }

        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (address(this), true)));

        // Fees. A recipient before its fee: a non-zero fee with no recipient reverts.

        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setPerformanceFeeRecipient, (PERFORMANCE_FEE_RECIPIENT)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setPerformanceFee,          (PERFORMANCE_FEE)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setManagementFeeRecipient,  (MANAGEMENT_FEE_RECIPIENT)));

        if (MANAGEMENT_FEE > 0) {
            _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setManagementFee, (MANAGEMENT_FEE)));
        }

        if (FORCE_DEALLOCATE_PENALTY > 0) {
            _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setForceDeallocatePenalty, (adapter, FORCE_DEALLOCATE_PENALTY)));
        }

        // Caps. Allocation reverts on any id with a zero absolute cap, so every id gets one.
        // Relative caps are 100%: below that, deposits into a near-empty vault can revert.

        _setCaps(vault, _adapterIdData(adapter), ADAPTER_ABSOLUTE_CAP);

        Market[] memory markets = _markets();

        for (uint256 i; i < markets.length; ++i) {
            _setCaps(vault, _collateralIdData(markets[i].collateralToken), markets[i].cap);
            _setCaps(vault, _marketIdData(adapter, marketParams[i]),       markets[i].cap);
        }
    }

    function _setCaps(address vault, bytes memory idData, uint256 absoluteCap) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseAbsoluteCap, (idData, absoluteCap)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseRelativeCap, (idData, WAD)));
    }

    function _configureAllocator(address vault) internal {
        // No liquidity adapter: deposits stay idle until an allocator allocates or sets one.
        IVaultV2Like(vault).setMaxRate(MAX_RATE);
    }

    // Deposits the payload's remaining USDC (the vault seed plus the market seed borrows left over)
    // on behalf of 0xdEaD, so no USDC is left in the payload.
    function _seedVault(address vault) internal {
        uint256 assets = IERC20Like(ASSET).balanceOf(address(this));

        require(assets >= VAULT_SEED_MIN_ASSETS, "XLayerSparkBlueChipUSDCVaultPayload/vault-seed-not-funded");

        _approve(ASSET, vault, assets);
        IVaultV2Like(vault).deposit(assets, DEAD);
    }

    /**********************************************************************************************/
    /*** Step 5: Timelocks and abdications                                                      ***/
    /**********************************************************************************************/

    function _lockAdapter(address adapter) internal {
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.burnShares.selector,       TIMELOCK_SHORT);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.setSkimRecipient.selector, TIMELOCK_SHORT);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.abdicate.selector,         TIMELOCK_LONG);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.increaseTimelock.selector, TIMELOCK_LONG);
    }

    function _lockVault(address vault) internal {
        _abdicate(vault, IVaultV2Like.setAdapterRegistry.selector);
        _abdicate(vault, IVaultV2Like.setReceiveSharesGate.selector);
        _abdicate(vault, IVaultV2Like.setSendSharesGate.selector);
        _abdicate(vault, IVaultV2Like.setReceiveAssetsGate.selector);

        _increaseTimelock(vault, IVaultV2Like.setPerformanceFee.selector,          TIMELOCK_SHORT);
        _increaseTimelock(vault, IVaultV2Like.setManagementFee.selector,           TIMELOCK_SHORT);
        _increaseTimelock(vault, IVaultV2Like.setPerformanceFeeRecipient.selector, TIMELOCK_SHORT);
        _increaseTimelock(vault, IVaultV2Like.setManagementFeeRecipient.selector,  TIMELOCK_SHORT);

        _increaseTimelock(vault, IVaultV2Like.addAdapter.selector,          TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.removeAdapter.selector,       TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.increaseAbsoluteCap.selector, TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.increaseRelativeCap.selector, TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.setSendAssetsGate.selector,   TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.abdicate.selector,            TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.increaseTimelock.selector,    TIMELOCK_LONG);

        // `setIsAllocator` and `setForceDeallocatePenalty` stay at 0, as the Atlas requires.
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
    /*** Step 6: Handover                                                                       ***/
    /**********************************************************************************************/

    function _handOver(address vault) internal {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        // `setIsAllocator` has a 0 timelock, so the payload can still remove itself.
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (address(this), false)));

        address[] memory sentinels = _sentinels();

        for (uint256 i; i < sentinels.length; ++i) {
            vault_.setIsSentinel(sentinels[i], true);
        }

        vault_.setCurator(CURATOR);
        vault_.setOwner(OWNER);

        require(vault_.owner()                    == OWNER,   "XLayerSparkBlueChipUSDCVaultPayload/owner-not-set");
        require(vault_.curator()                  == CURATOR, "XLayerSparkBlueChipUSDCVaultPayload/curator-not-set");
        require(vault_.isAllocator(address(this)) == false,   "XLayerSparkBlueChipUSDCVaultPayload/payload-still-allocator");
        require(vault_.isSentinel(address(this))  == false,   "XLayerSparkBlueChipUSDCVaultPayload/payload-still-sentinel");
    }

}
