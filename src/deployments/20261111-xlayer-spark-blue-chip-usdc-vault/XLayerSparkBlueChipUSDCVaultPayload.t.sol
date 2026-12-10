// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import {
    IMorphoChainlinkOracleV2FactoryLike,
    IMorphoLike,
    IMorphoOracleLike,
    MarketParams
} from "../../interfaces/IMorphoLike.sol";

import {
    IAdapterRegistryLike,
    IMorphoMarketV1AdapterV2FactoryLike,
    IMorphoMarketV1AdapterV2Like,
    IVaultV2FactoryLike,
    IVaultV2Like
} from "../../interfaces/IMorphoVaultV2Like.sol";

import { IERC4626MinimalLike } from "../../MorphoVaultV2PayloadBase.sol";

import { DeploymentTestBase } from "../../TestBase.t.sol";

import {
    XLayerSparkBlueChipUSDCVaultConfig,
    XLayerSparkBlueChipUSDCVaultPayload
} from "./XLayerSparkBlueChipUSDCVaultPayload.sol";

interface IERC20Like {

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

}

abstract contract XLayerSparkBlueChipUSDCVaultPayloadTestBase is DeploymentTestBase, XLayerSparkBlueChipUSDCVaultConfig {

    uint256 internal constant TX_GAS_CAP            = 1 << 24;  // EIP-7825
    uint256 internal constant MAX_INITCODE          = 49_152;   // EIP-3860
    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;

    // USDC has 6 decimals, so the vault has 1e12 virtual shares per asset unit.
    uint256 internal constant SHARES_PER_ASSET = 1e12;

    // The live vault, for comparing configuration.
    address internal constant LIVE_VAULT   = 0xDb6C283f8026a2D1D69b90464011baFB0A1090F4;
    address internal constant LIVE_ADAPTER = 0x85FF182e263c1EbeE4dbd7FF021484fdf69fEAa1;

    uint256 internal constant SPUSDC = 0;
    uint256 internal constant XBTC_  = 1;
    uint256 internal constant SPUSDG_ = 2;

    address internal vault;
    address internal adapter;

    MarketParams[] internal marketParamsList;

    uint256 internal deploymentGas;

    function setUp() public virtual {
        vm.createSelectFork("https://rpc.xlayer.tech", _getBlock());

        MarketParams[] memory marketParams = _marketParams();

        for (uint256 i; i < marketParams.length; ++i) {
            marketParamsList.push(marketParams[i]);
        }

        vm.label(MORPHO,           "morpho");
        vm.label(VAULT_FACTORY,    "vaultFactory");
        vm.label(ADAPTER_FACTORY,  "adapterFactory");
        vm.label(ADAPTER_REGISTRY, "adapterRegistry");
        vm.label(ORACLE_FACTORY,   "oracleFactory");
        vm.label(ASSET,            "usdc");
        vm.label(SPUSDG,           "spUSDG");
        vm.label(OWNER,            "sparkExecutor");
        vm.label(CURATOR,          "curator");
    }

    // X Layer block 77,734,800, 2026-12-05, just before the spUSDG market seeder was deployed
    // (block 77,734,856): spUSDG exists; the spUSDC and xBTC markets exist with supply; the spUSDG
    // oracle and market do not exist yet.
    function _getBlock() internal pure returns (uint256) {
        return 77_734_800;
    }

    /**********************************************************************************************/
    /*** Helper Functions                                                                       ***/
    /**********************************************************************************************/

    function _predictedPayload() internal view returns (address) {
        return vm.computeCreateAddress(address(this), vm.getNonce(address(this)));
    }

    // Funds the payload's address as Deploy.s.sol does.
    function _fundPayload(address predicted) internal {
        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        for (uint256 i; i < tokens.length; ++i) {
            if (amounts[i] == 0) continue;

            deal(tokens[i], predicted, IERC20Like(tokens[i]).balanceOf(predicted) + amounts[i]);
        }
    }

    function _deploy() internal {
        address predicted = _predictedPayload();

        _fundPayload(predicted);

        uint256 gasBefore = gasleft();

        deploymentPayload = address(new XLayerSparkBlueChipUSDCVaultPayload());

        deploymentGas = gasBefore - gasleft();

        assertEq(deploymentPayload, predicted);

        XLayerSparkBlueChipUSDCVaultPayload.Report memory report =
            XLayerSparkBlueChipUSDCVaultPayload(deploymentPayload).report();

        vault   = report.vault;
        adapter = report.adapter;

        vm.label(deploymentPayload, "deploymentPayload");
        vm.label(vault,             "vault");
        vm.label(adapter,           "adapter");
    }

    function _marketIdHash(uint256 i) internal view returns (bytes32) {
        return keccak256(_marketIdData(adapter, marketParamsList[i]));
    }

}

