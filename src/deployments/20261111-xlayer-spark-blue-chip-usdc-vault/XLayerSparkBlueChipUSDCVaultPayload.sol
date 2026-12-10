// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { MarketParams } from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { MorphoVaultV2PayloadBase } from "../../MorphoVaultV2PayloadBase.sol";

/**
 * @title  XLayerSparkBlueChipUSDCVaultConfig
 * @notice Everything specific to this vault: addresses, roles, fees, timelocks, markets, seeds and
 *         the seed funding. The payload, Deploy.s.sol and the tests all read it from here.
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

    uint256 internal constant XLAYER = 196;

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

    // Fees and allocator settings. No force-deallocate penalty, as on the live vault.

    uint256 internal constant PERFORMANCE_FEE           = 0.1e18;  // 10%
    address internal constant PERFORMANCE_FEE_RECIPIENT = XLayer.SPUSDC_PAU_ALM_PROXY;
    uint256 internal constant MANAGEMENT_FEE            = 0;
    address internal constant MANAGEMENT_FEE_RECIPIENT  = XLayer.SPUSDC_PAU_ALM_PROXY;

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

    uint256 internal constant ORACLE_SPUSDC_SAMPLE     = 1e8;
    uint256 internal constant ORACLE_XBTC_SCALE_FACTOR = 1e26;

    // spUSDG by convertToAssets (sample 1e18), created by the payload if it does not exist yet. The
    // factory's CREATE2 address depends only on these inputs and the salt, so it is known in advance.
    address internal constant ORACLE_SPUSDG        = 0xAB23A425329b4885cA9D2fE5537b9C36E5aEdA2B;
    uint256 internal constant ORACLE_SPUSDG_SAMPLE = 1e18;
    bytes32 internal constant ORACLE_SPUSDG_SALT   = bytes32(0);

    // Markets. Each cap is the absolute cap on both the collateral id and the market id, in USDC.

    uint256 internal constant SPUSDC_MARKET = 0;
    uint256 internal constant XBTC_MARKET   = 1;
    uint256 internal constant SPUSDG_MARKET = 2;

    uint256 internal constant SPUSDC_CAP = 100_000_000e6;
    uint256 internal constant XBTC_CAP   =  10_000_000e6;
    uint256 internal constant SPUSDG_CAP = 100_000_000e6;

    function _marketParams() internal pure returns (MarketParams[] memory marketParams) {
        marketParams = new MarketParams[](3);

        marketParams[SPUSDC_MARKET] = MarketParams(ASSET, XLayer.SPARK_VAULT_V2_SPUSDC, ORACLE_SPUSDC, IRM, 0.965e18);
        marketParams[XBTC_MARKET]   = MarketParams(ASSET, XBTC,                         ORACLE_XBTC,   IRM, 0.86e18);
        marketParams[SPUSDG_MARKET] = MarketParams(ASSET, SPUSDG,                       ORACLE_SPUSDG, IRM, 0.945e18);
    }

    /**
     * @dev The tokens the payload needs at its address before it is deployed, for the markets
     *      without supply and the vault seed: USDC, xBTC and USDG (minted into spUSDG). spUSDC's
     *      collateral is minted from USDC, so it adds to the USDC amount; its buffer ends up in the
     *      vault seed. `bufferBps` covers price moves before inclusion.
     */
    function _seedFunding(uint256 bufferBps) internal view returns (address[] memory tokens, uint256[] memory amounts) {
        MarketParams[] memory markets = _marketParams();

        tokens  = new address[](3);
        amounts = new uint256[](3);

        ( tokens[0], tokens[1], tokens[2] ) = ( ASSET, XBTC, XLayer.USDG );

        amounts[0] = VAULT_SEED_MIN_ASSETS;

        if (_needsSeed(MORPHO, markets[SPUSDC_MARKET])) {
            amounts[0] += MARKET_SEED_SUPPLY - MARKET_SEED_BORROW
                + _withBuffer(_vaultCollateralAssets(XLayer.SPARK_VAULT_V2_SPUSDC, ORACLE_SPUSDC, MARKET_SEED_COLLATERAL_VALUE), bufferBps);
        }

        if (_needsSeed(MORPHO, markets[XBTC_MARKET])) {
            amounts[0] += MARKET_SEED_SUPPLY - MARKET_SEED_BORROW;
            amounts[1]  = _withBuffer(_collateralFor(ORACLE_XBTC, MARKET_SEED_COLLATERAL_VALUE), bufferBps);
        }

        if (_needsSeed(MORPHO, markets[SPUSDG_MARKET])) {
            amounts[0] += MARKET_SEED_SUPPLY - MARKET_SEED_BORROW;
            amounts[2]  = _withBuffer(_vaultCollateralAssets(SPUSDG, ORACLE_SPUSDG, MARKET_SEED_COLLATERAL_VALUE), bufferBps);
        }
    }

}

/**
 * @title  XLayerSparkBlueChipUSDCVaultPayload
 * @notice One-shot deployment payload for the Spark Blue Chip USDC Morpho Vault V2 on X Layer, in the
 *         configuration the live vault reached across three cycles: its deployment (2026-11-11,
 *         spUSDC and xBTC markets), the spUSDC PAU allocator (GOV-385) and the spUSDG market
 *         (GOV-392). Its constructor creates the spUSDG oracle, checks the oracles, creates and
 *         seeds the markets, creates and configures the vault and adapter, seeds the vault, locks
 *         them and hands them over, keeping no role. Any failure reverts the whole deployment.
 * @dev    The seeds are paid from tokens held by this contract, so the deployer transfers USDC,
 *         xBTC and USDG to the payload's deterministic address before deploying it (Deploy.s.sol).
 */
