// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Vm } from "../../../lib/forge-std/src/Vm.sol";

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IMorphoOracleLike, MarketParams } from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC4626MinimalLike } from "../../MorphoVaultV2PayloadBase.sol";

import { IERC20TestLike, MorphoVaultV2PayloadTestBase } from "../../MorphoVaultV2TestBase.t.sol";

import { Deploy } from "./Deploy.s.sol";

import { XLayerSparkBlueChipUSDT0VaultPayload } from "./XLayerSparkBlueChipUSDT0VaultPayload.sol";

abstract contract XLayerSparkBlueChipUSDT0VaultPayloadTestBase is MorphoVaultV2PayloadTestBase {

    string internal constant XLAYER_RPC_URL = "https://rpc.xlayer.tech";

    // X Layer block 77,383,500, 2026-12-01, just before the live deployment (blocks 77,383,540 to
    // 77,383,755): no USDT0 market and no spUSDT oracle exist yet.
    uint256 internal constant BLOCK_BEFORE_LIVE = 77_383_500;

    // After the live deployment, verified at block 77,383,771.
    uint256 internal constant BLOCK_AFTER_LIVE = 77_383_800;

    /**********************************************************************************************/
    /*** The expected deployment, written out here independently of the payload                ***/
    /**********************************************************************************************/

    address internal constant MORPHO           = 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5;
    address internal constant IRM              = 0x5688FF1aBC4089cB69dC0F56727E696A49D77E24;
    address internal constant VAULT_FACTORY    = 0x63D6eAc0d16D57dd131D9023ADb060277d3237d7;
    address internal constant ADAPTER_FACTORY  = 0xDD0FC0c74bd89A9C6623202473E75CbF472b33A4;
    address internal constant ADAPTER_REGISTRY = 0xe9F2A824Eb33B97D0F7b3266A569d71342104829;
    address internal constant ORACLE_FACTORY   = 0x625Eb26d759ef8077202d4a5A63098B4B28616Db;

    address internal constant ASSET  = XLayer.USDT0;
    address internal constant SPUSDT = XLayer.SPARK_VAULT_V2_SPUSDT;
    address internal constant SPUSDC = XLayer.SPARK_VAULT_V2_SPUSDC;
    address internal constant XBTC   = 0xb7C00000bcDEeF966b20B3D884B98E64d2b06b4f;

    string  internal constant VAULT_NAME   = "Spark Blue Chip USDT0 Vault";
    string  internal constant VAULT_SYMBOL = "sparkUSDT0bc";
    bytes32 internal constant VAULT_SALT   = keccak256("spark.xlayer.sparkBlueChipUSDT0Vault");

    address internal constant OWNER   = 0xCF5af6F53ceC74B791cb4182aC778ca9CD323510;  // Spark Executor
    address internal constant CURATOR = 0x0f963A8A8c01042B69054e787E5763ABbB0646A3;

    address internal constant ALLOCATOR_RELAYER   = 0x8a25A24EDE9482C4Fc0738F99611BE58F1c839AB;
    address internal constant ALLOCATOR_FREEZABLE = 0x9449ed367C60ea757544fd990B57e1C2D0Ec3A94;  // spUSDT ALM proxy (freezable)
    address internal constant ALLOCATOR_AGENT     = 0x79b4055Eda153f739B5EA63C9B647c1a095059f5;  // Spark Administered Agent

    address internal constant SENTINEL_SOTER = 0xf5748bBeFa17505b2F7222B23ae11584932C908B;
    address internal constant SENTINEL_SPARK = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;

    uint256 internal constant PERFORMANCE_FEE           = 0.1e18;
    address internal constant PERFORMANCE_FEE_RECIPIENT = 0x83A914C361bB729EB6BEBC8C7bA993667A0E6Df8;  // spUSDT ALM proxy
    uint256 internal constant MANAGEMENT_FEE            = 0;
    address internal constant MANAGEMENT_FEE_RECIPIENT  = 0x83A914C361bB729EB6BEBC8C7bA993667A0E6Df8;

    uint256 internal constant MAX_RATE             = 63_419_583_967;  // 200% APR, per second
    uint256 internal constant ADAPTER_ABSOLUTE_CAP = type(uint128).max;

    uint256 internal constant MARKET_SEED_SUPPLY           = 1e6;
    uint256 internal constant MARKET_SEED_BORROW           = 0.9e6;
    uint256 internal constant MARKET_SEED_COLLATERAL_VALUE = 1.8e6;
    uint256 internal constant VAULT_SEED_ASSETS            = 1e6;

    address internal constant REFUND_RECIPIENT = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;  // spark-ops

    address internal constant ORACLE_SPUSDT = 0x61F1730e7A432A3207B2f9CfBe93c9d04137946a;
    address internal constant ORACLE_SPUSDC = 0xDe060edE08aDf62E923ef5861dBA115520980a5D;
    address internal constant ORACLE_XBTC   = 0x0ADB0ed5404025f4542ffB1c1Ef2693a27b727F6;

    uint256 internal constant SPUSDT_MARKET = 0;
    uint256 internal constant SPUSDC_MARKET = 1;
    uint256 internal constant XBTC_MARKET   = 2;

    uint256 internal constant SPUSDT_CAP = 100_000_000e6;
    uint256 internal constant SPUSDC_CAP =  10_000_000e6;
    uint256 internal constant XBTC_CAP   =  10_000_000e6;

    // The live vault, deployed by spark-ops on 2026-12-01.
    address internal constant LIVE_VAULT   = 0x30382798803c8911828c6c08d62b03267ED5Cfce;
    address internal constant LIVE_ADAPTER = 0x33aF3a1E36bf22a27A7DE3e813CbA32f365dc958;

    address internal vault;
    address internal adapter;

    function setUp() public virtual {
        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_BEFORE_LIVE);

        vm.label(MORPHO,  "morpho");
        vm.label(ASSET,   "usdt0");
        vm.label(SPUSDT,  "spUSDT");
        vm.label(SPUSDC,  "spUSDC");
        vm.label(OWNER,   "sparkExecutor");
        vm.label(CURATOR, "curator");
    }

    // Funded as Deploy.s.sol funds it.
    function _deploy() internal {
        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        _deployFundedAndMeasure(type(XLayerSparkBlueChipUSDT0VaultPayload).creationCode, tokens, amounts, REFUND_RECIPIENT);

        XLayerSparkBlueChipUSDT0VaultPayload.Report memory report =
            XLayerSparkBlueChipUSDT0VaultPayload(deploymentPayload).report();

        vault   = report.vault;
        adapter = report.adapter;

        vm.label(vault,   "vault");
        vm.label(adapter, "adapter");
    }

    function _market(uint256 i) internal pure returns (MarketParams memory) {
        address[3] memory collateral = [ SPUSDT,        SPUSDC,        XBTC        ];
        address[3] memory oracle     = [ ORACLE_SPUSDT, ORACLE_SPUSDC, ORACLE_XBTC ];
        uint256[3] memory lltv       = [ uint256(0.965e18), 0.965e18, 0.86e18 ];

        return MarketParams(ASSET, collateral[i], oracle[i], IRM, lltv[i]);
    }

}

