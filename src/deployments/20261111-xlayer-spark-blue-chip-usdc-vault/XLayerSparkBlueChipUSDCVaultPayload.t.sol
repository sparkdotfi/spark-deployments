// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Vm } from "../../../lib/forge-std/src/Vm.sol";

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import {
    IMorphoChainlinkOracleV2FactoryLike,
    IMorphoOracleLike,
    MarketParams
} from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC4626MinimalLike } from "../../MorphoVaultV2PayloadBase.sol";

import { IERC20TestLike, MorphoVaultV2PayloadTestBase } from "../../MorphoVaultV2TestBase.t.sol";

import {
    XLayerSparkBlueChipUSDCVaultConfig,
    XLayerSparkBlueChipUSDCVaultPayload
} from "./XLayerSparkBlueChipUSDCVaultPayload.sol";

abstract contract XLayerSparkBlueChipUSDCVaultPayloadTestBase is MorphoVaultV2PayloadTestBase, XLayerSparkBlueChipUSDCVaultConfig {

    string internal constant XLAYER_RPC_URL = "https://rpc.xlayer.tech";

    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;

    // The live vault, for comparing configuration.
    address internal constant LIVE_VAULT   = 0xDb6C283f8026a2D1D69b90464011baFB0A1090F4;
    address internal constant LIVE_ADAPTER = 0x85FF182e263c1EbeE4dbd7FF021484fdf69fEAa1;

    address internal vault;
    address internal adapter;

    function setUp() public virtual {
        // X Layer block 77,734,800, 2026-12-05, just before the spUSDG market seeder was deployed
        // (block 77,734,856): spUSDG exists; the spUSDC and xBTC markets exist with supply; the
        // spUSDG oracle and market do not exist yet.
        vm.createSelectFork(XLAYER_RPC_URL, 77_734_800);

        vm.label(MORPHO,  "morpho");
        vm.label(ASSET,   "usdc");
        vm.label(SPUSDG,  "spUSDG");
        vm.label(OWNER,   "sparkExecutor");
        vm.label(CURATOR, "curator");
    }

    function _deploy() internal {
        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        _deployFunded(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode, tokens, amounts);

        XLayerSparkBlueChipUSDCVaultPayload.Report memory report =
            XLayerSparkBlueChipUSDCVaultPayload(deploymentPayload).report();

        vault   = report.vault;
        adapter = report.adapter;

        vm.label(vault,   "vault");
        vm.label(adapter, "adapter");
    }

    function _market(uint256 i) internal pure returns (MarketParams memory) {
        return _marketParams()[i];
    }

}

