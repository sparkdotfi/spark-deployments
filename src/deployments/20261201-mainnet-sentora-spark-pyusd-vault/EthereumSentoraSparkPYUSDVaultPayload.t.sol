// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMorphoLike, MarketParams } from "../../interfaces/IMorphoLike.sol";

import {
    IAdapterRegistryLike,
    IMorphoMarketV1AdapterV2FactoryLike,
    IMorphoMarketV1AdapterV2Like,
    IVaultV2FactoryLike,
    IVaultV2Like
} from "../../interfaces/IMorphoVaultV2Like.sol";

import { DeploymentTestBase } from "../../TestBase.t.sol";

import {
    EthereumSentoraSparkPYUSDVaultConfig,
    EthereumSentoraSparkPYUSDVaultPayload
} from "./EthereumSentoraSparkPYUSDVaultPayload.sol";

interface IERC20Like {

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

}

abstract contract EthereumSentoraSparkPYUSDVaultPayloadTestBase is DeploymentTestBase, EthereumSentoraSparkPYUSDVaultConfig {

    uint256 internal constant TX_GAS_CAP      = 1 << 24;  // EIP-7825
    uint256 internal constant MAX_INITCODE    = 49_152;   // EIP-3860
    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;

    // PYUSD has 6 decimals, so the vault has 1e12 virtual shares per asset unit.
    uint256 internal constant SHARES_PER_ASSET = 1e12;

    address internal vault;
    address internal adapter;

    MarketParams[] internal marketParamsList;

    uint256 internal deploymentGas;

    function setUp() public virtual {
        vm.createSelectFork(getChain("mainnet").rpcUrl, _getBlock());

        MarketParams[] memory marketParams = _marketParams();

        for (uint256 i; i < marketParams.length; ++i) {
            marketParamsList.push(marketParams[i]);
        }

        vm.label(MORPHO,           "morpho");
        vm.label(VAULT_FACTORY,    "vaultFactory");
        vm.label(ADAPTER_FACTORY,  "adapterFactory");
        vm.label(ADAPTER_REGISTRY, "adapterRegistry");
        vm.label(ASSET,            "pyusd");
        vm.label(OWNER,            "sparkProxy");
        vm.label(CURATOR,          "curator");
    }

    // Ethereum block 26,539,400, 2026-12-01, before the live PYUSD vault deployment: the WETH, WBTC
    // and weETH markets do not exist yet; the cbBTC market exists with supply.
    function _getBlock() internal pure returns (uint256) {
        return 26_539_400;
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

        deploymentPayload = address(new EthereumSentoraSparkPYUSDVaultPayload());

        deploymentGas = gasBefore - gasleft();

        assertEq(deploymentPayload, predicted);

        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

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

contract EthereumSentoraSparkPYUSDVaultPayloadTest is EthereumSentoraSparkPYUSDVaultPayloadTestBase {

    function setUp() public override {
        super.setUp();

        _deploy();
    }

    /**********************************************************************************************/
    /*** Limits                                                                                 ***/
    /**********************************************************************************************/

    function test_fitsTransactionLimits() public view {
        uint256 initcodeSize = type(EthereumSentoraSparkPYUSDVaultPayload).creationCode.length;

        assertLe(initcodeSize, MAX_INITCODE, "initcode over EIP-3860 limit");

        // Execution gas plus the intrinsic cost: 21,000, 16 gas per initcode byte (upper bound) and
        // the EIP-3860 initcode word cost.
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

        assertEq(IMorphoMarketV1AdapterV2Like(adapter).parentVault(),      vault);
        assertEq(IMorphoMarketV1AdapterV2Like(adapter).morpho(),           MORPHO);
        assertEq(IMorphoMarketV1AdapterV2Like(adapter).adaptiveCurveIrm(), IRM);

        // The vault address depends only on the payload address, the asset and the salt.
        assertEq(IVaultV2FactoryLike(VAULT_FACTORY).vaultV2(deploymentPayload, ASSET, VAULT_SALT), vault);
    }

    /**********************************************************************************************/
    /*** Markets                                                                                ***/
    /**********************************************************************************************/

    function test_markets() public view {
        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        assertEq(report.marketIds.length, 4);

        // WETH, WBTC and weETH are created and seeded by the payload; cbBTC already had supply.
        bool[4] memory expectedSeeded = [true, true, false, true];

        for (uint256 i; i < marketParamsList.length; ++i) {
            bytes32 id = _marketId(marketParamsList[i]);

            assertEq(report.marketIds[i],    id);
            assertEq(report.marketSeeded[i], expectedSeeded[i]);

            ( uint128 totalSupplyAssets,, uint128 totalBorrowAssets,, uint128 lastUpdate, ) = IMorphoLike(MORPHO).market(id);

            assertGt(lastUpdate,        0, "market not created");
            assertGt(totalSupplyAssets, 0, "market has no supply");

            if (!expectedSeeded[i]) continue;

            assertEq(totalSupplyAssets, MARKET_SEED_SUPPLY);
            assertEq(totalBorrowAssets, MARKET_SEED_BORROW);

            ( uint256 deadSupplyShares,, )              = IMorphoLike(MORPHO).position(id, DEAD);
            ( , uint128 borrowShares, uint128 collateral ) = IMorphoLike(MORPHO).position(id, deploymentPayload);

            assertGt(deadSupplyShares, 0);
            assertGt(borrowShares,     0);
            assertGe(collateral,       _collateralFor(marketParamsList[i].oracle, MARKET_SEED_COLLATERAL_VALUE));
        }
    }

    /**********************************************************************************************/
    /*** Roles                                                                                  ***/
    /**********************************************************************************************/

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
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertNotEq(vault_.owner(),   deploymentPayload);
        assertNotEq(vault_.curator(), deploymentPayload);

        assertFalse(vault_.isAllocator(deploymentPayload));
        assertFalse(vault_.isSentinel(deploymentPayload));

        // No PYUSD or seed collateral left behind; the seed borrows went into the vault seed.
        ( address[] memory tokens, ) = _seedFunding(0);

        for (uint256 i; i < tokens.length; ++i) {
            assertEq(IERC20Like(tokens[i]).balanceOf(deploymentPayload), 0);
        }
    }

    /**********************************************************************************************/
    /*** Configuration                                                                          ***/
    /**********************************************************************************************/

    function test_configuration() public view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.asset(),  ASSET);
        assertEq(vault_.name(),   VAULT_NAME);
        assertEq(vault_.symbol(), VAULT_SYMBOL);

        assertEq(vault_.performanceFee(),            PERFORMANCE_FEE);
        assertEq(vault_.performanceFeeRecipient(),   PERFORMANCE_FEE_RECIPIENT);
        assertEq(vault_.managementFee(),             MANAGEMENT_FEE);
        assertEq(vault_.managementFeeRecipient(),    MANAGEMENT_FEE_RECIPIENT);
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

        assertEq(vault_.balanceOf(DEAD),  VAULT_SEED_MIN_ASSETS * SHARES_PER_ASSET);
        assertEq(vault_.totalSupply(),    VAULT_SEED_MIN_ASSETS * SHARES_PER_ASSET);
        assertEq(vault_.totalAssets(),    VAULT_SEED_MIN_ASSETS);
    }

    /**********************************************************************************************/
    /*** Behaviour after handover                                                               ***/
    /**********************************************************************************************/

    function test_curatorChangesWaitForTimelock() public {
        bytes memory data = abi.encodeCall(
            IVaultV2Like.increaseAbsoluteCap,
            (_marketIdData(adapter, marketParamsList[0]), 60_000_000e6)
        );

        vm.prank(CURATOR);
        IVaultV2Like(vault).submit(data);

        vm.expectRevert();
        IVaultV2Like(vault).increaseAbsoluteCap(_marketIdData(adapter, marketParamsList[0]), 60_000_000e6);

        skip(TIMELOCK_LONG);

        IVaultV2Like(vault).increaseAbsoluteCap(_marketIdData(adapter, marketParamsList[0]), 60_000_000e6);

        assertEq(IVaultV2Like(vault).absoluteCap(_marketIdHash(0)), 60_000_000e6);
    }

    function test_sparkSentinelCanRevokeAndDecreaseCaps() public {
        bytes memory data = abi.encodeCall(IVaultV2Like.addAdapter, (makeAddr("adapter2")));

        vm.prank(CURATOR);
        IVaultV2Like(vault).submit(data);

        vm.prank(SENTINEL_SPARK);
        IVaultV2Like(vault).revoke(data);

        assertEq(IVaultV2Like(vault).executableAt(data), 0);

        vm.prank(SENTINEL_SPARK);
        IVaultV2Like(vault).decreaseAbsoluteCap(_marketIdData(adapter, marketParamsList[0]), 0);

        assertEq(IVaultV2Like(vault).absoluteCap(_marketIdHash(0)), 0);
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

    function test_depositAllocateAndWithdraw() public {
        uint256 amount = 10_000_000e6;

        deal(ASSET, user, amount);

        vm.startPrank(user);
        IERC20Like(ASSET).approve(vault, amount);
        IVaultV2Like(vault).deposit(amount, user);
        vm.stopPrank();

        // weETH is capped at 5M
        bytes memory weethData = abi.encode(marketParamsList[3]);

        vm.prank(ALLOCATOR_SENTORA_EOA);
        vm.expectRevert();
        IVaultV2Like(vault).allocate(adapter, weethData, 5_000_000e6 + 1);

        vm.prank(ALLOCATOR_SENTORA_EOA);
        IVaultV2Like(vault).allocate(adapter, weethData, 5_000_000e6);

        assertEq(IVaultV2Like(vault).allocation(_marketIdHash(3)), 5_000_000e6);

        // The rest stays idle and can be withdrawn.
        vm.prank(user);
        IVaultV2Like(vault).withdraw(amount - 5_000_000e6, user, user);

        assertEq(IERC20Like(ASSET).balanceOf(user), amount - 5_000_000e6);
    }

}

