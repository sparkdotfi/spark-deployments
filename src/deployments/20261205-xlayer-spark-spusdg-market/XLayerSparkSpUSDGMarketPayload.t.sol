// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IMorphoChainlinkOracleV2FactoryLike, IMorphoLike, IMorphoOracleLike } from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC4626MinimalLike } from "../../MorphoVaultV2PayloadBase.sol";

import { IERC20TestLike, MorphoVaultV2PayloadTestBase } from "../../MorphoVaultV2TestBase.t.sol";

import { XLayerSparkBlueChipUSDCVaultPayload } from "../20261111-xlayer-spark-blue-chip-usdc-vault/XLayerSparkBlueChipUSDCVaultPayload.sol";

import { XLayerSparkSpUSDGMarketConfig, XLayerSparkSpUSDGMarketPayload } from "./XLayerSparkSpUSDGMarketPayload.sol";

abstract contract XLayerSparkSpUSDGMarketPayloadTestBase is MorphoVaultV2PayloadTestBase, XLayerSparkSpUSDGMarketConfig {

    string internal constant XLAYER_RPC_URL = "https://rpc.xlayer.tech";

    // X Layer block 77,734,800, 2026-12-05, just before the live seeder was deployed (77,734,856)
    // and executed (77,734,908): spUSDG exists; the oracle and the market do not.
    uint256 internal constant BLOCK_BEFORE_LIVE = 77_734_800;

    // After the live seeding.
    uint256 internal constant BLOCK_AFTER_LIVE = 77_734_950;

    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;

    // The market id the live seeding recorded.
    bytes32 internal constant LIVE_MARKET_ID = 0x723cf10b2c942b1ec28a15d7d706c0caf4edb3a8e7f6d3e85c5ec99ce13ba7f9;

    uint256 internal recipientBalanceBefore;

    function setUp() public virtual {
        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_BEFORE_LIVE);

        vm.label(MORPHO,        "morpho");
        vm.label(LOAN_TOKEN,    "usdc");
        vm.label(SPUSDG,        "spUSDG");
        vm.label(ORACLE_SPUSDG, "oracleSpUSDG");
    }

    function _deploy() internal {
        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        recipientBalanceBefore = IERC20TestLike(LOAN_TOKEN).balanceOf(SEED_BORROW_RECIPIENT);

        _deployFunded(type(XLayerSparkSpUSDGMarketPayload).creationCode, tokens, amounts);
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

    function test_seedBorrowSentToRecipient() public view {
        assertEq(
            IERC20TestLike(LOAN_TOKEN).balanceOf(SEED_BORROW_RECIPIENT) - recipientBalanceBefore,
            MARKET_SEED_BORROW
        );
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

    // After the live seeding the oracle and market exist with supply: the payload needs no funding,
    // reuses both and seeds nothing.
    function test_reusesLiveOracleAndMarket() public {
        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_AFTER_LIVE);

        ( , uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        assertEq(amounts[0], 0);
        assertEq(amounts[1], 0);

        _deploy();

        assertEq(_payloadReport().marketId, LIVE_MARKET_ID);
        assertFalse(_payloadReport().marketSeeded);

        assertEq(IERC20TestLike(LOAN_TOKEN).balanceOf(SEED_BORROW_RECIPIENT), recipientBalanceBefore);
    }

}