contract XLayerSparkBlueChipUSDCVaultPayloadTest is XLayerSparkBlueChipUSDCVaultPayloadTestBase {

    function setUp() public override {
        super.setUp();

        _deploy();
    }

    function test_fitsTransactionLimits() public view {
        _assertFitsTransactionLimits(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode);
    }

    function test_deployedContracts() public view {
        _assertVaultAndAdapter(vault, adapter, VAULT_FACTORY, ADAPTER_FACTORY, ASSET, VAULT_SALT, MORPHO, IRM);
    }

    function test_spUSDGOracleCreatedAtExpectedAddress() public view {
        assertGt(ORACLE_SPUSDG.code.length, 0);

        // 1 spUSDG is priced at its redemption value in USDG, read 1:1 as USDC.
        assertEq(IMorphoOracleLike(ORACLE_SPUSDG).price(), 1e18 * IERC4626MinimalLike(SPUSDG).convertToAssets(1e18));
    }

    function test_markets() public view {
        XLayerSparkBlueChipUSDCVaultPayload.Report memory report =
            XLayerSparkBlueChipUSDCVaultPayload(deploymentPayload).report();

        // The market ids the live deployments recorded.
        assertEq(report.marketIds[SPUSDC_MARKET], 0xcae5fa2ca2120afae0d7c509932289b2f7cee74d5f5ff038e5774a2fe23d2727);
        assertEq(report.marketIds[XBTC_MARKET],   0xe84aeeff81816c52935ccd94da8b4c9b517fda33862d41e39a8180ee21f68cf8);
        assertEq(report.marketIds[SPUSDG_MARKET], 0x723cf10b2c942b1ec28a15d7d706c0caf4edb3a8e7f6d3e85c5ec99ce13ba7f9);

        // spUSDC and xBTC were seeded on 2026-11-11; spUSDG is created and seeded by the payload.
        assertFalse(report.marketSeeded[SPUSDC_MARKET]);
        assertFalse(report.marketSeeded[XBTC_MARKET]);
        assertTrue(report.marketSeeded[SPUSDG_MARKET]);

        _assertMarketSeeded(
            MORPHO,
            _market(SPUSDG_MARKET),
            MARKET_SEED_SUPPLY,
            MARKET_SEED_BORROW,
            _collateralFor(ORACLE_SPUSDG, MARKET_SEED_COLLATERAL_VALUE)
        );
    }

    function test_roles() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.owner(),   OWNER);
        assertEq(vault_.curator(), CURATOR);

        assertTrue(vault_.isAllocator(ALLOCATOR_RELAYER));
        assertTrue(vault_.isAllocator(ALLOCATOR_PAU));

        assertTrue(vault_.isSentinel(SENTINEL_SOTER));
        assertTrue(vault_.isSentinel(SENTINEL_SPARK));

        // Governance, the curator and the spUSDC PAU proxy, which receives the fees, hold no other role.
        _assertNotAllocatorOrSentinel(vault, OWNER);
        _assertNotAllocatorOrSentinel(vault, CURATOR);
        _assertNotAllocatorOrSentinel(vault, XLayer.SPUSDC_PAU_ALM_PROXY);
    }

    function test_payloadKeepsNoRoleOrFunds() public view {
        _assertNoVaultRole(vault, deploymentPayload);

        address[] memory tokens = new address[](5);

        ( tokens[0], tokens[1], tokens[2], tokens[3], tokens[4] ) =
            ( ASSET, XBTC, XLayer.USDG, SPUSDG, XLayer.SPARK_VAULT_V2_SPUSDC );

        _assertNoBalances(deploymentPayload, tokens);
    }

    function test_configuration() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.name(),   VAULT_NAME);
        assertEq(vault_.symbol(), VAULT_SYMBOL);

        assertEq(vault_.performanceFee(),                PERFORMANCE_FEE);
        assertEq(vault_.performanceFeeRecipient(),       PERFORMANCE_FEE_RECIPIENT);
        assertEq(vault_.managementFee(),                 MANAGEMENT_FEE);
        assertEq(vault_.managementFeeRecipient(),        MANAGEMENT_FEE_RECIPIENT);
        assertEq(vault_.forceDeallocatePenalty(adapter), 0);

        assertEq(vault_.maxRate(),          MAX_RATE);
        assertEq(vault_.liquidityAdapter(), address(0));

        _assertSingleAdapterNoGates(vault, adapter, ADAPTER_REGISTRY);
    }

    function test_caps() public view {
        _assertCaps(vault, _adapterIdData(adapter), ADAPTER_ABSOLUTE_CAP);

        _assertMarketCaps(vault, adapter, _market(SPUSDC_MARKET), 100_000_000e6);
        _assertMarketCaps(vault, adapter, _market(XBTC_MARKET),    10_000_000e6);
        _assertMarketCaps(vault, adapter, _market(SPUSDG_MARKET), 100_000_000e6);
    }

    function test_timelocksAndAbdications() public view {
        _assertAtlasTimelocks(vault, adapter, 3 days, 7 days);
    }

    function test_vaultSeed() public view {
        _assertVaultSeed(vault, VAULT_SEED_MIN_ASSETS);

        assertEq(IVaultV2Like(vault).totalAssets(), VAULT_SEED_MIN_ASSETS);
    }

    // Every setting matches the live vault as of the fork block. The payload also sets up front
    // the spUSDC PAU allocator and the spUSDG caps the live vault received later (GOV-385, GOV-392).
    function test_matchesLiveVault() public view {
        _assertSameSettings(_vaultSettings(vault, adapter), _vaultSettings(LIVE_VAULT, LIVE_ADAPTER));

        IVaultV2Like live = IVaultV2Like(LIVE_VAULT);

        assertTrue(live.isAllocator(ALLOCATOR_RELAYER));
        assertTrue(live.isSentinel(SENTINEL_SOTER));
        assertTrue(live.isSentinel(SENTINEL_SPARK));

        // The spUSDC and xBTC caps, which the live vault had at the fork block.
        _assertCaps(LIVE_VAULT, _collateralIdData(_market(SPUSDC_MARKET).collateralToken), SPUSDC_CAP);
        _assertCaps(LIVE_VAULT, _collateralIdData(_market(XBTC_MARKET).collateralToken),   XBTC_CAP);
        _assertCaps(LIVE_VAULT, _marketIdData(LIVE_ADAPTER, _market(SPUSDC_MARKET)),       SPUSDC_CAP);
        _assertCaps(LIVE_VAULT, _marketIdData(LIVE_ADAPTER, _market(XBTC_MARKET)),         XBTC_CAP);
        _assertCaps(LIVE_VAULT, _adapterIdData(LIVE_ADAPTER),                              ADAPTER_ABSOLUTE_CAP);
    }

    function test_curatorChangesWaitForTimelock() public {
        _assertCuratorChangeWaitsForTimelock(vault, CURATOR, _marketIdData(adapter, _market(XBTC_MARKET)), 20_000_000e6, 7 days);
    }

    function test_sentinelsCanRevokeAndDecreaseCaps() public {
        _assertSentinelCanRevokeAndDecreaseCap(vault, CURATOR, SENTINEL_SPARK, _marketIdData(adapter, _market(SPUSDG_MARKET)));
        _assertSentinelCanRevokeAndDecreaseCap(vault, CURATOR, SENTINEL_SOTER, _marketIdData(adapter, _market(XBTC_MARKET)));
    }

    function test_payloadCannotActAfterHandover() public {
        _assertCannotActAfterHandover(vault, deploymentPayload);
    }

    // The relayer allocates directly; the spUSDC PAU through its Administered Agent, as on the live vault.
    function test_allocatorsCanAllocate() public {
        _assertDepositAllocateWithdraw(vault, adapter, ALLOCATOR_RELAYER, _market(XBTC_MARKET),   20_000_000e6, 5_000_000e6);
        _assertDepositAllocateWithdraw(vault, adapter, ALLOCATOR_PAU,     _market(SPUSDG_MARKET), 20_000_000e6, 5_000_000e6);
    }

    function test_allocationCapped() public {
        _assertAllocationCapped(vault, adapter, ALLOCATOR_RELAYER, _market(XBTC_MARKET), XBTC_CAP);
    }

}

