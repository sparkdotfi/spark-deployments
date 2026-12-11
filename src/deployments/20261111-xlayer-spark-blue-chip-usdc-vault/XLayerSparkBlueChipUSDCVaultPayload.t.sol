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

import { Deploy } from "./Deploy.s.sol";

import { XLayerSparkBlueChipUSDCVaultPayload } from "./XLayerSparkBlueChipUSDCVaultPayload.sol";

abstract contract XLayerSparkBlueChipUSDCVaultPayloadTestBase is MorphoVaultV2PayloadTestBase {

    string internal constant XLAYER_RPC_URL = "https://rpc.xlayer.tech";

    /**********************************************************************************************/
    /*** The expected deployment, written out here independently of the payload                ***/
    /**********************************************************************************************/

    address internal constant MORPHO           = 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5;
    address internal constant IRM              = 0x5688FF1aBC4089cB69dC0F56727E696A49D77E24;
    address internal constant VAULT_FACTORY    = 0x63D6eAc0d16D57dd131D9023ADb060277d3237d7;
    address internal constant ADAPTER_FACTORY  = 0xDD0FC0c74bd89A9C6623202473E75CbF472b33A4;
    address internal constant ADAPTER_REGISTRY = 0xe9F2A824Eb33B97D0F7b3266A569d71342104829;
    address internal constant ORACLE_FACTORY   = 0x625Eb26d759ef8077202d4a5A63098B4B28616Db;

    address internal constant ASSET  = XLayer.USDC;
    address internal constant SPUSDC = XLayer.SPARK_VAULT_V2_SPUSDC;
    address internal constant SPUSDG = 0x79fa5824C20a769639d5F80A0B16ad29fF226Dfc;
    address internal constant XBTC   = 0xb7C00000bcDEeF966b20B3D884B98E64d2b06b4f;

    string  internal constant VAULT_NAME   = "Spark Blue Chip USDC";
    string  internal constant VAULT_SYMBOL = "sparkUSDCbc";
    bytes32 internal constant VAULT_SALT   = keccak256("spark.xlayer.sparkBlueChipUSDCVault");

    address internal constant OWNER   = 0xCF5af6F53ceC74B791cb4182aC778ca9CD323510;  // Spark Executor
    address internal constant CURATOR = 0x0f963A8A8c01042B69054e787E5763ABbB0646A3;

    address internal constant ALLOCATOR_RELAYER = 0x8a25A24EDE9482C4Fc0738F99611BE58F1c839AB;
    address internal constant ALLOCATOR_PAU     = 0x79b4055Eda153f739B5EA63C9B647c1a095059f5;  // spUSDC PAU Administered Agent

    address internal constant SENTINEL_SOTER = 0xf5748bBeFa17505b2F7222B23ae11584932C908B;
    address internal constant SENTINEL_SPARK = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;

    uint256 internal constant PERFORMANCE_FEE           = 0.1e18;
    address internal constant PERFORMANCE_FEE_RECIPIENT = 0xe6D5d041Fc5e7fDD0A53C13e78a1cc7e4ffCb667;  // spUSDC PAU ALM proxy
    uint256 internal constant MANAGEMENT_FEE            = 0;
    address internal constant MANAGEMENT_FEE_RECIPIENT  = 0xe6D5d041Fc5e7fDD0A53C13e78a1cc7e4ffCb667;

    uint256 internal constant MAX_RATE             = 63_419_583_967;  // 200% APR, per second
    uint256 internal constant ADAPTER_ABSOLUTE_CAP = type(uint128).max;

    uint256 internal constant MARKET_SEED_SUPPLY           = 1e6;
    uint256 internal constant MARKET_SEED_BORROW           = 0.9e6;
    uint256 internal constant MARKET_SEED_COLLATERAL_VALUE = 1.8e6;
    uint256 internal constant VAULT_SEED_ASSETS            = 1e6;

    address internal constant REFUND_RECIPIENT = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;  // spark-ops

    address internal constant ORACLE_SPUSDC = 0xDe060edE08aDf62E923ef5861dBA115520980a5D;
    address internal constant ORACLE_XBTC   = 0x0ADB0ed5404025f4542ffB1c1Ef2693a27b727F6;
    address internal constant ORACLE_SPUSDG = 0xAB23A425329b4885cA9D2fE5537b9C36E5aEdA2B;

    uint256 internal constant ORACLE_SPUSDG_SAMPLE = 1e18;
    bytes32 internal constant ORACLE_SPUSDG_SALT   = bytes32(0);

    uint256 internal constant SPUSDC_MARKET = 0;
    uint256 internal constant XBTC_MARKET   = 1;
    uint256 internal constant SPUSDG_MARKET = 2;

    uint256 internal constant SPUSDC_CAP = 100_000_000e6;
    uint256 internal constant XBTC_CAP   =  10_000_000e6;
    uint256 internal constant SPUSDG_CAP = 100_000_000e6;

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

    // Funded as Deploy.s.sol funds it.
    function _deploy() internal {
        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        _deployFundedAndMeasure(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode, tokens, amounts, REFUND_RECIPIENT);

        XLayerSparkBlueChipUSDCVaultPayload.Report memory report =
            XLayerSparkBlueChipUSDCVaultPayload(deploymentPayload).report();

        vault   = report.vault;
        adapter = report.adapter;

        vm.label(vault,   "vault");
        vm.label(adapter, "adapter");
    }

    function _market(uint256 i) internal pure returns (MarketParams memory) {
        address[3] memory collateral = [ SPUSDC,        XBTC,        SPUSDG        ];
        address[3] memory oracle     = [ ORACLE_SPUSDC, ORACLE_XBTC, ORACLE_SPUSDG ];
        uint256[3] memory lltv       = [ uint256(0.965e18), 0.86e18, 0.945e18 ];

        return MarketParams(ASSET, collateral[i], oracle[i], IRM, lltv[i]);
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
        _assertNotAllocatorOrSentinel(vault, PERFORMANCE_FEE_RECIPIENT);
    }

    function test_payloadKeepsNoRoleOrFunds() public view {
        _assertNoVaultRole(vault, deploymentPayload);

        address[] memory tokens = new address[](5);

        ( tokens[0], tokens[1], tokens[2], tokens[3], tokens[4] ) =
            ( ASSET, XBTC, XLayer.USDG, SPUSDG, SPUSDC );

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
        _assertVaultSeed(vault, VAULT_SEED_ASSETS);
    }

    // Only the spUSDG market is seeded: it takes 1 USDC and its borrow returns 0.9, and the vault
    // seed takes 1. The spUSDG collateral is minted from USDG; spUSDC and xBTC take none.
    function test_fundingUsed() public view {
        assertEq(fundingUsed[0], MARKET_SEED_SUPPLY - MARKET_SEED_BORROW + VAULT_SEED_ASSETS);
        assertEq(fundingUsed[1], 0);

        assertApproxEqAbs(
            fundingUsed[2],
            IERC4626MinimalLike(SPUSDG).convertToAssets(_collateralFor(ORACLE_SPUSDG, MARKET_SEED_COLLATERAL_VALUE)),
            1
        );

        _assertFundingMargin(2);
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

        _assertOnlySeedMint(logs, vault, VAULT_SEED_ASSETS * 1e12);
    }

    // Without the seeds at its address the whole deployment reverts, including the oracle creation.
    function test_revertsWhenNotFunded() public {
        vm.expectRevert();
        new XLayerSparkBlueChipUSDCVaultPayload();

        assertEq(ORACLE_SPUSDG.code.length, 0, "oracle created by a reverted deployment");
    }

    // What the payload uses of each token is needed in full: one unit less and it reverts.
    function test_revertsWhenShortOfAnyToken() public {
        bytes memory creationCode = type(XLayerSparkBlueChipUSDCVaultPayload).creationCode;

        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        uint256[] memory used = _measureFundingUsed(creationCode, tokens, amounts, REFUND_RECIPIENT);

        _assertRevertsWhenShort(creationCode, tokens, amounts, used);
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