contract XLayerSparkBlueChipUSDT0VaultPayloadTest is XLayerSparkBlueChipUSDT0VaultPayloadTestBase {

    function setUp() public override {
        super.setUp();

        _deploy();
    }

    function test_fitsTransactionLimits() public view {
        _assertFitsTransactionLimits(type(XLayerSparkBlueChipUSDT0VaultPayload).creationCode);
    }

    function test_deployedContracts() public view {
        _assertVaultAndAdapter(vault, adapter, VAULT_FACTORY, ADAPTER_FACTORY, ASSET, VAULT_SALT, MORPHO, IRM);
    }

    function test_spUSDTOracleCreatedAtExpectedAddress() public view {
        assertGt(ORACLE_SPUSDT.code.length, 0);

        // 1 spUSDT is priced at its redemption value in USDT0.
        assertEq(IMorphoOracleLike(ORACLE_SPUSDT).price(), 1e18 * IERC4626MinimalLike(SPUSDT).convertToAssets(1e18));
    }

    function test_markets() public view {
        XLayerSparkBlueChipUSDT0VaultPayload.Report memory report =
            XLayerSparkBlueChipUSDT0VaultPayload(deploymentPayload).report();

        // The market ids the live deployment recorded.
        assertEq(report.marketIds[SPUSDT_MARKET], 0x8d9b690e98a389a8bc8c1431bab41083c12224e2a1458e971b65d8dafcdb36bc);
        assertEq(report.marketIds[SPUSDC_MARKET], 0xe481ffc1fde0074cc2a601bd69ab2561b3e76056294d0e5cb2fb1216f605e9f5);
        assertEq(report.marketIds[XBTC_MARKET],   0xb9dc215487c1f2fe00195a520de018d6d66e5c65475edbc081a043bca944110a);

        for (uint256 i; i < 3; ++i) {
            assertTrue(report.marketSeeded[i]);

            _assertMarketSeeded(
                MORPHO,
                _market(i),
                MARKET_SEED_SUPPLY,
                MARKET_SEED_BORROW,
                _collateralFor(_market(i).oracle, MARKET_SEED_COLLATERAL_VALUE)
            );
        }
    }

    function test_roles() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.owner(),   OWNER);
        assertEq(vault_.curator(), CURATOR);

        assertTrue(vault_.isAllocator(ALLOCATOR_RELAYER));
        assertTrue(vault_.isAllocator(ALLOCATOR_FREEZABLE));
        assertTrue(vault_.isAllocator(ALLOCATOR_AGENT));

        assertTrue(vault_.isSentinel(SENTINEL_SOTER));
        assertTrue(vault_.isSentinel(SENTINEL_SPARK));

        // Governance, the curator and the spUSDT ALM proxy, which receives the fees, hold no other role.
        _assertNotAllocatorOrSentinel(vault, OWNER);
        _assertNotAllocatorOrSentinel(vault, CURATOR);
        _assertNotAllocatorOrSentinel(vault, PERFORMANCE_FEE_RECIPIENT);
    }

    function test_payloadKeepsNoRoleOrFunds() public view {
        _assertNoVaultRole(vault, deploymentPayload);

        address[] memory tokens = new address[](5);

        ( tokens[0], tokens[1], tokens[2], tokens[3], tokens[4] ) = ( ASSET, XLayer.USDC, XBTC, SPUSDT, SPUSDC );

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

        _assertMarketCaps(vault, adapter, _market(SPUSDT_MARKET), 100_000_000e6);
        _assertMarketCaps(vault, adapter, _market(SPUSDC_MARKET),  10_000_000e6);
        _assertMarketCaps(vault, adapter, _market(XBTC_MARKET),    10_000_000e6);
    }

    function test_timelocksAndAbdications() public view {
        _assertAtlasTimelocks(vault, adapter, 3 days, 7 days);
    }

    function test_vaultSeed() public view {
        _assertVaultSeed(vault, VAULT_SEED_ASSETS);
    }

    // All three markets are seeded: each takes 1 USDT0 and its borrow returns 0.9, the vault seed
    // takes 1, and the spUSDT collateral is minted from USDT0. The spUSDC collateral is minted
    // from USDC; xBTC is posted as it is.
    function test_fundingUsed() public view {
        uint256 spUsdtAssets = IERC4626MinimalLike(SPUSDT).convertToAssets(_collateralFor(ORACLE_SPUSDT, MARKET_SEED_COLLATERAL_VALUE));
        uint256 spUsdcAssets = IERC4626MinimalLike(SPUSDC).convertToAssets(_collateralFor(ORACLE_SPUSDC, MARKET_SEED_COLLATERAL_VALUE));

        assertApproxEqAbs(fundingUsed[0], 3 * (MARKET_SEED_SUPPLY - MARKET_SEED_BORROW) + VAULT_SEED_ASSETS + spUsdtAssets, 1);
        assertApproxEqAbs(fundingUsed[1], spUsdcAssets, 1);
        assertEq(fundingUsed[2],          _collateralFor(ORACLE_XBTC, MARKET_SEED_COLLATERAL_VALUE));

        _assertFundingMargin(2);
    }

    // Every setting matches the live vault, read after its deployment, on another fork.
    function test_matchesLiveVault() public {
        VaultSettings memory settings = _vaultSettings(vault, adapter);

        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_AFTER_LIVE);

        _assertSameSettings(settings, _vaultSettings(LIVE_VAULT, LIVE_ADAPTER));

        IVaultV2Like live = IVaultV2Like(LIVE_VAULT);

        assertTrue(live.isAllocator(ALLOCATOR_RELAYER));
        assertTrue(live.isAllocator(ALLOCATOR_FREEZABLE));
        assertTrue(live.isAllocator(ALLOCATOR_AGENT));
        assertTrue(live.isSentinel(SENTINEL_SOTER));
        assertTrue(live.isSentinel(SENTINEL_SPARK));

        assertEq(live.liquidityAdapter(),                     address(0));
        assertEq(live.forceDeallocatePenalty(LIVE_ADAPTER),   0);

        _assertCaps(LIVE_VAULT, _adapterIdData(LIVE_ADAPTER), ADAPTER_ABSOLUTE_CAP);

        _assertMarketCaps(LIVE_VAULT, LIVE_ADAPTER, _market(SPUSDT_MARKET), SPUSDT_CAP);
        _assertMarketCaps(LIVE_VAULT, LIVE_ADAPTER, _market(SPUSDC_MARKET), SPUSDC_CAP);
        _assertMarketCaps(LIVE_VAULT, LIVE_ADAPTER, _market(XBTC_MARKET),   XBTC_CAP);
    }

    function test_curatorChangesWaitForTimelock() public {
        _assertCuratorChangeWaitsForTimelock(vault, CURATOR, _marketIdData(adapter, _market(XBTC_MARKET)), 20_000_000e6, 7 days);
    }

    function test_sentinelsCanRevokeAndDecreaseCaps() public {
        _assertSentinelCanRevokeAndDecreaseCap(vault, CURATOR, SENTINEL_SOTER, _marketIdData(adapter, _market(XBTC_MARKET)));
        _assertSentinelCanRevokeAndDecreaseCap(vault, CURATOR, SENTINEL_SPARK, _marketIdData(adapter, _market(SPUSDT_MARKET)));
    }

    function test_payloadCannotActAfterHandover() public {
        _assertCannotActAfterHandover(vault, deploymentPayload);
    }

    function test_allocatorsCanAllocate() public {
        _assertDepositAllocateWithdraw(vault, adapter, ALLOCATOR_RELAYER,   _market(SPUSDT_MARKET), 2_000_000e6, 500_000e6);
        _assertDepositAllocateWithdraw(vault, adapter, ALLOCATOR_FREEZABLE, _market(SPUSDC_MARKET), 2_000_000e6, 500_000e6);
        _assertDepositAllocateWithdraw(vault, adapter, ALLOCATOR_AGENT,     _market(XBTC_MARKET),   2_000_000e6, 500_000e6);
    }

    function test_allocationCapped() public {
        _assertAllocationCapped(vault, adapter, ALLOCATOR_AGENT, _market(SPUSDC_MARKET), SPUSDC_CAP);
    }

    // What the December 17, 2026 spell does after the handover (X Layer item 3), for spUSDT's ALM
    // controller: 10M deposits refilling at 100M a day, unlimited withdrawals, at most 3 USDT0 per share.
    function test_liquidityLayerOnboarding() public {
        _assertLiquidityLayerOnboarding({
            vault             : vault,
            controller        : XLayer.ALM_CONTROLLER,
            rateLimits        : XLayer.ALM_RATE_LIMITS,
            almProxy          : XLayer.ALM_PROXY,
            admin             : XLayer.SPARK_EXECUTOR,
            depositMax        : 10_000_000e6,
            depositSlope      : uint256(100_000_000e6) / 1 days,
            maxAssetsPerShare : 3
        });
    }

}

