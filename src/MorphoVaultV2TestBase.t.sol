// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMorphoLike, MarketParams } from "./interfaces/IMorphoLike.sol";

import {
    IAdapterRegistryLike,
    IMorphoMarketV1AdapterV2FactoryLike,
    IMorphoMarketV1AdapterV2Like,
    IVaultV2FactoryLike,
    IVaultV2Like
} from "./interfaces/IMorphoVaultV2Like.sol";

import { MorphoVaultV2PayloadBase } from "./MorphoVaultV2PayloadBase.sol";

import { DeploymentTestBase } from "./TestBase.t.sol";

import { Vm } from "../lib/forge-std/src/Vm.sol";

interface IERC20TestLike {

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

    function decimals() external view returns (uint8);

}

// The Spark Liquidity Layer controller (MainnetController or ForeignController) and its rate limits.
interface IALMControllerLike {

    function LIMIT_4626_DEPOSIT() external view returns (bytes32);

    function LIMIT_4626_WITHDRAW() external view returns (bytes32);

    function RELAYER() external view returns (bytes32);

    function grantRole(bytes32 role, address account) external;

    function maxExchangeRates(address token) external view returns (uint256);

    function setMaxExchangeRate(address token, uint256 shares, uint256 maxExpectedAssets) external;

    function depositERC4626(address token, uint256 amount, uint256 minSharesOut) external returns (uint256 shares);

    function withdrawERC4626(address token, uint256 amount, uint256 maxSharesIn) external returns (uint256 shares);

}

interface IALMRateLimitsLike {

    function getCurrentRateLimit(bytes32 key) external view returns (uint256);

    function setRateLimitData(bytes32 key, uint256 maxAmount, uint256 slope) external;

}

/**
 * @dev Assertions for one-shot Morpho Vault V2 payloads. Each deployment's tests call them with its
 *      own literal values; none of them reads a deployment's configuration by itself.
 */
