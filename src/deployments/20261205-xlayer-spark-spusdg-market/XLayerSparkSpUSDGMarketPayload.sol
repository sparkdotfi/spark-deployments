// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { MarketParams } from "../../interfaces/IMorphoLike.sol";

import { MorphoVaultV2PayloadBase } from "../../MorphoVaultV2PayloadBase.sol";

/**
 * @title  XLayerSparkSpUSDGMarketConfig
 * @notice Everything specific to this market: addresses, oracle, seeds and the seed funding. The
 *         payload, Deploy.s.sol and the tests all read it from here.
 */
abstract contract XLayerSparkSpUSDGMarketConfig is MorphoVaultV2PayloadBase {

    /**********************************************************************************************/
    /*** Morpho on X Layer. Not in spark-address-registry yet: hard-coded until they are added.   ***/
    /**********************************************************************************************/

    address internal constant MORPHO         = 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5;
    address internal constant IRM            = 0x5688FF1aBC4089cB69dC0F56727E696A49D77E24;  // AdaptiveCurveIrm
    address internal constant ORACLE_FACTORY = 0x625Eb26d759ef8077202d4a5A63098B4B28616Db;

    address internal constant SPUSDG = 0x79fa5824C20a769639d5F80A0B16ad29fF226Dfc;  // spark-deployments 20261202-xlayer-spark-spUSDG

    uint256 internal constant XLAYER = 196;

    /**********************************************************************************************/
    /*** Deployment configuration. Review every value for each new deployment.                ***/
    /**********************************************************************************************/

    // Market: lend USDC against spUSDG at 94.5% (GOV-392)

    address internal constant LOAN_TOKEN = XLayer.USDC;
    uint256 internal constant LLTV       = 0.945e18;

    // Oracle: spUSDG by convertToAssets (sample 1e18), which reads USDG as USDC. Created by the
    // payload if it does not exist yet; the factory's CREATE2 address depends only on these inputs
    // and the salt, so it is known in advance.

    address internal constant ORACLE_SPUSDG        = 0xAB23A425329b4885cA9D2fE5537b9C36E5aEdA2B;
    uint256 internal constant ORACLE_SPUSDG_SAMPLE = 1e18;
    bytes32 internal constant ORACLE_SPUSDG_SALT   = bytes32(0);

    // Seed: MARKET_SEED_SUPPLY supplied on behalf of 0xdEaD and a MARKET_SEED_BORROW borrow (90%
    // utilization) against MARKET_SEED_COLLATERAL_VALUE of spUSDG, minted from USDG.

    uint256 internal constant MARKET_SEED_SUPPLY           = 1e6;
    uint256 internal constant MARKET_SEED_BORROW           = 0.9e6;
    uint256 internal constant MARKET_SEED_COLLATERAL_VALUE = 1.8e6;

    // Receives the seed borrow, as the live seeder sent it to its owner. Placeholder: spark-ops,
    // which funds the deployment.
    address internal constant SEED_BORROW_RECIPIENT = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;

    function _market() internal pure returns (MarketParams memory) {
        return MarketParams(LOAN_TOKEN, SPUSDG, ORACLE_SPUSDG, IRM, LLTV);
    }

    /**
     * @dev The tokens the payload needs at its address before it is deployed: USDC for the supply
     *      and USDG to mint the spUSDG collateral, plus `bufferBps` for price moves before
     *      inclusion. Nothing if the market already has supply.
     */
    function _seedFunding(uint256 bufferBps) internal view returns (address[] memory tokens, uint256[] memory amounts) {
        tokens  = new address[](2);
        amounts = new uint256[](2);

        ( tokens[0], tokens[1] ) = ( LOAN_TOKEN, XLayer.USDG );

        if (!_needsSeed(MORPHO, _market())) return ( tokens, amounts );

        amounts[0] = MARKET_SEED_SUPPLY;
        amounts[1] = _withBuffer(_vaultCollateralAssets(SPUSDG, ORACLE_SPUSDG, MARKET_SEED_COLLATERAL_VALUE), bufferBps);
    }

}

/**
 * @title  XLayerSparkSpUSDGMarketPayload
 * @notice One-shot payload that creates and seeds the X Layer Morpho Blue market lending USDC
 *         against spUSDG at 94.5%, with the factory oracle it needs. It holds no role on any vault:
 *         adding the market to a vault is a separate, timelocked curator change (the caps).
 *         The same payload shape splits market setup off a new vault's deployment when that
 *         deployment would exceed the per-transaction gas cap: run it first, and the vault
 *         payload then finds its market seeded and leaves it as it is.
 * @dev    The seed is paid from tokens held by this contract, so the deployer transfers USDC and
 *         USDG to the payload's deterministic address before deploying it (Deploy.s.sol). The seed
 *         borrow goes to SEED_BORROW_RECIPIENT; the borrow position stays with this contract.
 *         Reproduces the 3-transaction SpUSDGMarketSeeder in spark-spell-pipeline
 *         cycles/20261210-xlayer-usdc-vault-onboard-spusdg/market-seed, run on 2026-12-05.
 */
contract XLayerSparkSpUSDGMarketPayload is XLayerSparkSpUSDGMarketConfig {

    struct Report {
        address oracle;
        bytes32 marketId;
        bool    marketSeeded;
    }

    Report internal _report;

    constructor() {
        require(block.chainid == XLAYER, "XLayerSparkSpUSDGMarketPayload/invalid-chain-id");

        // Step 1: Oracle, created and checked

        _report.oracle = _getOrCreateVaultOracle(
            ORACLE_FACTORY, ORACLE_SPUSDG, SPUSDG, ORACLE_SPUSDG_SAMPLE, 6, 6, ORACLE_SPUSDG_SALT
        );

        _checkVaultOracle(ORACLE_FACTORY, ORACLE_SPUSDG, SPUSDG, ORACLE_SPUSDG_SAMPLE);

        // Step 1: Market. If it has no supply it is seeded, with spUSDG minted from all the USDG
        //         the payload holds; a market someone else seeded is used as it is.

        MarketParams memory market = _market();

        if (_needsSeed(MORPHO, market)) _depositAllInto(SPUSDG);

        _report.marketId     = _marketId(market);
        _report.marketSeeded = _createAndSeedMarket(
            MORPHO, market, MARKET_SEED_SUPPLY, MARKET_SEED_BORROW, MARKET_SEED_COLLATERAL_VALUE
        );

        // The seed borrow, with no vault seed to absorb it

        _transferAll(LOAN_TOKEN, SEED_BORROW_RECIPIENT);
    }

    function report() external view returns (Report memory) {
        return _report;
    }

}
