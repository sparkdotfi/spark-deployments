// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Vm } from "../../../lib/forge-std/src/Vm.sol";

import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";

import { IMorphoLike, MarketParams } from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC20TestLike, MorphoVaultV2PayloadTestBase } from "../../MorphoVaultV2TestBase.t.sol";

import { Deploy } from "./Deploy.s.sol";

import { EthereumSentoraSparkPYUSDVaultPayload } from "./EthereumSentoraSparkPYUSDVaultPayload.sol";

abstract contract EthereumSentoraSparkPYUSDVaultPayloadTestBase is MorphoVaultV2PayloadTestBase {

    /**********************************************************************************************/
    /*** The expected deployment, written out here independently of the payload                ***/
    /**********************************************************************************************/

    address internal constant MORPHO           = Ethereum.MORPHO;
    address internal constant IRM              = Ethereum.MORPHO_DEFAULT_IRM;
    address internal constant VAULT_FACTORY    = Ethereum.MORPHO_VAULT_V2_FACTORY;
    address internal constant ADAPTER_FACTORY  = Ethereum.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY;
    address internal constant ADAPTER_REGISTRY = Ethereum.MORPHO_VAULT_V2_ADAPTER_REGISTRY;

    address internal constant ASSET = Ethereum.PYUSD;

    string  internal constant VAULT_NAME   = "Sentora x Spark PYUSD";
    string  internal constant VAULT_SYMBOL = "sxsPYUSD";
    bytes32 internal constant VAULT_SALT   = keccak256("spark.eth.sentoraSparkPYUSDVault");

    address internal constant OWNER   = 0x3300f198988e4C9C63F75dF86De36421f06af8c4;  // Spark Proxy
    address internal constant CURATOR = 0xff070333654aaE76A0A77465E4F0fd101C57c03F;  // Sentora and Soter Labs 2-of-2 Safe

    address internal constant ALLOCATOR_SENTORA_SAFE = 0x9e396dE3312D373b87F9BD8763fb48184b42aac0;
    address internal constant ALLOCATOR_SENTORA_EOA  = 0xC4Ba4e822C420452fe2BAB93211208D3CcBd79D3;

    address internal constant SENTINEL_SOTER_GOVOPS = 0xf5748bBeFa17505b2F7222B23ae11584932C908B;
    address internal constant SENTINEL_SOTER        = 0xb5bFd4883256089Dc58D962b80ab7068e71E7c80;
    address internal constant SENTINEL_SENTORA      = 0x9e396dE3312D373b87F9BD8763fb48184b42aac0;
    address internal constant SENTINEL_SPARK        = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;

    uint256 internal constant PERFORMANCE_FEE           = 0.1e18;
    address internal constant PERFORMANCE_FEE_RECIPIENT = 0xbE6b7dCa8D5FCE23B07E0Da9b01d466b95b3EDF3;
    uint256 internal constant MANAGEMENT_FEE            = 0;
    address internal constant MANAGEMENT_FEE_RECIPIENT  = 0xbE6b7dCa8D5FCE23B07E0Da9b01d466b95b3EDF3;
    uint256 internal constant FORCE_DEALLOCATE_PENALTY  = 0.0001e18;

    uint256 internal constant MAX_RATE             = 63_419_583_967;  // 200% APR, per second
    uint256 internal constant ADAPTER_ABSOLUTE_CAP = type(uint128).max;

    uint256 internal constant MARKET_SEED_SUPPLY           = 1e6;
    uint256 internal constant MARKET_SEED_BORROW           = 0.9e6;
    uint256 internal constant MARKET_SEED_COLLATERAL_VALUE = 1.8e6;
    uint256 internal constant VAULT_SEED_ASSETS            = 1e6;

    address internal constant REFUND_RECIPIENT = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;  // spark-ops

    address internal constant ORACLE_WETH  = 0x727c2B72d9723a3cd053962d5bB2bffcA2F9a54d;
    address internal constant ORACLE_WBTC  = 0x09dbf9502d43445b33883837a51D06Fc9B9CdEC4;
    address internal constant ORACLE_CBBTC = 0xA6D6950c9F177F1De7f7757FB33539e3Ec60182a;
    address internal constant ORACLE_WEETH = 0xa3A7A3ceFee206f9d7Fe00eC3C83324ED4228411;

    uint256 internal constant WETH_  = 0;
    uint256 internal constant WBTC_  = 1;
    uint256 internal constant CBBTC_ = 2;
    uint256 internal constant WEETH_ = 3;

    address internal vault;
    address internal adapter;

    function setUp() public virtual {
        // Ethereum block 26,539,400, 2026-12-01, before the live PYUSD vault deployment: the WETH,
        // WBTC and weETH markets do not exist yet; the cbBTC market exists with supply.
        vm.createSelectFork(getChain("mainnet").rpcUrl, 26_539_400);

        vm.label(MORPHO,  "morpho");
        vm.label(ASSET,   "pyusd");
        vm.label(OWNER,   "sparkProxy");
        vm.label(CURATOR, "curator");
    }

    // Funded as Deploy.s.sol funds it.
    function _deploy() internal {
        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        _deployFundedAndMeasure(type(EthereumSentoraSparkPYUSDVaultPayload).creationCode, tokens, amounts, REFUND_RECIPIENT);

        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        vault   = report.vault;
        adapter = report.adapter;

        vm.label(vault,   "vault");
        vm.label(adapter, "adapter");
    }

    function _market(uint256 i) internal pure returns (MarketParams memory) {
        address[4] memory collateral = [ Ethereum.WETH, Ethereum.WBTC, Ethereum.CBBTC, Ethereum.WEETH ];
        address[4] memory oracle     = [ ORACLE_WETH,   ORACLE_WBTC,   ORACLE_CBBTC,   ORACLE_WEETH   ];
        uint256[4] memory lltv       = [ uint256(0.86e18), 0.86e18, 0.86e18, 0.77e18 ];

        return MarketParams(ASSET, collateral[i], oracle[i], IRM, lltv[i]);
    }

}