abstract contract MorphoVaultV2PayloadTestBase is DeploymentTestBase, MorphoVaultV2PayloadBase {

    uint256 internal constant TX_GAS_CAP   = 1 << 24;  // EIP-7825
    uint256 internal constant MAX_INITCODE = 49_152;   // EIP-3860

    uint256 internal constant MORPHO_VIRTUAL_SHARES = 1e6;  // SharesMathLib.VIRTUAL_SHARES

    bytes32 internal constant SET_IS_ALLOCATOR_TOPIC = keccak256("SetIsAllocator(address,bool)");
    bytes32 internal constant SET_IS_SENTINEL_TOPIC  = keccak256("SetIsSentinel(address,bool)");
    bytes32 internal constant TRANSFER_TOPIC         = keccak256("Transfer(address,address,uint256)");

    uint256 internal deploymentGas;

    // Set by `_deployFundedAndMeasure`: the funding and what the payload used of each token.
    address[] internal fundingTokens;
    uint256[] internal fundingAmounts;
    uint256[] internal fundingUsed;

    /**********************************************************************************************/
    /*** Deployment                                                                             ***/
    /**********************************************************************************************/

    function _nextCreateAddress() internal view returns (address) {
        return vm.computeCreateAddress(address(this), vm.getNonce(address(this)));
    }

    // Deals the funding on top of what `account` holds, as Deploy.s.sol tops it up.
    function _fund(address account, address[] memory tokens, uint256[] memory amounts) internal {
        for (uint256 i; i < tokens.length; ++i) {
            if (amounts[i] == 0) continue;

            deal(tokens[i], account, IERC20TestLike(tokens[i]).balanceOf(account) + amounts[i]);
        }
    }

    /**
     * @dev Funds the address `creationCode` will be deployed at, deploys it, and records the gas.
     *      Deployed with CREATE from this contract rather than CREATE2 as in Deploy.s.sol: the
     *      constructor sees the same state either way.
     */
    function _deployFunded(bytes memory creationCode, address[] memory tokens, uint256[] memory amounts)
        internal returns (address payload)
    {
        address predicted = _nextCreateAddress();

        _fund(predicted, tokens, amounts);

        uint256 gasBefore = gasleft();

        assembly ("memory-safe") {
            payload := create(0, add(creationCode, 32), mload(creationCode))
        }

        deploymentGas = gasBefore - gasleft();

        assertEq(payload, predicted, "payload deployment reverted");

        deploymentPayload = payload;

        vm.label(payload, "deploymentPayload");
    }

    /**
     * @dev `_deployFunded`, recording what the payload used of each token: what it was funded with,
     *      less what `refundRecipient` received. The seed borrows come back with the refund, so
     *      for the loan token this is the net cost.
     */
    function _deployFundedAndMeasure(
        bytes     memory creationCode,
        address[] memory tokens,
        uint256[] memory amounts,
        address          refundRecipient
    )
        internal returns (address payload)
    {
        uint256[] memory before = _balancesOf(refundRecipient, tokens);

        payload = _deployFunded(creationCode, tokens, amounts);

        fundingTokens  = tokens;
        fundingAmounts = amounts;

        delete fundingUsed;

        for (uint256 i; i < tokens.length; ++i) {
            uint256 refunded = IERC20TestLike(tokens[i]).balanceOf(refundRecipient) - before[i];

            assertLe(refunded, amounts[i], "refund over funding");

            fundingUsed.push(amounts[i] - refunded);
        }
    }

    // What `_deployFundedAndMeasure` would record, leaving no deployment behind.
    function _measureFundingUsed(
        bytes     memory creationCode,
        address[] memory tokens,
        uint256[] memory amounts,
        address          refundRecipient
    )
        internal returns (uint256[] memory used)
    {
        uint256 snapshot = vm.snapshotState();

        _deployFundedAndMeasure(creationCode, tokens, amounts, refundRecipient);

        used = fundingUsed;

        vm.revertToState(snapshot);
    }

    function _balancesOf(address account, address[] memory tokens) internal view returns (uint256[] memory balances) {
        balances = new uint256[](tokens.length);

        for (uint256 i; i < tokens.length; ++i) {
            balances[i] = IERC20TestLike(tokens[i]).balanceOf(account);
        }
    }

    /**********************************************************************************************/
    /*** Funding                                                                                ***/
    /**********************************************************************************************/

    // The deploy script's fixed funding is at least `multiple` times what the payload used.
    function _assertFundingMargin(uint256 multiple) internal view {
        for (uint256 i; i < fundingTokens.length; ++i) {
            assertGe(fundingAmounts[i], multiple * fundingUsed[i], "funding margin");
        }
    }

    // Each token the payload used is needed in full: one unit less of any of them and the
    // deployment reverts, leaving nothing behind.
    function _assertRevertsWhenShort(
        bytes     memory creationCode,
        address[] memory tokens,
        uint256[] memory amounts,
        uint256[] memory used
    )
        internal
    {
        for (uint256 i; i < tokens.length; ++i) {
            if (used[i] == 0) continue;

            uint256 snapshot = vm.snapshotState();

            uint256[] memory short = new uint256[](amounts.length);

            for (uint256 j; j < amounts.length; ++j) {
                short[j] = j == i ? used[i] - 1 : amounts[j];
            }

            address predicted = _nextCreateAddress();

            _fund(predicted, tokens, short);

            address payload;

            assembly ("memory-safe") {
                payload := create(0, add(creationCode, 32), mload(creationCode))
            }

            assertEq(payload,                 address(0), "deployed one unit short");
            assertEq(predicted.code.length,   0,          "code left by a reverted deployment");

            vm.revertToState(snapshot);
        }
    }

    /**********************************************************************************************/
    /*** Limits                                                                                 ***/
    /**********************************************************************************************/

    // The deployment transaction: base cost, calldata, initcode words, and the constructor's gas.
    function _assertFitsTransactionLimits(bytes memory creationCode) internal view {
        uint256 initcodeSize = creationCode.length;

        assertLe(initcodeSize, MAX_INITCODE, "initcode over EIP-3860 limit");

        uint256 txGas = deploymentGas + 21_000 + 16 * initcodeSize + 2 * ((initcodeSize + 31) / 32);

        assertLt(txGas, TX_GAS_CAP, "deployment over EIP-7825 per-transaction gas cap");
    }

    /**********************************************************************************************/
    /*** Contracts                                                                              ***/
    /**********************************************************************************************/

    function _assertVaultAndAdapter(
        address vault,
        address adapter,
        address vaultFactory,
        address adapterFactory,
        address asset,
        bytes32 salt,
        address morpho,
        address irm
    )
        internal view
    {
        address[] memory deployed = new address[](3);

        deployed[0] = deploymentPayload;
        deployed[1] = vault;
        deployed[2] = adapter;

        _assertDeployedContracts(deployed);

        assertTrue(IVaultV2FactoryLike(vaultFactory).isVaultV2(vault));
        assertTrue(IMorphoMarketV1AdapterV2FactoryLike(adapterFactory).isMorphoMarketV1AdapterV2(adapter));

        // The vault's address is fixed by the payload's, the asset and the salt.
        assertEq(IVaultV2FactoryLike(vaultFactory).vaultV2(deploymentPayload, asset, salt), vault);
        assertEq(IVaultV2Like(vault).asset(), asset);

        assertEq(IMorphoMarketV1AdapterV2Like(adapter).parentVault(),      vault);
        assertEq(IMorphoMarketV1AdapterV2Like(adapter).morpho(),           morpho);
        assertEq(IMorphoMarketV1AdapterV2Like(adapter).adaptiveCurveIrm(), irm);
    }

    // The registry is set and holds the adapter, the adapter is the only one, and no gate is set.
    function _assertSingleAdapterNoGates(address vault, address adapter, address adapterRegistry) internal view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertEq(vault_.adapterRegistry(), adapterRegistry);
        assertTrue(IAdapterRegistryLike(adapterRegistry).isInRegistry(adapter));

        assertEq(vault_.adaptersLength(), 1);
        assertEq(vault_.adapters(0),      adapter);

        assertEq(vault_.receiveSharesGate(), address(0));
        assertEq(vault_.sendSharesGate(),    address(0));
        assertEq(vault_.receiveAssetsGate(), address(0));
        assertEq(vault_.sendAssetsGate(),    address(0));
    }

    /**********************************************************************************************/
    /*** Markets and seeds                                                                      ***/
    /**********************************************************************************************/

    // A market the payload created and seeded: exactly the seed supply and borrow, in assets and in
    // shares, the supply owned by DEAD, the borrow and exactly `collateralAssets` with the payload.
    // Shares are assets times Morpho's virtual shares, as in a market that held nothing before.
    function _assertMarketSeeded(
        address             morpho,
        MarketParams memory marketParams,
        uint256             supplyAssets,
        uint256             borrowAssets,
        uint256             collateralAssets
    )
        internal view
    {
        bytes32 id = _marketId(marketParams);

        (
            uint128 supplied,
            uint128 totalSupplyShares,
            uint128 borrowed,
            uint128 totalBorrowShares,
            uint128 lastUpdate,
        ) = IMorphoLike(morpho).market(id);

        assertGt(lastUpdate, 0, "market not created");
        assertEq(supplied,   supplyAssets, "seed supply");
        assertEq(borrowed,   borrowAssets, "seed borrow");

        assertEq(totalSupplyShares, supplyAssets * MORPHO_VIRTUAL_SHARES, "seed supply shares");
        assertEq(totalBorrowShares, borrowAssets * MORPHO_VIRTUAL_SHARES, "seed borrow shares");

        ( uint256 deadSupplyShares,, )                 = IMorphoLike(morpho).position(id, DEAD);
        ( , uint128 borrowShares, uint128 collateral ) = IMorphoLike(morpho).position(id, deploymentPayload);

        assertEq(deadSupplyShares, totalSupplyShares, "DEAD supply shares");
        assertEq(borrowShares,     totalBorrowShares, "payload borrow shares");
        assertEq(collateral,       collateralAssets,  "seed collateral");
    }

    // The whole vault supply belongs to DEAD and is worth exactly `assets`.
    function _assertVaultSeed(address vault, uint256 assets) internal view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        uint256 sharesPerAsset = 10 ** (18 - IERC20TestLike(vault_.asset()).decimals());

        assertEq(vault_.totalAssets(),   assets);
        assertEq(vault_.totalSupply(),   vault_.totalAssets() * sharesPerAsset);
        assertEq(vault_.balanceOf(DEAD), vault_.totalSupply());
    }

    /**********************************************************************************************/
    /*** Caps                                                                                   ***/
    /**********************************************************************************************/

    function _assertCaps(address vault, bytes memory idData, uint256 absoluteCap) internal view {
        assertEq(IVaultV2Like(vault).absoluteCap(keccak256(idData)), absoluteCap, "absolute cap");
        assertEq(IVaultV2Like(vault).relativeCap(keccak256(idData)), WAD,         "relative cap");
    }

    function _assertMarketCaps(address vault, address adapter, MarketParams memory marketParams, uint256 absoluteCap)
        internal view
    {
        _assertCaps(vault, _collateralIdData(marketParams.collateralToken), absoluteCap);
        _assertCaps(vault, _marketIdData(adapter, marketParams),            absoluteCap);
    }

    /**********************************************************************************************/
    /*** Timelocks and roles                                                                    ***/
    /**********************************************************************************************/

    // The Sky Atlas policy that `_lockVault` and `_lockAdapter` apply.
    function _assertAtlasTimelocks(address vault, address adapter, uint256 shortTimelock, uint256 longTimelock)
        internal view
    {
        IVaultV2Like                 vault_   = IVaultV2Like(vault);
        IMorphoMarketV1AdapterV2Like adapter_ = IMorphoMarketV1AdapterV2Like(adapter);

        assertEq(vault_.timelock(IVaultV2Like.addAdapter.selector),          longTimelock);
        assertEq(vault_.timelock(IVaultV2Like.removeAdapter.selector),       longTimelock);
        assertEq(vault_.timelock(IVaultV2Like.increaseAbsoluteCap.selector), longTimelock);
        assertEq(vault_.timelock(IVaultV2Like.increaseRelativeCap.selector), longTimelock);
        assertEq(vault_.timelock(IVaultV2Like.setSendAssetsGate.selector),   longTimelock);
        assertEq(vault_.timelock(IVaultV2Like.abdicate.selector),            longTimelock);
        assertEq(vault_.timelock(IVaultV2Like.increaseTimelock.selector),    longTimelock);

        assertEq(vault_.timelock(IVaultV2Like.setPerformanceFee.selector),          shortTimelock);
        assertEq(vault_.timelock(IVaultV2Like.setManagementFee.selector),           shortTimelock);
        assertEq(vault_.timelock(IVaultV2Like.setPerformanceFeeRecipient.selector), shortTimelock);
        assertEq(vault_.timelock(IVaultV2Like.setManagementFeeRecipient.selector),  shortTimelock);

        assertEq(vault_.timelock(IVaultV2Like.setIsAllocator.selector),            0);
        assertEq(vault_.timelock(IVaultV2Like.setForceDeallocatePenalty.selector), 0);

        assertTrue(vault_.abdicated(IVaultV2Like.setAdapterRegistry.selector));
        assertTrue(vault_.abdicated(IVaultV2Like.setReceiveSharesGate.selector));
        assertTrue(vault_.abdicated(IVaultV2Like.setSendSharesGate.selector));
        assertTrue(vault_.abdicated(IVaultV2Like.setReceiveAssetsGate.selector));
        assertFalse(vault_.abdicated(IVaultV2Like.setSendAssetsGate.selector));

        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.burnShares.selector),       shortTimelock);
        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.setSkimRecipient.selector), shortTimelock);
        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.abdicate.selector),         longTimelock);
        assertEq(adapter_.timelock(IMorphoMarketV1AdapterV2Like.increaseTimelock.selector), longTimelock);
    }

    function _assertNoVaultRole(address vault, address account) internal view {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        assertNotEq(vault_.owner(),   account);
        assertNotEq(vault_.curator(), account);

        assertFalse(vault_.isAllocator(account));
        assertFalse(vault_.isSentinel(account));
    }

    // For accounts that hold another role, or none, and must not allocate or revoke.
    function _assertNotAllocatorOrSentinel(address vault, address account) internal view {
        assertFalse(IVaultV2Like(vault).isAllocator(account), "unexpected allocator");
        assertFalse(IVaultV2Like(vault).isSentinel(account),  "unexpected sentinel");
    }

    function _assertNoBalances(address account, address[] memory tokens) internal view {
        for (uint256 i; i < tokens.length; ++i) {
            assertEq(IERC20TestLike(tokens[i]).balanceOf(account), 0, "balance left");
        }
    }

    /**********************************************************************************************/
    /*** Behaviour after handover                                                               ***/
    /**********************************************************************************************/

    function _assertCuratorChangeWaitsForTimelock(
        address        vault,
        address        curator,
        bytes   memory idData,
        uint256        newAbsoluteCap,
        uint256        timelock
    )
        internal
    {
        vm.prank(curator);
        IVaultV2Like(vault).submit(abi.encodeCall(IVaultV2Like.increaseAbsoluteCap, (idData, newAbsoluteCap)));

        vm.expectRevert();
        IVaultV2Like(vault).increaseAbsoluteCap(idData, newAbsoluteCap);

        skip(timelock);

        IVaultV2Like(vault).increaseAbsoluteCap(idData, newAbsoluteCap);

        assertEq(IVaultV2Like(vault).absoluteCap(keccak256(idData)), newAbsoluteCap);
    }

    function _assertSentinelCanRevokeAndDecreaseCap(
        address        vault,
        address        curator,
        address        sentinel,
        bytes   memory idData
    )
        internal
    {
        bytes memory data = abi.encodeCall(IVaultV2Like.addAdapter, (makeAddr("adapter2")));

        vm.prank(curator);
        IVaultV2Like(vault).submit(data);

        vm.prank(sentinel);
        IVaultV2Like(vault).revoke(data);

        assertEq(IVaultV2Like(vault).executableAt(data), 0);

        vm.prank(sentinel);
        IVaultV2Like(vault).decreaseAbsoluteCap(idData, 0);

        assertEq(IVaultV2Like(vault).absoluteCap(keccak256(idData)), 0);
    }

    function _assertCannotActAfterHandover(address vault, address account) internal {
        vm.startPrank(account);

        vm.expectRevert();
        IVaultV2Like(vault).setOwner(account);

        vm.expectRevert();
        IVaultV2Like(vault).submit(abi.encodeCall(IVaultV2Like.setIsAllocator, (account, true)));

        vm.expectRevert();
        IVaultV2Like(vault).setMaxRate(0);

        vm.stopPrank();
    }

    // Deposits `amount` as `user`, allocates `allocated` to `marketParams` as `allocator`, and
    // withdraws the rest, which stays idle.
    function _assertDepositAllocateWithdraw(
        address             vault,
        address             adapter,
        address             allocator,
        MarketParams memory marketParams,
        uint256             amount,
        uint256             allocated
    )
        internal
    {
        address asset = IVaultV2Like(vault).asset();

        deal(asset, user, amount);

        vm.startPrank(user);
        IERC20TestLike(asset).approve(vault, amount);
        IVaultV2Like(vault).deposit(amount, user);
        vm.stopPrank();

        vm.prank(allocator);
        IVaultV2Like(vault).allocate(adapter, abi.encode(marketParams), allocated);

        // Supplying to a market that has accrued interest can round the recorded allocation down by 1.
        assertApproxEqAbs(IVaultV2Like(vault).allocation(keccak256(_marketIdData(adapter, marketParams))), allocated, 1);

        vm.prank(user);
        IVaultV2Like(vault).withdraw(amount - allocated, user, user);

        assertEq(IERC20TestLike(asset).balanceOf(user), amount - allocated);
    }

    // An allocation one whole asset over the market's cap reverts. Not one unit over: in a market that
    // has accrued interest, the recorded allocation can round down to exactly the cap, which is allowed.
    function _assertAllocationCapped(
        address             vault,
        address             adapter,
        address             allocator,
        MarketParams memory marketParams,
        uint256             cap
    )
        internal
    {
        address asset = IVaultV2Like(vault).asset();
        uint256 over  = cap + 10 ** IERC20TestLike(asset).decimals();

        deal(asset, user, over);

        vm.startPrank(user);
        IERC20TestLike(asset).approve(vault, over);
        IVaultV2Like(vault).deposit(over, user);
        vm.stopPrank();

        vm.prank(allocator);
        vm.expectRevert();
        IVaultV2Like(vault).allocate(adapter, abi.encode(marketParams), over);
    }

    /**********************************************************************************************/
    /*** Deployment events                                                                      ***/
    /**********************************************************************************************/

    // The vault's `topic` events in `logs`, as recorded with vm.recordLogs around the deployment,
    // are exactly `accounts` and `isSet`, in that order. For SetIsAllocator and SetIsSentinel.
    function _assertRoleEvents(
        Vm.Log[] memory logs,
        address         vault,
        bytes32         topic,
        address[] memory accounts,
        bool[]    memory isSet
    )
        internal pure
    {
        uint256 count;

        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter != vault || logs[i].topics[0] != topic) continue;

            assertLt(count, accounts.length, "more role events than expected");

            assertEq(address(uint160(uint256(logs[i].topics[1]))), accounts[count], "role event account");
            assertEq(abi.decode(logs[i].data, (bool)),             isSet[count],    "role event value");

            ++count;
        }

        assertEq(count, accounts.length, "fewer role events than expected");
    }

    // The vault's only share transfer during the deployment is the seed, minted to DEAD.
    function _assertOnlySeedMint(Vm.Log[] memory logs, address vault, uint256 shares) internal pure {
        uint256 count;

        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter != vault || logs[i].topics[0] != TRANSFER_TOPIC) continue;

            assertEq(address(uint160(uint256(logs[i].topics[1]))), address(0), "transfer not a mint");
            assertEq(address(uint160(uint256(logs[i].topics[2]))), DEAD,       "mint not to DEAD");
            assertEq(abi.decode(logs[i].data, (uint256)),          shares,     "seed shares");

            ++count;
        }

        assertEq(count, 1, "share transfers");
    }

    /**********************************************************************************************/
    /*** Spark Liquidity Layer onboarding                                                       ***/
    /**********************************************************************************************/

    /**
     * @dev What the spell that onboards the vault does, as `SLLHelpers.configureERC4626Vault` in
     *      spark-spells: a deposit limit, unlimited withdrawals and a maximum of `maxAssetsPerShare`
     *      whole assets per whole share. `admin` is the Spark Proxy or the chain's Spark Executor.
     *      Then deposits up to the limit through the controller and withdraws it all, as a relayer.
     */
    function _assertLiquidityLayerOnboarding(
        address vault,
        address controller,
        address rateLimits,
        address almProxy,
        address admin,
        uint256 depositMax,
        uint256 depositSlope,
        uint256 maxAssetsPerShare
    )
        internal
    {
        address relayer = _onboardToLiquidityLayer(vault, controller, rateLimits, admin, depositMax, depositSlope, maxAssetsPerShare);

        _assertLiquidityLayerDepositAndWithdraw(vault, controller, rateLimits, almProxy, relayer, depositMax);
    }

    function _onboardToLiquidityLayer(
        address vault,
        address controller,
        address rateLimits,
        address admin,
        uint256 depositMax,
        uint256 depositSlope,
        uint256 maxAssetsPerShare
    )
        internal returns (address relayer)
    {
        IALMControllerLike controller_ = IALMControllerLike(controller);

        relayer = makeAddr("relayer");

        bytes32 depositKey  = keccak256(abi.encode(controller_.LIMIT_4626_DEPOSIT(),  vault));
        bytes32 withdrawKey = keccak256(abi.encode(controller_.LIMIT_4626_WITHDRAW(), vault));

        // Not onboarded until the spell.
        assertEq(IALMRateLimitsLike(rateLimits).getCurrentRateLimit(depositKey), 0);
        assertEq(controller_.maxExchangeRates(vault),                            0);

        uint256 shareUnit = 10 ** IVaultV2Like(vault).decimals();
        uint256 assetUnit = 10 ** IERC20TestLike(IVaultV2Like(vault).asset()).decimals();

        vm.startPrank(admin);
        IALMRateLimitsLike(rateLimits).setRateLimitData(depositKey,  depositMax,        depositSlope);
        IALMRateLimitsLike(rateLimits).setRateLimitData(withdrawKey, type(uint256).max, 0);
        controller_.setMaxExchangeRate(vault, shareUnit, maxAssetsPerShare * assetUnit);
        controller_.grantRole(controller_.RELAYER(), relayer);
        vm.stopPrank();

        // As the controller stores it: assets per share, scaled by 1e36.
        assertEq(controller_.maxExchangeRates(vault), 1e36 * maxAssetsPerShare * assetUnit / shareUnit);
    }

    // Deposits up to the limit through the controller, then withdraws it all, as `relayer`.
    function _assertLiquidityLayerDepositAndWithdraw(
        address vault,
        address controller,
        address rateLimits,
        address almProxy,
        address relayer,
        uint256 depositMax
    )
        internal
    {
        address asset = IVaultV2Like(vault).asset();

        uint256 proxyAssets = IERC20TestLike(asset).balanceOf(almProxy);
        uint256 proxyShares = IVaultV2Like(vault).balanceOf(almProxy);
        uint256 vaultAssets = IVaultV2Like(vault).totalAssets();

        deal(asset, almProxy, proxyAssets + depositMax + 1);

        uint256 shares = _assertLiquidityLayerDeposit(vault, controller, rateLimits, relayer, depositMax);

        assertEq(IVaultV2Like(vault).balanceOf(almProxy), proxyShares + shares);
        assertEq(IVaultV2Like(vault).totalAssets(),       vaultAssets + depositMax);

        uint256 withdrawn = _assertLiquidityLayerWithdrawal(vault, controller, rateLimits, relayer, shares);

        assertEq(IERC20TestLike(asset).balanceOf(almProxy), proxyAssets + 1 + withdrawn);
        assertEq(IVaultV2Like(vault).totalAssets(),         vaultAssets + depositMax - withdrawn);

        // At most rounding dust is left.
        assertLe(IVaultV2Like(vault).convertToAssets(IVaultV2Like(vault).balanceOf(almProxy) - proxyShares), 1);
    }

    function _assertLiquidityLayerDeposit(
        address vault,
        address controller,
        address rateLimits,
        address relayer,
        uint256 depositMax
    )
        internal returns (uint256 shares)
    {
        bytes32 depositKey = keccak256(abi.encode(IALMControllerLike(controller).LIMIT_4626_DEPOSIT(), vault));

        vm.startPrank(relayer);

        vm.expectRevert();
        IALMControllerLike(controller).depositERC4626(vault, depositMax + 1, 0);

        shares = IALMControllerLike(controller).depositERC4626(vault, depositMax, 0);

        vm.stopPrank();

        assertApproxEqAbs(IVaultV2Like(vault).convertToAssets(shares), depositMax, 1);

        assertEq(IALMRateLimitsLike(rateLimits).getCurrentRateLimit(depositKey), 0);
    }

    // Withdraws all `shares` are worth: withdrawals are unlimited and restore the deposit limit.
    function _assertLiquidityLayerWithdrawal(
        address vault,
        address controller,
        address rateLimits,
        address relayer,
        uint256 shares
    )
        internal returns (uint256 withdrawn)
    {
        bytes32 depositKey  = keccak256(abi.encode(IALMControllerLike(controller).LIMIT_4626_DEPOSIT(),  vault));
        bytes32 withdrawKey = keccak256(abi.encode(IALMControllerLike(controller).LIMIT_4626_WITHDRAW(), vault));

        withdrawn = IVaultV2Like(vault).convertToAssets(shares);

        vm.prank(relayer);
        IALMControllerLike(controller).withdrawERC4626(vault, withdrawn, type(uint256).max);

        assertEq(IALMRateLimitsLike(rateLimits).getCurrentRateLimit(depositKey),  withdrawn);
        assertEq(IALMRateLimitsLike(rateLimits).getCurrentRateLimit(withdrawKey), type(uint256).max);
    }

    /**********************************************************************************************/
    /*** Comparison with a live vault                                                           ***/
    /**********************************************************************************************/

    // Every setting a vault and its adapter expose that is not specific to their address. Read it
    // from each vault, on the same fork or on different ones, then compare.
    struct VaultSettings {
        string    name;
        string    symbol;
        address   owner;
        address   curator;
        uint256   performanceFee;
        address   performanceFeeRecipient;
        uint256   managementFee;
        address   managementFeeRecipient;
        address   adapterRegistry;
        uint256   maxRate;
        address[] gates;
        uint256[] vaultTimelocks;
        bool[]    vaultAbdicated;
        uint256[] adapterTimelocks;
        address   skimRecipient;
    }

    function _vaultSettings(address vault, address adapter) internal view returns (VaultSettings memory settings) {
        IVaultV2Like                 vault_   = IVaultV2Like(vault);
        IMorphoMarketV1AdapterV2Like adapter_ = IMorphoMarketV1AdapterV2Like(adapter);

        settings.name                    = vault_.name();
        settings.symbol                  = vault_.symbol();
        settings.owner                   = vault_.owner();
        settings.curator                 = vault_.curator();
        settings.performanceFee          = vault_.performanceFee();
        settings.performanceFeeRecipient = vault_.performanceFeeRecipient();
        settings.managementFee           = vault_.managementFee();
        settings.managementFeeRecipient  = vault_.managementFeeRecipient();
        settings.adapterRegistry         = vault_.adapterRegistry();
        settings.maxRate                 = vault_.maxRate();
        settings.skimRecipient           = adapter_.skimRecipient();

        settings.gates = new address[](4);

        settings.gates[0] = vault_.receiveSharesGate();
        settings.gates[1] = vault_.sendSharesGate();
        settings.gates[2] = vault_.receiveAssetsGate();
        settings.gates[3] = vault_.sendAssetsGate();

        bytes4[17] memory selectors = [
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
            IVaultV2Like.setForceDeallocatePenalty.selector,
            IVaultV2Like.setAdapterRegistry.selector,
            IVaultV2Like.setReceiveSharesGate.selector,
            IVaultV2Like.setSendSharesGate.selector,
            IVaultV2Like.setReceiveAssetsGate.selector
        ];

        settings.vaultTimelocks = new uint256[](selectors.length);
        settings.vaultAbdicated = new bool[](selectors.length);

        for (uint256 i; i < selectors.length; ++i) {
            settings.vaultTimelocks[i] = vault_.timelock(selectors[i]);
            settings.vaultAbdicated[i] = vault_.abdicated(selectors[i]);
        }

        bytes4[4] memory adapterSelectors = [
            IMorphoMarketV1AdapterV2Like.burnShares.selector,
            IMorphoMarketV1AdapterV2Like.setSkimRecipient.selector,
            IMorphoMarketV1AdapterV2Like.abdicate.selector,
            IMorphoMarketV1AdapterV2Like.increaseTimelock.selector
        ];

        settings.adapterTimelocks = new uint256[](adapterSelectors.length);

        for (uint256 i; i < adapterSelectors.length; ++i) {
            settings.adapterTimelocks[i] = adapter_.timelock(adapterSelectors[i]);
        }
    }

    function _assertSameSettings(VaultSettings memory actual, VaultSettings memory expected) internal pure {
        assertEq(actual.name,                    expected.name,                    "name");
        assertEq(actual.symbol,                  expected.symbol,                  "symbol");
        assertEq(actual.owner,                   expected.owner,                   "owner");
        assertEq(actual.curator,                 expected.curator,                 "curator");
        assertEq(actual.performanceFee,          expected.performanceFee,          "performanceFee");
        assertEq(actual.performanceFeeRecipient, expected.performanceFeeRecipient, "performanceFeeRecipient");
        assertEq(actual.managementFee,           expected.managementFee,           "managementFee");
        assertEq(actual.managementFeeRecipient,  expected.managementFeeRecipient,  "managementFeeRecipient");
        assertEq(actual.adapterRegistry,         expected.adapterRegistry,         "adapterRegistry");
        assertEq(actual.maxRate,                 expected.maxRate,                 "maxRate");
        assertEq(actual.gates,                   expected.gates,                   "gates");
        assertEq(actual.vaultTimelocks,          expected.vaultTimelocks,          "vault timelocks");
        assertEq(actual.vaultAbdicated,          expected.vaultAbdicated,          "vault abdications");
        assertEq(actual.adapterTimelocks,        expected.adapterTimelocks,        "adapter timelocks");
        assertEq(actual.skimRecipient,           expected.skimRecipient,           "skimRecipient");
    }

}
