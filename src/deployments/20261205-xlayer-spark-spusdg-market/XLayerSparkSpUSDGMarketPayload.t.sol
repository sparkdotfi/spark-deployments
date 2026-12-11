// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import {
    IMorphoChainlinkOracleV2FactoryLike,
    IMorphoLike,
    IMorphoOracleLike,
    MarketParams
} from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC4626MinimalLike } from "../../MorphoVaultV2PayloadBase.sol";

import { MorphoVaultV2PayloadTestBase } from "../../MorphoVaultV2TestBase.t.sol";

import { XLayerSparkBlueChipUSDCVaultPayload } from "../20261111-xlayer-spark-blue-chip-usdc-vault/XLayerSparkBlueChipUSDCVaultPayload.sol";

import { Deploy } from "./Deploy.s.sol";

import { XLayerSparkSpUSDGMarketPayload } from "./XLayerSparkSpUSDGMarketPayload.sol";

abstract contract XLayerSparkSpUSDGMarketPayloadTestBase is MorphoVaultV2PayloadTestBase {

    string internal constant XLAYER_RPC_URL = "https://rpc.xlayer.tech";

    // X Layer block 77,734,800, 2026-12-05, just before the live seeder was deployed (77,734,856)
    // and executed (77,734,908): spUSDG exists; the oracle and the market do not.
    uint256 internal constant BLOCK_BEFORE_LIVE = 77_734_800;

    // After the live seeding.
    uint256 internal constant BLOCK_AFTER_LIVE = 77_734_950;

    /**********************************************************************************************/
    /*** The expected deployment, written out here independently of the payload                ***/
    /**********************************************************************************************/

    address internal constant MORPHO         = 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5;
    address internal constant IRM            = 0x5688FF1aBC4089cB69dC0F56727E696A49D77E24;
    address internal constant ORACLE_FACTORY = 0x625Eb26d759ef8077202d4a5A63098B4B28616Db;

    address internal constant LOAN_TOKEN = XLayer.USDC;
    address internal constant SPUSDG     = 0x79fa5824C20a769639d5F80A0B16ad29fF226Dfc;
    uint256 internal constant LLTV       = 0.945e18;

    address internal constant ORACLE_SPUSDG        = 0xAB23A425329b4885cA9D2fE5537b9C36E5aEdA2B;
    uint256 internal constant ORACLE_SPUSDG_SAMPLE = 1e18;
    bytes32 internal constant ORACLE_SPUSDG_SALT   = bytes32(0);

    uint256 internal constant MARKET_SEED_SUPPLY           = 1e6;
    uint256 internal constant MARKET_SEED_BORROW           = 0.9e6;
    uint256 internal constant MARKET_SEED_COLLATERAL_VALUE = 1.8e6;

    address internal constant REFUND_RECIPIENT = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;  // spark-ops

    // The market id the live seeding recorded.
    bytes32 internal constant LIVE_MARKET_ID = 0x723cf10b2c942b1ec28a15d7d706c0caf4edb3a8e7f6d3e85c5ec99ce13ba7f9;

    function setUp() public virtual {
        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_BEFORE_LIVE);

        vm.label(MORPHO,        "morpho");
        vm.label(LOAN_TOKEN,    "usdc");
        vm.label(SPUSDG,        "spUSDG");
        vm.label(ORACLE_SPUSDG, "oracleSpUSDG");
    }

    // Funded as Deploy.s.sol funds it.
    function _deploy() internal {
        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        _deployFundedAndMeasure(type(XLayerSparkSpUSDGMarketPayload).creationCode, tokens, amounts, REFUND_RECIPIENT);
    }

    function _market() internal pure returns (MarketParams memory) {
        return MarketParams(LOAN_TOKEN, SPUSDG, ORACLE_SPUSDG, IRM, LLTV);
    }

    function _payloadReport() internal view returns (XLayerSparkSpUSDGMarketPayload.Report memory) {
        return XLayerSparkSpUSDGMarketPayload(deploymentPayload).report();
    }

}

