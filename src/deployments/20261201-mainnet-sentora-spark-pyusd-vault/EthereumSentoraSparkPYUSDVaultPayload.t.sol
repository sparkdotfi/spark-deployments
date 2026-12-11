// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Vm } from "../../../lib/forge-std/src/Vm.sol";

import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";

import { IMorphoLike, MarketParams } from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC20TestLike, MorphoVaultV2PayloadTestBase } from "../../MorphoVaultV2TestBase.t.sol";

import {
    EthereumSentoraSparkPYUSDVaultConfig,
    EthereumSentoraSparkPYUSDVaultPayload
} from "./EthereumSentoraSparkPYUSDVaultPayload.sol";

abstract contract EthereumSentoraSparkPYUSDVaultPayloadTestBase is MorphoVaultV2PayloadTestBase, EthereumSentoraSparkPYUSDVaultConfig {

    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;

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

    function _deploy() internal {
        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        _deployFunded(type(EthereumSentoraSparkPYUSDVaultPayload).creationCode, tokens, amounts);

        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        vault   = report.vault;
        adapter = report.adapter;

        vm.label(vault,   "vault");
        vm.label(adapter, "adapter");
    }

    function _market(uint256 i) internal pure returns (MarketParams memory) {
        return _marketParams()[i];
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

        ( address[] memory tokens, ) = _seedFunding(0);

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
        _assertVaultSeed(vault, VAULT_SEED_MIN_ASSETS);

        assertEq(IVaultV2Like(vault).totalAssets(), VAULT_SEED_MIN_ASSETS);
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

    function test_revertsWhenVaultSeedMissing() public {
        address predicted = _nextCreateAddress();

        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        _fund(predicted, tokens, amounts);

        // One unit short: every market seed still succeeds, then the vault seed check fails.
        deal(ASSET, predicted, IERC20TestLike(ASSET).balanceOf(predicted) - 1);

        vm.expectRevert("MorphoVaultV2PayloadBase/vault-seed-not-funded");
        new EthereumSentoraSparkPYUSDVaultPayload();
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

    // Deployed after the live vault, the payload seeds no market and needs only the vault seed.
    function test_reusesLiveMarkets() public view {
        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        for (uint256 i; i < 4; ++i) {
            assertEq(report.marketIds[i], _marketId(_market(i)));
            assertFalse(report.marketSeeded[i]);
        }

        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(0);

        for (uint256 i; i < tokens.length; ++i) {
            assertEq(amounts[i], tokens[i] == ASSET ? VAULT_SEED_MIN_ASSETS : 0);
        }

        _assertVaultSeed(vault, VAULT_SEED_MIN_ASSETS);
    }

}