contract EthereumSentoraSparkPYUSDVaultPayloadTest is EthereumSentoraSparkPYUSDVaultPayloadTestBase {

    function setUp() public override {
        super.setUp();

        _deploy();
    }

    function test_fitsTransactionLimits() public view {
        _assertFitsTransactionLimits(type(EthereumSentoraSparkPYUSDVaultPayload).creationCode);
    }

    function test_deployedContracts() public view {
        _assertVaultAndAdapter(vault, adapter, VAULT_FACTORY, ADAPTER_FACTORY, ASSET, VAULT_SALT, MORPHO, IRM);
    }

    function test_markets() public view {
        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        // WETH, WBTC and weETH are created and seeded by the payload; cbBTC was already seeded.
        bool[4] memory expectedSeeded = [true, true, false, true];

        for (uint256 i; i < 4; ++i) {
            assertEq(report.marketIds[i],    _marketId(_market(i)));
            assertEq(report.marketSeeded[i], expectedSeeded[i]);

            if (!expectedSeeded[i]) continue;

            _assertMarketSeeded(
                MORPHO,
                _market(i),
                MARKET_SEED_SUPPLY,
                MARKET_SEED_BORROW,
                _collateralFor(_market(i).oracle, MARKET_SEED_COLLATERAL_VALUE)
            );
        }

        // Seeded before the fork block by someone else: 1 PYUSD supplied, 0.89 borrowed.
        ( uint128 cbbtcSupply,, uint128 cbbtcBorrow,,, ) = IMorphoLike(MORPHO).market(report.marketIds[CBBTC_]);

        assertGe(cbbtcSupply, MARKET_SEED_SUPPLY);
        assertGt(cbbtcBorrow, 0);
    }

    function test_roles() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.owner(),   OWNER);
        assertEq(vault_.curator(), CURATOR);

        assertTrue(vault_.isAllocator(ALLOCATOR_SENTORA_SAFE));
        assertTrue(vault_.isAllocator(ALLOCATOR_SENTORA_EOA));

        assertTrue(vault_.isSentinel(SENTINEL_SOTER_GOVOPS));
        assertTrue(vault_.isSentinel(SENTINEL_SOTER));
        assertTrue(vault_.isSentinel(SENTINEL_SENTORA));
        assertTrue(vault_.isSentinel(SENTINEL_SPARK));

        // Governance, the curator and the Liquidity Layer only allocate through the allocators above.
        _assertNotAllocatorOrSentinel(vault, OWNER);
        _assertNotAllocatorOrSentinel(vault, CURATOR);
        _assertNotAllocatorOrSentinel(vault, Ethereum.ALM_PROXY);
        _assertNotAllocatorOrSentinel(vault, Ethereum.ALM_RELAYER_MULTISIG);
    }

    function test_payloadKeepsNoRoleOrFunds() public view {
        _assertNoVaultRole(vault, deploymentPayload);

        _assertNoBalances(deploymentPayload, fundingTokens);
    }

    function test_configuration() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.name(),   VAULT_NAME);
        assertEq(vault_.symbol(), VAULT_SYMBOL);

        assertEq(vault_.performanceFee(),                PERFORMANCE_FEE);
        assertEq(vault_.performanceFeeRecipient(),       PERFORMANCE_FEE_RECIPIENT);
        assertEq(vault_.managementFee(),                 MANAGEMENT_FEE);
        assertEq(vault_.managementFeeRecipient(),        MANAGEMENT_FEE_RECIPIENT);
        assertEq(vault_.forceDeallocatePenalty(adapter), FORCE_DEALLOCATE_PENALTY);

        assertEq(vault_.maxRate(),          MAX_RATE);
        assertEq(vault_.liquidityAdapter(), address(0));

        _assertSingleAdapterNoGates(vault, adapter, ADAPTER_REGISTRY);
    }

    function test_caps() public view {
        _assertCaps(vault, _adapterIdData(adapter), ADAPTER_ABSOLUTE_CAP);

        _assertMarketCaps(vault, adapter, _market(WETH_),  50_000_000e6);
        _assertMarketCaps(vault, adapter, _market(WBTC_),  50_000_000e6);
        _assertMarketCaps(vault, adapter, _market(CBBTC_), 50_000_000e6);
        _assertMarketCaps(vault, adapter, _market(WEETH_),  5_000_000e6);
    }

    function test_timelocksAndAbdications() public view {
        _assertAtlasTimelocks(vault, adapter, 3 days, 7 days);
    }

    function test_vaultSeed() public view {
        _assertVaultSeed(vault, VAULT_SEED_ASSETS);
    }

    // Three markets seeded: each takes 1 PYUSD and its borrow returns 0.9, and the vault seed takes 1.
    // The collateral is exactly what the oracle asks for; cbBTC, already seeded, takes none.
    function test_fundingUsed() public view {
        assertEq(fundingUsed[0], 3 * (MARKET_SEED_SUPPLY - MARKET_SEED_BORROW) + VAULT_SEED_ASSETS);

        assertEq(fundingUsed[1], _collateralFor(ORACLE_WETH,  MARKET_SEED_COLLATERAL_VALUE));
        assertEq(fundingUsed[2], _collateralFor(ORACLE_WBTC,  MARKET_SEED_COLLATERAL_VALUE));
        assertEq(fundingUsed[3], 0);
        assertEq(fundingUsed[4], _collateralFor(ORACLE_WEETH, MARKET_SEED_COLLATERAL_VALUE));

        _assertFundingMargin(3);
    }

    function test_curatorChangesWaitForTimelock() public {
        _assertCuratorChangeWaitsForTimelock(vault, CURATOR, _marketIdData(adapter, _market(WETH_)), 60_000_000e6, 7 days);
    }

    function test_sentinelsCanRevokeAndDecreaseCaps() public {
        _assertSentinelCanRevokeAndDecreaseCap(vault, CURATOR, SENTINEL_SPARK,   _marketIdData(adapter, _market(WETH_)));
        _assertSentinelCanRevokeAndDecreaseCap(vault, CURATOR, SENTINEL_SENTORA, _marketIdData(adapter, _market(WBTC_)));
    }

    function test_payloadCannotActAfterHandover() public {
        _assertCannotActAfterHandover(vault, deploymentPayload);
    }

    function test_depositAllocateAndWithdraw() public {
        _assertDepositAllocateWithdraw(vault, adapter, ALLOCATOR_SENTORA_EOA, _market(WEETH_), 10_000_000e6, 5_000_000e6);
    }

    function test_allocationCapped() public {
        _assertAllocationCapped(vault, adapter, ALLOCATOR_SENTORA_EOA, _market(WEETH_), 5_000_000e6);
    }

    // What the December 17, 2026 spell does after the handover (item 6): 10M deposits refilling at
    // 100M a day, unlimited withdrawals, at most 3 PYUSD per share.
    function test_liquidityLayerOnboarding() public {
        _assertLiquidityLayerOnboarding({
            vault             : vault,
            controller        : Ethereum.ALM_CONTROLLER,
            rateLimits        : Ethereum.ALM_RATE_LIMITS,
            almProxy          : Ethereum.ALM_PROXY,
            admin             : Ethereum.SPARK_PROXY,
            depositMax        : 10_000_000e6,
            depositSlope      : uint256(100_000_000e6) / 1 days,
            maxAssetsPerShare : 3
        });
    }

}