contract XLayerSparkBlueChipUSDCVaultPayloadTest is XLayerSparkBlueChipUSDCVaultPayloadTestBase {

    function setUp() public override {
        super.setUp();

        _deploy();
    }

    /**********************************************************************************************/
    /*** Limits                                                                                 ***/
    /**********************************************************************************************/

    function test_fitsTransactionLimits() public view {
        uint256 initcodeSize = type(XLayerSparkBlueChipUSDCVaultPayload).creationCode.length;

        assertLe(initcodeSize, MAX_INITCODE, "initcode over EIP-3860 limit");

        uint256 txGas = deploymentGas + 21_000 + 16 * initcodeSize + 2 * ((initcodeSize + 31) / 32);

        assertLt(txGas, TX_GAS_CAP, "deployment over EIP-7825 per-transaction gas cap");
    }

    /**********************************************************************************************/
    /*** Deployment                                                                             ***/
    /**********************************************************************************************/

    function test_deployedContracts() public view {
        address[] memory deployed = new address[](3);

        deployed[0] = deploymentPayload;
        deployed[1] = vault;
        deployed[2] = adapter;

        _assertDeployedContracts(deployed);

        assertTrue(IVaultV2FactoryLike(VAULT_FACTORY).isVaultV2(vault));
        assertTrue(IMorphoMarketV1AdapterV2FactoryLike(ADAPTER_FACTORY).isMorphoMarketV1AdapterV2(adapter));

        assertEq(IVaultV2FactoryLike(VAULT_FACTORY).vaultV2(deploymentPayload, ASSET, VAULT_SALT), vault);

        assertEq(IMorphoMarketV1AdapterV2Like(adapter).parentVault(),      vault);
        assertEq(IMorphoMarketV1AdapterV2Like(adapter).morpho(),           MORPHO);
        assertEq(IMorphoMarketV1AdapterV2Like(adapter).adaptiveCurveIrm(), IRM);
    }

    /**********************************************************************************************/
    /*** Oracles and markets                                                                    ***/
    /**********************************************************************************************/

    function test_spUSDGOracleCreatedAtExpectedAddress() public view {
        assertGt(ORACLE_SPUSDG.code.length, 0);

        // 1 spUSDG is priced at its redemption value in USDG, read 1:1 as USDC.
        uint256 expectedPrice = 1e18 * IERC4626MinimalLike(SPUSDG).convertToAssets(1e18);

        assertEq(IMorphoOracleLike(ORACLE_SPUSDG).price(), expectedPrice);
    }

    function test_markets() public view {
        XLayerSparkBlueChipUSDCVaultPayload.Report memory report =
            XLayerSparkBlueChipUSDCVaultPayload(deploymentPayload).report();

        assertEq(report.marketIds.length, 3);

        // The market ids the live deployments recorded.
        assertEq(report.marketIds[SPUSDC],  0xcae5fa2ca2120afae0d7c509932289b2f7cee74d5f5ff038e5774a2fe23d2727);
        assertEq(report.marketIds[XBTC_],   0xe84aeeff81816c52935ccd94da8b4c9b517fda33862d41e39a8180ee21f68cf8);
        assertEq(report.marketIds[SPUSDG_], 0x723cf10b2c942b1ec28a15d7d706c0caf4edb3a8e7f6d3e85c5ec99ce13ba7f9);

        // spUSDC and xBTC were seeded on 2026-11-11; spUSDG is created and seeded by the payload.
        assertFalse(report.marketSeeded[SPUSDC]);
        assertFalse(report.marketSeeded[XBTC_]);
        assertTrue(report.marketSeeded[SPUSDG_]);

        for (uint256 i; i < marketParamsList.length; ++i) {
            ( uint128 totalSupplyAssets,,,, uint128 lastUpdate, ) = IMorphoLike(MORPHO).market(report.marketIds[i]);

            assertGt(lastUpdate,        0, "market not created");
            assertGt(totalSupplyAssets, 0, "market has no supply");
        }

        bytes32 spUSDGMarket = report.marketIds[SPUSDG_];

        ( uint128 supplied,, uint128 borrowed,,, ) = IMorphoLike(MORPHO).market(spUSDGMarket);

        assertEq(supplied, MARKET_SEED_SUPPLY);
        assertEq(borrowed, MARKET_SEED_BORROW);

        ( uint256 deadSupplyShares,, )                 = IMorphoLike(MORPHO).position(spUSDGMarket, DEAD);
        ( , uint128 borrowShares, uint128 collateral ) = IMorphoLike(MORPHO).position(spUSDGMarket, deploymentPayload);

        assertGt(deadSupplyShares, 0);
        assertGt(borrowShares,     0);
        assertGe(collateral,       _collateralFor(ORACLE_SPUSDG, MARKET_SEED_COLLATERAL_VALUE));
    }

    /**********************************************************************************************/
    /*** Roles                                                                                  ***/
    /**********************************************************************************************/

    function test_roles() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.owner(),   OWNER);
        assertEq(vault_.curator(), CURATOR);

        assertTrue(vault_.isAllocator(ALLOCATOR_RELAYER));
        assertTrue(vault_.isAllocator(ALLOCATOR_PAU));

        assertTrue(vault_.isSentinel(SENTINEL_SOTER));
        assertTrue(vault_.isSentinel(SENTINEL_SPARK));
    }

    function test_payloadKeepsNoRoleOrFunds() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertNotEq(vault_.owner(),   deploymentPayload);
        assertNotEq(vault_.curator(), deploymentPayload);

        assertFalse(vault_.isAllocator(deploymentPayload));
        assertFalse(vault_.isSentinel(deploymentPayload));

        assertEq(IERC20Like(ASSET).balanceOf(deploymentPayload),       0);
        assertEq(IERC20Like(XLayer.USDG).balanceOf(deploymentPayload), 0);
        assertEq(IERC20Like(SPUSDG).balanceOf(deploymentPayload),      0);
        assertEq(IERC20Like(XBTC).balanceOf(deploymentPayload),        0);
    }

    /**********************************************************************************************/
    /*** Configuration                                                                          ***/
    /**********************************************************************************************/

    function test_configuration() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.asset(),  ASSET);
        assertEq(vault_.name(),   VAULT_NAME);
        assertEq(vault_.symbol(), VAULT_SYMBOL);

        assertEq(vault_.performanceFee(),                PERFORMANCE_FEE);
        assertEq(vault_.performanceFeeRecipient(),       PERFORMANCE_FEE_RECIPIENT);
        assertEq(vault_.managementFee(),                 MANAGEMENT_FEE);
        assertEq(vault_.managementFeeRecipient(),        MANAGEMENT_FEE_RECIPIENT);
        assertEq(vault_.forceDeallocatePenalty(adapter), FORCE_DEALLOCATE_PENALTY);

        assertEq(vault_.adapterRegistry(), ADAPTER_REGISTRY);
        assertTrue(IAdapterRegistryLike(ADAPTER_REGISTRY).isInRegistry(adapter));

        assertEq(vault_.adaptersLength(), 1);
        assertEq(vault_.adapters(0),      adapter);

        assertEq(vault_.maxRate(),          MAX_RATE);
        assertEq(vault_.liquidityAdapter(), address(0));

        assertEq(vault_.receiveSharesGate(), address(0));
        assertEq(vault_.sendSharesGate(),    address(0));
        assertEq(vault_.receiveAssetsGate(), address(0));
        assertEq(vault_.sendAssetsGate(),    address(0));

        assertEq(IMorphoMarketV1AdapterV2Like(adapter).skimRecipient(), address(0));
    }

    function test_caps() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.absoluteCap(keccak256(_adapterIdData(adapter))), ADAPTER_ABSOLUTE_CAP);
        assertEq(vault_.relativeCap(keccak256(_adapterIdData(adapter))), WAD);

        Market[] memory markets = _markets();

        for (uint256 i; i < markets.length; ++i) {
            bytes32 collateralId = keccak256(_collateralIdData(markets[i].collateralToken));

            assertEq(vault_.absoluteCap(collateralId),     markets[i].cap);
            assertEq(vault_.relativeCap(collateralId),     WAD);
            assertEq(vault_.absoluteCap(_marketIdHash(i)), markets[i].cap);
            assertEq(vault_.relativeCap(_marketIdHash(i)), WAD);
        }

        assertEq(markets[SPUSDC].cap,  100_000_000e6);
        assertEq(markets[XBTC_].cap,    10_000_000e6);
        assertEq(markets[SPUSDG_].cap, 100_000_000e6);
    }

    function test_timelocksAndAbdications() public view {
        IVaultV2Like                 vault_   = IVaultV2Like(vault);
        IMorphoMarketV1AdapterV2Like adapter_ = IMorphoMarketV1AdapterV2Like(adapter);

        assertEq(vault_.timelock(IVaultV2Like.addAdapter.selector),          TIMELOCK_LONG);
        assertEq(vault_.timelock(IVaultV2Like.removeAdapter.selector),       TIMELOCK_LONG);
        assertEq(vault_.timelock(IVaultV2Like.increaseAbsoluteCap.selector), TIMELOCK_LONG);
        assertEq(vault_.timelock(IVaultV2Like.increaseRelativeCap.selector), TIMELOCK_LONG);
        assertEq(vault_.timelock(IVaultV2Like.setSendAssetsGate.selector),   TIMELOCK_LONG);
        assertEq(vault_.timelock(IVaultV2Like.abdicate.selector),            TIMELOCK_LONG);
        assertEq(vault_.timelock(IVaultV2Like.increaseTimelock.selector),    TIMELOCK_LONG);

        assertEq(vault_.timelock(IVaultV2Like.setPerformanceFee.selector),          TIMELOCK_SHORT);
        assertEq(vault_.timelock(IVaultV2Like.setManagementFee.selector),           TIMELOCK_SHORT);
        assertEq(vault_.timelock(IVaultV2Like.setPerformanceFeeRecipient.selector), TIMELOCK_SHORT);
        assertEq(vault_.timelock(IVaultV2Like.setManagementFeeRecipient.selector),  TIMELOCK_SHORT);

        assertEq(vault_.timelock(IVaultV2Like.setIsAllocator.selector),            0);
        assertEq(vault_.timelock(IVaultV2Like.setForceDeallocatePenalty.selector), 0);

        assertTrue(vault_.abdicated(IVaultV2Like.setAdapterRegistry.selector));
        assertTrue(vault_.abdicated(IVaultV2Like.setReceiveSharesGate.selector));
        assertTrue(vault_.abdicated(IVaultV2Like.setSendSharesGate.selector));
        assertTrue(vault_.abdicated(IVaultV2Like.setReceiveAssetsGate.selector));
        assertFalse(vault_.abdicated(IVaultV2Like.setSendAssetsGate.selector));

        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.burnShares.selector),       TIMELOCK_SHORT);
        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.setSkimRecipient.selector), TIMELOCK_SHORT);
        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.abdicate.selector),         TIMELOCK_LONG);
        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.increaseTimelock.selector), TIMELOCK_LONG);
    }

    function test_vaultSeed() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.balanceOf(DEAD), VAULT_SEED_MIN_ASSETS * SHARES_PER_ASSET);
        assertEq(vault_.totalSupply(),   VAULT_SEED_MIN_ASSETS * SHARES_PER_ASSET);
        assertEq(vault_.totalAssets(),   VAULT_SEED_MIN_ASSETS);
    }

    // Every governance setting matches the live vault as of the fork block, apart from the caps and
    // allocator the live vault received later (GOV-385, GOV-392), which the payload sets up front.
    function test_matchesLiveVault() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);
        IVaultV2Like live   = IVaultV2Like(LIVE_VAULT);

        assertEq(vault_.name(),                    live.name());
        assertEq(vault_.symbol(),                  live.symbol());
        assertEq(vault_.owner(),                   live.owner());
        assertEq(vault_.curator(),                 live.curator());
        assertEq(vault_.performanceFee(),          live.performanceFee());
        assertEq(vault_.performanceFeeRecipient(), live.performanceFeeRecipient());
        assertEq(vault_.managementFee(),           live.managementFee());
        assertEq(vault_.managementFeeRecipient(),  live.managementFeeRecipient());
        assertEq(vault_.adapterRegistry(),         live.adapterRegistry());
        assertEq(vault_.maxRate(),                 live.maxRate());

        assertEq(vault_.isAllocator(ALLOCATOR_RELAYER), live.isAllocator(ALLOCATOR_RELAYER));
        assertEq(vault_.isSentinel(SENTINEL_SOTER),     live.isSentinel(SENTINEL_SOTER));
        assertEq(vault_.isSentinel(SENTINEL_SPARK),     live.isSentinel(SENTINEL_SPARK));

        bytes4[13] memory selectors = [
            IVaultV2Like.addAdapter.selector,
            IVaultV2Like.removeAdapter.selector,
            IVaultV2Like.increaseAbsoluteCap.selector,
            IVaultV2Like.increaseRelativeCap.selector,
            IVaultV2Like.setSendAssetsGate.selector,
            IVaultV2Like.abdicate.selector,
            IVaultV2Like.increaseTimelock.selector,
            IVaultV2Like.setPerformanceFee.selector,
            IVaultV2Like.setManagementFee.selector,
            IVaultV2Like.setPerformanceFeeRecipient.selector,
            IVaultV2Like.setManagementFeeRecipient.selector,
            IVaultV2Like.setIsAllocator.selector,
            IVaultV2Like.setForceDeallocatePenalty.selector
        ];

        for (uint256 i; i < selectors.length; ++i) {
            assertEq(vault_.timelock(selectors[i]),  live.timelock(selectors[i]));
            assertEq(vault_.abdicated(selectors[i]), live.abdicated(selectors[i]));
        }

        bytes4[4] memory abdicatedSelectors = [
            IVaultV2Like.setAdapterRegistry.selector,
            IVaultV2Like.setReceiveSharesGate.selector,
            IVaultV2Like.setSendSharesGate.selector,
            IVaultV2Like.setReceiveAssetsGate.selector
        ];

        for (uint256 i; i < abdicatedSelectors.length; ++i) {
            assertEq(vault_.abdicated(abdicatedSelectors[i]), live.abdicated(abdicatedSelectors[i]));
        }

        // The spUSDC and xBTC caps; the adapter's own cap id differs, so compare its values.
        for (uint256 i; i < 2; ++i) {
            bytes32 collateralId = keccak256(_collateralIdData(marketParamsList[i].collateralToken));
            bytes32 liveMarketId = keccak256(_marketIdData(LIVE_ADAPTER, marketParamsList[i]));

            assertEq(vault_.absoluteCap(collateralId),     live.absoluteCap(collateralId));
            assertEq(vault_.relativeCap(collateralId),     live.relativeCap(collateralId));
            assertEq(vault_.absoluteCap(_marketIdHash(i)), live.absoluteCap(liveMarketId));
            assertEq(vault_.relativeCap(_marketIdHash(i)), live.relativeCap(liveMarketId));
        }

        assertEq(vault_.absoluteCap(keccak256(_adapterIdData(adapter))), live.absoluteCap(keccak256(_adapterIdData(LIVE_ADAPTER))));

        IMorphoMarketV1AdapterV2Like adapter_     = IMorphoMarketV1AdapterV2Like(adapter);
        IMorphoMarketV1AdapterV2Like liveAdapter_ = IMorphoMarketV1AdapterV2Like(LIVE_ADAPTER);

        bytes4[4] memory adapterSelectors = [
            IMorphoMarketV1AdapterV2Like.burnShares.selector,
            IMorphoMarketV1AdapterV2Like.setSkimRecipient.selector,
            IMorphoMarketV1AdapterV2Like.abdicate.selector,
            IMorphoMarketV1AdapterV2Like.increaseTimelock.selector
        ];

        for (uint256 i; i < adapterSelectors.length; ++i) {
            assertEq(adapter_.timelock(adapterSelectors[i]), liveAdapter_.timelock(adapterSelectors[i]));
        }
    }

    /**********************************************************************************************/
    /*** Behaviour after handover                                                               ***/
    /**********************************************************************************************/

    function test_curatorChangesWaitForTimelock() public {
        bytes memory idData = _marketIdData(adapter, marketParamsList[XBTC_]);

        vm.prank(CURATOR);
        IVaultV2Like(vault).submit(abi.encodeCall(IVaultV2Like.increaseAbsoluteCap, (idData, 20_000_000e6)));

        vm.expectRevert();
        IVaultV2Like(vault).increaseAbsoluteCap(idData, 20_000_000e6);

        skip(TIMELOCK_LONG);

        IVaultV2Like(vault).increaseAbsoluteCap(idData, 20_000_000e6);

        assertEq(IVaultV2Like(vault).absoluteCap(_marketIdHash(XBTC_)), 20_000_000e6);
    }

    function test_sparkSentinelCanRevokeAndDecreaseCaps() public {
        bytes memory data = abi.encodeCall(IVaultV2Like.addAdapter, (makeAddr("adapter2")));

        vm.prank(CURATOR);
        IVaultV2Like(vault).submit(data);

        vm.prank(SENTINEL_SPARK);
        IVaultV2Like(vault).revoke(data);

        assertEq(IVaultV2Like(vault).executableAt(data), 0);

        vm.prank(SENTINEL_SPARK);
        IVaultV2Like(vault).decreaseAbsoluteCap(_marketIdData(adapter, marketParamsList[SPUSDG_]), 0);

        assertEq(IVaultV2Like(vault).absoluteCap(_marketIdHash(SPUSDG_)), 0);
    }

    function test_payloadCannotActAfterHandover() public {
        vm.startPrank(deploymentPayload);

        vm.expectRevert();
        IVaultV2Like(vault).setOwner(deploymentPayload);

        vm.expectRevert();
        IVaultV2Like(vault).submit(abi.encodeCall(IVaultV2Like.setIsAllocator, (deploymentPayload, true)));

        vm.expectRevert();
        IVaultV2Like(vault).setMaxRate(0);

        vm.stopPrank();
    }

    // The spUSDC PAU allocates through its Administered Agent, as on the live vault.
    function test_pauAgentAndRelayerCanAllocate() public {
        uint256 amount = 20_000_000e6;

        deal(ASSET, user, amount);

        vm.startPrank(user);
        IERC20Like(ASSET).approve(vault, amount);
        IVaultV2Like(vault).deposit(amount, user);
        vm.stopPrank();

        bytes memory xbtcData = abi.encode(marketParamsList[XBTC_]);

        vm.prank(ALLOCATOR_RELAYER);
        vm.expectRevert();
        IVaultV2Like(vault).allocate(adapter, xbtcData, 10_000_000e6 + 1);

        vm.prank(ALLOCATOR_RELAYER);
        IVaultV2Like(vault).allocate(adapter, xbtcData, 5_000_000e6);

        vm.prank(ALLOCATOR_PAU);
        IVaultV2Like(vault).allocate(adapter, abi.encode(marketParamsList[SPUSDG_]), 5_000_000e6);

        assertEq(IVaultV2Like(vault).allocation(_marketIdHash(XBTC_)),   5_000_000e6);
        assertEq(IVaultV2Like(vault).allocation(_marketIdHash(SPUSDG_)), 5_000_000e6);

        vm.prank(user);
        IVaultV2Like(vault).withdraw(amount - 10_000_000e6, user, user);

        assertEq(IERC20Like(ASSET).balanceOf(user), amount - 10_000_000e6);
    }

}

contract XLayerSparkBlueChipUSDCVaultPayloadEdgeCasesTest is XLayerSparkBlueChipUSDCVaultPayloadTestBase {

    // Without the seeds at its address the whole deployment reverts, including the oracle creation.
    function test_revertsWhenNotFunded() public {
        vm.expectRevert();
        new XLayerSparkBlueChipUSDCVaultPayload();

        assertEq(ORACLE_SPUSDG.code.length, 0, "oracle created by a reverted deployment");
    }

    function test_revertsWhenVaultSeedMissing() public {
        address predicted = _predictedPayload();

        _fundPayload(predicted);

        // One unit short: the market seed still succeeds, then the vault seed check fails.
        deal(ASSET, predicted, IERC20Like(ASSET).balanceOf(predicted) - 1);

        vm.expectRevert("XLayerSparkBlueChipUSDCVaultPayload/vault-seed-not-funded");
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