contract XLayerSparkSpUSDGMarketPayloadTest is XLayerSparkSpUSDGMarketPayloadTestBase {

    function setUp() public override {
        super.setUp();

        _deploy();
    }

    function test_fitsTransactionLimits() public view {
        _assertFitsTransactionLimits(type(XLayerSparkSpUSDGMarketPayload).creationCode);
    }

    function test_oracleCreatedAtExpectedAddress() public view {
        assertEq(_payloadReport().oracle, ORACLE_SPUSDG);

        assertTrue(IMorphoChainlinkOracleV2FactoryLike(ORACLE_FACTORY).isMorphoChainlinkOracleV2(ORACLE_SPUSDG));

        // 1 spUSDG is priced at its redemption value in USDG, read 1:1 as USDC.
        assertEq(IMorphoOracleLike(ORACLE_SPUSDG).price(), 1e18 * IERC4626MinimalLike(SPUSDG).convertToAssets(1e18));
    }

    function test_market() public view {
        XLayerSparkSpUSDGMarketPayload.Report memory report = _payloadReport();

        assertEq(report.marketId, LIVE_MARKET_ID);
        assertTrue(report.marketSeeded);

        _assertMarketSeeded(
            MORPHO,
            _market(),
            MARKET_SEED_SUPPLY,
            MARKET_SEED_BORROW,
            _collateralFor(ORACLE_SPUSDG, MARKET_SEED_COLLATERAL_VALUE)
        );
    }

    // The seed takes 1 USDC and its borrow comes back with the refund; the spUSDG collateral is
    // minted from USDG.
    function test_fundingUsed() public view {
        assertEq(fundingUsed[0], MARKET_SEED_SUPPLY - MARKET_SEED_BORROW);

        assertApproxEqAbs(
            fundingUsed[1],
            IERC4626MinimalLike(SPUSDG).convertToAssets(_collateralFor(ORACLE_SPUSDG, MARKET_SEED_COLLATERAL_VALUE)),
            1
        );

        // The supply is paid before the borrow returns, so the margin is over the whole supply.
        assertGe(fundingAmounts[0], 2 * MARKET_SEED_SUPPLY);

        _assertFundingMargin(2);
    }

    function test_payloadKeepsNoFunds() public view {
        address[] memory tokens = new address[](3);

        ( tokens[0], tokens[1], tokens[2] ) = ( LOAN_TOKEN, XLayer.USDG, SPUSDG );

        _assertNoBalances(deploymentPayload, tokens);
    }

    // The oracle the payload creates is the live one, byte for byte, and the live market has the
    // same id, so the same parameters.
    function test_matchesLiveMarket() public {
        bytes32 oracleCodeHash = ORACLE_SPUSDG.codehash;

        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_AFTER_LIVE);

        assertEq(ORACLE_SPUSDG.codehash, oracleCodeHash);

        ( uint128 supplied,, uint128 borrowed,, uint128 lastUpdate, ) = IMorphoLike(MORPHO).market(LIVE_MARKET_ID);

        assertGt(lastUpdate, 0);
        assertEq(supplied,   MARKET_SEED_SUPPLY);
        assertEq(borrowed,   MARKET_SEED_BORROW);
    }

    // The split: with the market payload first, the vault payload finds every market seeded,
    // seeds none, and needs only its vault seed.
    function test_thenVaultPayloadSeedsNoMarket() public {
        address[] memory tokens  = new address[](1);
        uint256[] memory amounts = new uint256[](1);

        ( tokens[0], amounts[0] ) = ( LOAN_TOKEN, 1e6 );

        _deployFunded(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode, tokens, amounts);

        _assertFitsTransactionLimits(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode);

        XLayerSparkBlueChipUSDCVaultPayload.Report memory report =
            XLayerSparkBlueChipUSDCVaultPayload(deploymentPayload).report();

        assertEq(report.marketIds[2], LIVE_MARKET_ID);

        for (uint256 i; i < 3; ++i) {
            assertFalse(report.marketSeeded[i]);
        }

        assertEq(IVaultV2Like(report.vault).totalAssets(), 1e6);
        assertEq(IVaultV2Like(report.vault).owner(),       XLayer.SPARK_EXECUTOR);
    }

}

contract XLayerSparkSpUSDGMarketPayloadEdgeCasesTest is XLayerSparkSpUSDGMarketPayloadTestBase {

    // Without the seed at its address the whole deployment reverts, including the oracle creation.
    function test_revertsWhenNotFunded() public {
        vm.expectRevert();
        new XLayerSparkSpUSDGMarketPayload();

        assertEq(ORACLE_SPUSDG.code.length, 0, "oracle created by a reverted deployment");
    }

    // Anyone can create the oracle first with the same inputs: it lands at the same address and the
    // payload reuses it. The live seeder reverted in this case and had to be redeployed.
    function test_oracleCreatedBeforehand() public {
        vm.prank(makeAddr("frontrunner"));
        address oracle = IMorphoChainlinkOracleV2FactoryLike(ORACLE_FACTORY).createMorphoChainlinkOracleV2(
            SPUSDG, ORACLE_SPUSDG_SAMPLE, address(0), address(0), 6,
            address(0), 1,                address(0), address(0), 6,
            ORACLE_SPUSDG_SALT
        );

        assertEq(oracle, ORACLE_SPUSDG);

        _deploy();

        assertTrue(_payloadReport().marketSeeded);
    }

    // After the live seeding the oracle and market exist with supply: the payload reuses both,
    // seeds nothing and refunds all of its funding.
    function test_reusesLiveOracleAndMarket() public {
        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_AFTER_LIVE);

        _deploy();

        assertEq(_payloadReport().marketId, LIVE_MARKET_ID);
        assertFalse(_payloadReport().marketSeeded);

        assertEq(fundingUsed[0], 0);
        assertEq(fundingUsed[1], 0);
    }

    // What the payload uses of each token is needed in full: one unit less and it reverts.
    function test_revertsWhenShortOfAnyToken() public {
        bytes memory creationCode = type(XLayerSparkSpUSDGMarketPayload).creationCode;

        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        uint256[] memory used = _measureFundingUsed(creationCode, tokens, amounts, REFUND_RECIPIENT);

        _assertRevertsWhenShort(creationCode, tokens, amounts, used);
    }

}