contract EthereumSentoraSparkPYUSDVaultPayloadEdgeCasesTest is EthereumSentoraSparkPYUSDVaultPayloadTestBase {

    // The payload is a temporary allocator for `setMaxRate` only, and the seed is the only mint.
    function test_deploymentEvents() public {
        vm.recordLogs();

        _deploy();

        Vm.Log[] memory logs = vm.getRecordedLogs();

        address[] memory allocators = new address[](4);
        bool[]    memory allocated  = new bool[](4);

        ( allocators[0], allocated[0] ) = ( ALLOCATOR_SENTORA_SAFE, true  );
        ( allocators[1], allocated[1] ) = ( ALLOCATOR_SENTORA_EOA,  true  );
        ( allocators[2], allocated[2] ) = ( deploymentPayload,      true  );
        ( allocators[3], allocated[3] ) = ( deploymentPayload,      false );

        _assertRoleEvents(logs, vault, SET_IS_ALLOCATOR_TOPIC, allocators, allocated);

        address[] memory sentinels = new address[](4);
        bool[]    memory sentinel  = new bool[](4);

        ( sentinels[0], sentinel[0] ) = ( SENTINEL_SOTER_GOVOPS, true );
        ( sentinels[1], sentinel[1] ) = ( SENTINEL_SOTER,        true );
        ( sentinels[2], sentinel[2] ) = ( SENTINEL_SENTORA,      true );
        ( sentinels[3], sentinel[3] ) = ( SENTINEL_SPARK,        true );

        _assertRoleEvents(logs, vault, SET_IS_SENTINEL_TOPIC, sentinels, sentinel);

        _assertOnlySeedMint(logs, vault, 1e18);
    }

    // Without the seeds at its address the whole deployment reverts: no market, vault or role is left behind.
    function test_revertsWhenNotFunded() public {
        vm.expectRevert();
        new EthereumSentoraSparkPYUSDVaultPayload();

        ( ,,,, uint128 lastUpdate, ) = IMorphoLike(MORPHO).market(_marketId(_market(WETH_)));

        assertEq(lastUpdate, 0, "market created by a reverted deployment");
    }

    // What the payload uses of each token is needed in full: one unit less and it reverts.
    function test_revertsWhenShortOfAnyToken() public {
        bytes memory creationCode = type(EthereumSentoraSparkPYUSDVaultPayload).creationCode;

        ( address[] memory tokens, uint256[] memory amounts ) = new Deploy().funding();

        uint256[] memory used = _measureFundingUsed(creationCode, tokens, amounts, REFUND_RECIPIENT);

        _assertRevertsWhenShort(creationCode, tokens, amounts, used);
    }

    // Anyone can create and seed a market before the payload lands; the payload then uses it as it is.
    function test_marketCreatedAndSeededBeforehand() public {
        MarketParams memory weth = _market(WETH_);

        address frontrunner = makeAddr("frontrunner");

        deal(ASSET, frontrunner, 1e6);

        vm.startPrank(frontrunner);
        IMorphoLike(MORPHO).createMarket(weth);
        IERC20TestLike(ASSET).approve(MORPHO, 1e6);
        IMorphoLike(MORPHO).supply(weth, 1e6, 0, frontrunner, "");
        vm.stopPrank();

        _deploy();

        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        assertFalse(report.marketSeeded[WETH_]);
        assertTrue(report.marketSeeded[WBTC_]);

        assertEq(IVaultV2Like(vault).owner(), OWNER);
    }

}