contract XLayerSparkBlueChipUSDCVaultPayload is XLayerSparkBlueChipUSDCVaultConfig {

    struct Report {
        address   vault;
        address   adapter;
        bytes32[] marketIds;
        bool[]    marketSeeded;
    }

    Report internal _report;

    constructor() {
        require(block.chainid == XLAYER, "XLayerSparkBlueChipUSDCVaultPayload/invalid-chain-id");

        // Step 1: Oracles. spUSDG's is created; all three are checked.

        _getOrCreateVaultOracle(ORACLE_FACTORY, ORACLE_SPUSDG, SPUSDG, ORACLE_SPUSDG_SAMPLE, 6, 6, ORACLE_SPUSDG_SALT);

        _checkVaultOracle(ORACLE_FACTORY, ORACLE_SPUSDC, XLayer.SPARK_VAULT_V2_SPUSDC, ORACLE_SPUSDC_SAMPLE);
        _checkVaultOracle(ORACLE_FACTORY, ORACLE_SPUSDG, SPUSDG,                       ORACLE_SPUSDG_SAMPLE);
        _checkFeedOracle(ORACLE_FACTORY, ORACLE_XBTC, BTC_USD, address(0), address(0), address(0), ORACLE_XBTC_SCALE_FACTOR);

        // Step 1: Markets. spUSDC and xBTC have had supply since 2026-11-11 and are used as they
        //         are. A market without supply is seeded, its collateral minted where it is a vault.

        MarketParams[] memory markets = _marketParams();

        _report.marketIds    = new bytes32[](markets.length);
        _report.marketSeeded = new bool[](markets.length);

        // spUSDC's asset is USDC, the loan token: mint exactly the seed's shares.
        if (_needsSeed(MORPHO, markets[SPUSDC_MARKET])) {
            _mintShares(XLayer.SPARK_VAULT_V2_SPUSDC, _collateralFor(ORACLE_SPUSDC, MARKET_SEED_COLLATERAL_VALUE));
        }

        _seedMarket(SPUSDC_MARKET, markets[SPUSDC_MARKET]);
        _seedMarket(XBTC_MARKET,   markets[XBTC_MARKET]);

        // spUSDG's asset is USDG, used for nothing else: deposit all of it.
        if (_needsSeed(MORPHO, markets[SPUSDG_MARKET])) _depositAllInto(SPUSDG);

        _seedMarket(SPUSDG_MARKET, markets[SPUSDG_MARKET]);

        // Step 2: Vault, with the payload as owner, and its adapter

        address vault   = _createVault(VAULT_FACTORY, ASSET, VAULT_SALT);
        address adapter = _createAdapter(ADAPTER_FACTORY, vault, IRM);

        _report.vault   = vault;
        _report.adapter = adapter;

        // Step 3: Owner settings

        IVaultV2Like(vault).setCurator(address(this));
        IVaultV2Like(vault).setName(VAULT_NAME);
        IVaultV2Like(vault).setSymbol(VAULT_SYMBOL);

        // Step 4: Curator settings, every timelock at 0

        _setAdapterRegistry(vault, ADAPTER_REGISTRY);
        _addAdapter(vault, adapter);

        _addAllocator(vault, ALLOCATOR_RELAYER);
        _addAllocator(vault, ALLOCATOR_PAU);
        _addAllocator(vault, address(this));  // for `setMaxRate`; `_handOver` removes it

        _setPerformanceFee(vault, PERFORMANCE_FEE, PERFORMANCE_FEE_RECIPIENT);
        _setManagementFee(vault,  MANAGEMENT_FEE,  MANAGEMENT_FEE_RECIPIENT);

        _setAdapterCaps(vault, adapter, ADAPTER_ABSOLUTE_CAP);

        _setMarketCaps(vault, adapter, markets[SPUSDC_MARKET], SPUSDC_CAP);
        _setMarketCaps(vault, adapter, markets[XBTC_MARKET],   XBTC_CAP);
        _setMarketCaps(vault, adapter, markets[SPUSDG_MARKET], SPUSDG_CAP);

        // Step 5: Allocator settings. No liquidity adapter: the live vault's allocator set one later.

        IVaultV2Like(vault).setMaxRate(MAX_RATE);

        // Step 6: Vault seed, the USDC left after the market seeds

        _seedVault(vault, VAULT_SEED_MIN_ASSETS);

        // Step 7: Timelocks and abdications

        _lockAdapter(adapter, TIMELOCK_SHORT, TIMELOCK_LONG);
        _lockVault(vault,     TIMELOCK_SHORT, TIMELOCK_LONG);

        // Step 8: Sentinels, then hand over, owner last

        IVaultV2Like(vault).setIsSentinel(SENTINEL_SOTER, true);
        IVaultV2Like(vault).setIsSentinel(SENTINEL_SPARK, true);

        _handOver(vault, adapter, CURATOR, OWNER);
    }

    function report() external view returns (Report memory) {
        return _report;
    }

    function _seedMarket(uint256 index, MarketParams memory marketParams) internal {
        _report.marketIds[index]    = _marketId(marketParams);
        _report.marketSeeded[index] = _createAndSeedMarket(
            MORPHO, marketParams, MARKET_SEED_SUPPLY, MARKET_SEED_BORROW, MARKET_SEED_COLLATERAL_VALUE
        );
    }

}
