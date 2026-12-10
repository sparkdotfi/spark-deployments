// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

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

        // WETH, WBTC and weETH are created and seeded by the payload; cbBTC already had supply.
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

        ( uint128 cbbtcSupply,,,,, ) = IMorphoLike(MORPHO).market(report.marketIds[CBBTC_]);

        assertGt(cbbtcSupply, MARKET_SEED_SUPPLY);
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

}

contract EthereumSentoraSparkPYUSDVaultPayloadEdgeCasesTest is EthereumSentoraSparkPYUSDVaultPayloadTestBase {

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