contract EthereumSentoraSparkPYUSDVaultPayloadLiveTest is EthereumSentoraSparkPYUSDVaultPayloadTestBase {

    // The live vault, deployed and configured by the Phoenix Labs deployer, for comparing configuration.
    address internal constant LIVE_VAULT   = 0x5c0896de1d85AeEb77731f16f2cAfB3133947316;
    address internal constant LIVE_ADAPTER = 0xD26d92b91DeD5944D78AFFC037ea21eB5b383429;

    function setUp() public override {
        // Ethereum block 26,539,700, 2026-12-02, after the live vault was handed to the Spark Proxy
        // (block 26,539,626) and before the December 17 spell: all four markets exist with seeds.
        vm.createSelectFork(getChain("mainnet").rpcUrl, 26_539_700);

        _deploy();
    }

    function test_matchesLiveVault() public view {
        _assertSameSettings(_vaultSettings(vault, adapter), _vaultSettings(LIVE_VAULT, LIVE_ADAPTER));

        IVaultV2Like live = IVaultV2Like(LIVE_VAULT);

        assertEq(live.forceDeallocatePenalty(LIVE_ADAPTER), FORCE_DEALLOCATE_PENALTY);
        assertEq(live.liquidityAdapter(),                   address(0));

        _assertSingleAdapterNoGates(LIVE_VAULT, LIVE_ADAPTER, ADAPTER_REGISTRY);

        assertTrue(live.isAllocator(ALLOCATOR_SENTORA_SAFE));
        assertTrue(live.isAllocator(ALLOCATOR_SENTORA_EOA));

        assertTrue(live.isSentinel(SENTINEL_SOTER_GOVOPS));
        assertTrue(live.isSentinel(SENTINEL_SOTER));
        assertTrue(live.isSentinel(SENTINEL_SENTORA));
        assertTrue(live.isSentinel(SENTINEL_SPARK));

        _assertNotAllocatorOrSentinel(LIVE_VAULT, OWNER);
        _assertNotAllocatorOrSentinel(LIVE_VAULT, CURATOR);

        _assertCaps(LIVE_VAULT, _adapterIdData(LIVE_ADAPTER), ADAPTER_ABSOLUTE_CAP);

        _assertMarketCaps(LIVE_VAULT, LIVE_ADAPTER, _market(WETH_),  50_000_000e6);
        _assertMarketCaps(LIVE_VAULT, LIVE_ADAPTER, _market(WBTC_),  50_000_000e6);
        _assertMarketCaps(LIVE_VAULT, LIVE_ADAPTER, _market(CBBTC_), 50_000_000e6);
        _assertMarketCaps(LIVE_VAULT, LIVE_ADAPTER, _market(WEETH_),  5_000_000e6);
    }

    // Deployed after the live vault, the payload seeds no market, uses only the vault seed and
    // refunds the rest.
    function test_reusesLiveMarkets() public view {
        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        for (uint256 i; i < 4; ++i) {
            assertEq(report.marketIds[i], _marketId(_market(i)));
            assertFalse(report.marketSeeded[i]);
        }

        for (uint256 i; i < fundingTokens.length; ++i) {
            assertEq(fundingUsed[i], fundingTokens[i] == ASSET ? VAULT_SEED_ASSETS : 0);
        }

        _assertVaultSeed(vault, VAULT_SEED_ASSETS);
    }

}