contract XLayerSparkBlueChipUSDT0VaultPayloadEdgeCasesTest is XLayerSparkBlueChipUSDT0VaultPayloadTestBase {

    // The payload is a temporary allocator for `setMaxRate` only, and the seed is the only mint.
    function test_deploymentEvents() public {
        vm.recordLogs();

        _deploy();

        Vm.Log[] memory logs = vm.getRecordedLogs();

        address[] memory allocators = new address[](5);
        bool[]    memory allocated  = new bool[](5);

        ( allocators[0], allocated[0] ) = ( ALLOCATOR_RELAYER,   true  );
        ( allocators[1], allocated[1] ) = ( ALLOCATOR_FREEZABLE, true  );
        ( allocators[2], allocated[2] ) = ( ALLOCATOR_AGENT,     true  );
        ( allocators[3], allocated[3] ) = ( deploymentPayload,   true  );
        ( allocators[4], allocated[4] ) = ( deploymentPayload,   false );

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
        new XLayerSparkBlueChipUSDT0VaultPayload();

        assertEq(ORACLE_SPUSDT.code.length, 0, "oracle created by a reverted deployment");
    }

    // What the payload uses of each token is needed in full: one unit less and it reverts.
    function test_revertsWhenShortOfAnyToken() public {
        bytes memory creationCode = type(XLayerSparkBlueChipUSDT0VaultPayload).creationCode;

        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        uint256[] memory used = _measureFundingUsed(creationCode, tokens, amounts, REFUND_RECIPIENT);

        _assertRevertsWhenShort(creationCode, tokens, amounts, used);
    }

    // After the live deployment, the spUSDT oracle and all three markets exist with supply: the
    // payload reuses them, seeds none, uses only the vault seed and refunds the rest.
    function test_reusesLiveOracleAndMarkets() public {
        vm.createSelectFork(XLAYER_RPC_URL, BLOCK_AFTER_LIVE);

        _deploy();

        assertEq(fundingUsed[0], VAULT_SEED_ASSETS);
        assertEq(fundingUsed[1], 0);
        assertEq(fundingUsed[2], 0);

        XLayerSparkBlueChipUSDT0VaultPayload.Report memory report =
            XLayerSparkBlueChipUSDT0VaultPayload(deploymentPayload).report();

        for (uint256 i; i < 3; ++i) {
            assertFalse(report.marketSeeded[i]);
        }

        assertNotEq(vault, LIVE_VAULT);

        assertEq(IVaultV2Like(vault).owner(),       OWNER);
        assertEq(IVaultV2Like(vault).totalAssets(), VAULT_SEED_ASSETS);
    }

}