contract XLayerSparkBlueChipUSDCVaultPayloadEdgeCasesTest is XLayerSparkBlueChipUSDCVaultPayloadTestBase {

    // The payload is a temporary allocator for `setMaxRate` only, and the seed is the only mint.
    function test_deploymentEvents() public {
        vm.recordLogs();

        _deploy();

        Vm.Log[] memory logs = vm.getRecordedLogs();

        address[] memory allocators = new address[](4);
        bool[]    memory allocated  = new bool[](4);

        ( allocators[0], allocated[0] ) = ( ALLOCATOR_RELAYER, true  );
        ( allocators[1], allocated[1] ) = ( ALLOCATOR_PAU,     true  );
        ( allocators[2], allocated[2] ) = ( deploymentPayload, true  );
        ( allocators[3], allocated[3] ) = ( deploymentPayload, false );

        _assertRoleEvents(logs, vault, SET_IS_ALLOCATOR_TOPIC, allocators, allocated);

        address[] memory sentinels = new address[](2);
        bool[]    memory sentinel  = new bool[](2);

        ( sentinels[0], sentinel[0] ) = ( SENTINEL_SOTER, true );
        ( sentinels[1], sentinel[1] ) = ( SENTINEL_SPARK, true );

        _assertRoleEvents(logs, vault, SET_IS_SENTINEL_TOPIC, sentinels, sentinel);

        _assertOnlySeedMint(logs, vault, VAULT_SEED_MIN_ASSETS * 1e12);
    }

    // Without the seeds at its address the whole deployment reverts, including the oracle creation.
    function test_revertsWhenNotFunded() public {
        vm.expectRevert();
        new XLayerSparkBlueChipUSDCVaultPayload();

        assertEq(ORACLE_SPUSDG.code.length, 0, "oracle created by a reverted deployment");
    }

    function test_revertsWhenVaultSeedMissing() public {
        address predicted = _nextCreateAddress();

        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        _fund(predicted, tokens, amounts);

        // One unit short: the market seed still succeeds, then the vault seed check fails.
        deal(ASSET, predicted, IERC20TestLike(ASSET).balanceOf(predicted) - 1);

        vm.expectRevert("MorphoVaultV2PayloadBase/vault-seed-not-funded");
        new XLayerSparkBlueChipUSDCVaultPayload();
    }

    // Anyone can create the spUSDG oracle first with the same inputs: it lands at the same address
    // and the payload reuses it.
    function test_oracleCreatedBeforehand() public {
        vm.prank(makeAddr("frontrunner"));
        address oracle = IMorphoChainlinkOracleV2FactoryLike(ORACLE_FACTORY).createMorphoChainlinkOracleV2(
            SPUSDG, ORACLE_SPUSDG_SAMPLE, address(0), address(0), 6,
            address(0), 1,                address(0), address(0), 6,
            ORACLE_SPUSDG_SALT
        );

        assertEq(oracle, ORACLE_SPUSDG);

        _deploy();

        assertEq(IVaultV2Like(vault).owner(), OWNER);
    }

}