contract EthereumSentoraSparkPYUSDVaultPayloadEdgeCasesTest is EthereumSentoraSparkPYUSDVaultPayloadTestBase {

    // Without the seeds at its address the whole deployment reverts: no market, vault or role is left behind.
    function test_revertsWhenNotFunded() public {
        vm.expectRevert();
        new EthereumSentoraSparkPYUSDVaultPayload();

        ( ,,,, uint128 lastUpdate, ) = IMorphoLike(MORPHO).market(_marketId(marketParamsList[0]));

        assertEq(lastUpdate, 0, "market created by a reverted deployment");
    }

    function test_revertsWhenVaultSeedMissing() public {
        address predicted = _predictedPayload();

        _fundPayload(predicted);

        // One unit short: every market seed still succeeds, then the vault seed check fails.
        deal(ASSET, predicted, IERC20Like(ASSET).balanceOf(predicted) - 1);

        vm.expectRevert("EthereumSentoraSparkPYUSDVaultPayload/vault-seed-not-funded");
        new EthereumSentoraSparkPYUSDVaultPayload();
    }

    // Anyone can create and seed a market before the payload lands; the payload then uses it as it is.
    function test_marketCreatedAndSeededBeforehand() public {
        MarketParams memory weth = marketParamsList[0];

        address frontrunner = makeAddr("frontrunner");

        deal(ASSET, frontrunner, 1e6);

        vm.startPrank(frontrunner);
        IMorphoLike(MORPHO).createMarket(weth);
        IERC20Like(ASSET).approve(MORPHO, 1e6);
        IMorphoLike(MORPHO).supply(weth, 1e6, 0, frontrunner, "");
        vm.stopPrank();

        _deploy();

        EthereumSentoraSparkPYUSDVaultPayload.Report memory report =
            EthereumSentoraSparkPYUSDVaultPayload(deploymentPayload).report();

        assertFalse(report.marketSeeded[0]);
        assertTrue(report.marketSeeded[1]);

        assertEq(IVaultV2Like(vault).owner(), OWNER);
    }

}
