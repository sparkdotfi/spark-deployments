// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";

import { IMorphoLike, IMorphoChainlinkOracleV2FactoryLike, MarketParams } from "../../interfaces/IMorphoLike.sol";

import {
    IMorphoMarketV1AdapterV2FactoryLike,
    IMorphoMarketV1AdapterV2Like,
    IVaultV2FactoryLike,
    IVaultV2Like
} from "../../interfaces/IMorphoVaultV2Like.sol";

import { MorphoVaultV2PayloadBase } from "../../MorphoVaultV2PayloadBase.sol";

interface IERC20Like {

    function balanceOf(address account) external view returns (uint256);

}

/**
 * @title  EthereumSentoraSparkPYUSDVaultConfig
 * @notice Everything specific to this vault: roles, fees, timelocks, markets, seeds and protocol
 *         addresses. The payload, Deploy.s.sol and the tests all read it from here.
 */
abstract contract EthereumSentoraSparkPYUSDVaultConfig is MorphoVaultV2PayloadBase {

    /**********************************************************************************************/
    /*** Deployment configuration. Review every value for each new deployment.                ***/
    /**********************************************************************************************/

    // Vault

    address internal constant ASSET = Ethereum.PYUSD;

    string  internal constant VAULT_NAME   = "Sentora x Spark PYUSD";
    string  internal constant VAULT_SYMBOL = "sxsPYUSD";
    bytes32 internal constant VAULT_SALT   = keccak256("spark.eth.sentoraSparkPYUSDVault");

    // Final roles

    address internal constant OWNER   = Ethereum.SPARK_PROXY;
    address internal constant CURATOR = 0xff070333654aaE76A0A77465E4F0fd101C57c03F;  // Sentora and Soter Labs 2-of-2 Safe

    address internal constant ALLOCATOR_SENTORA_SAFE = 0x9e396dE3312D373b87F9BD8763fb48184b42aac0;
    address internal constant ALLOCATOR_SENTORA_EOA  = 0xC4Ba4e822C420452fe2BAB93211208D3CcBd79D3;

    address internal constant SENTINEL_SOTER_GOVOPS = 0xf5748bBeFa17505b2F7222B23ae11584932C908B;
    address internal constant SENTINEL_SOTER        = 0xb5bFd4883256089Dc58D962b80ab7068e71E7c80;
    address internal constant SENTINEL_SENTORA      = 0x9e396dE3312D373b87F9BD8763fb48184b42aac0;
    address internal constant SENTINEL_SPARK        = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;

    // Fees and allocator settings

    uint256 internal constant PERFORMANCE_FEE           = 0.1e18;     // 10%
    address internal constant PERFORMANCE_FEE_RECIPIENT = 0xbE6b7dCa8D5FCE23B07E0Da9b01d466b95b3EDF3;
    uint256 internal constant MANAGEMENT_FEE            = 0;
    address internal constant MANAGEMENT_FEE_RECIPIENT  = 0xbE6b7dCa8D5FCE23B07E0Da9b01d466b95b3EDF3;
    uint256 internal constant FORCE_DEALLOCATE_PENALTY  = 0.0001e18;  // 0.01%, on the adapter

    // The maximum Morpho allows, 200% APR. 0 (the default) would distribute no interest.
    uint256 internal constant MAX_RATE = 200e16 / uint256(365 days);

    uint256 internal constant ADAPTER_ABSOLUTE_CAP = type(uint128).max;

    // Timelocks, the Sky Atlas minimums (A.2.2.10.1.1.1.3.3.1 vault, A.2.2.10.1.1.1.3.3.2 adapter)

    uint256 internal constant TIMELOCK_LONG  = 7 days;
    uint256 internal constant TIMELOCK_SHORT = 3 days;

    // Seeds. A market without supply gets MARKET_SEED_SUPPLY supplied on behalf of 0xdEaD and a
    // MARKET_SEED_BORROW borrow (90% utilization) against MARKET_SEED_COLLATERAL_VALUE of collateral.

    uint256 internal constant MARKET_SEED_SUPPLY           = 1e6;
    uint256 internal constant MARKET_SEED_BORROW           = 0.9e6;
    uint256 internal constant MARKET_SEED_COLLATERAL_VALUE = 1.8e6;
    uint256 internal constant VAULT_SEED_MIN_ASSETS        = 1e6;

    // Markets. Every oracle is a factory-made MorphoChainlinkOracleV2 with PYUSD fixed at 1.

    address internal constant ORACLE_WETH  = 0x727c2B72d9723a3cd053962d5bB2bffcA2F9a54d;  // ETH/USD
    address internal constant ORACLE_WBTC  = 0x09dbf9502d43445b33883837a51D06Fc9B9CdEC4;  // WBTC/BTC x BTC/USD
    address internal constant ORACLE_CBBTC = 0xA6D6950c9F177F1De7f7757FB33539e3Ec60182a;  // BTC/USD
    address internal constant ORACLE_WEETH = 0xa3A7A3ceFee206f9d7Fe00eC3C83324ED4228411;  // weETH.getRate() x ETH/USD

    struct Market {
        address collateralToken;
        address oracle;
        uint256 lltv;
        uint256 cap;  // absolute cap on both the collateral id and the market id, in PYUSD
    }

    function _markets() internal pure returns (Market[] memory markets) {
        markets = new Market[](4);

        markets[0] = Market(Ethereum.WETH,  ORACLE_WETH,  0.86e18, 50_000_000e6);
        markets[1] = Market(Ethereum.WBTC,  ORACLE_WBTC,  0.86e18, 50_000_000e6);
        markets[2] = Market(Ethereum.CBBTC, ORACLE_CBBTC, 0.86e18, 50_000_000e6);
        markets[3] = Market(Ethereum.WEETH, ORACLE_WEETH, 0.77e18,  5_000_000e6);
    }

    function _allocators() internal pure returns (address[] memory allocators) {
        allocators = new address[](2);

        allocators[0] = ALLOCATOR_SENTORA_SAFE;
        allocators[1] = ALLOCATOR_SENTORA_EOA;
    }

    function _sentinels() internal pure returns (address[] memory sentinels) {
        sentinels = new address[](4);

        sentinels[0] = SENTINEL_SOTER_GOVOPS;
        sentinels[1] = SENTINEL_SOTER;
        sentinels[2] = SENTINEL_SENTORA;
        sentinels[3] = SENTINEL_SPARK;
    }

    /**********************************************************************************************/
    /*** Protocol addresses                                                                     ***/
    /**********************************************************************************************/

    uint256 internal constant ETHEREUM = 1;

    address internal constant MORPHO           = Ethereum.MORPHO;
    address internal constant IRM              = Ethereum.MORPHO_DEFAULT_IRM;  // AdaptiveCurveIrm
    address internal constant VAULT_FACTORY    = Ethereum.MORPHO_VAULT_V2_FACTORY;
    address internal constant ADAPTER_FACTORY  = Ethereum.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY;
    address internal constant ADAPTER_REGISTRY = Ethereum.MORPHO_VAULT_V2_ADAPTER_REGISTRY;

    // Not in spark-address-registry yet.
    address internal constant ORACLE_FACTORY = 0x3A7bB36Ee3f3eE32A60e9f2b33c1e5f2E83ad766;

    /**********************************************************************************************/
    /*** Derived values                                                                         ***/
    /**********************************************************************************************/

    function _marketParams() internal pure returns (MarketParams[] memory marketParams) {
        Market[] memory markets = _markets();

        marketParams = new MarketParams[](markets.length);

        for (uint256 i; i < markets.length; ++i) {
            marketParams[i] = MarketParams({
                loanToken       : ASSET,
                collateralToken : markets[i].collateralToken,
                oracle          : markets[i].oracle,
                irm             : IRM,
                lltv            : markets[i].lltv
            });
        }
    }

    /**
     * @dev The tokens the payload needs at its address before it is deployed: for each market
     *      without supply, its net PYUSD (supply minus borrow) and its seed collateral, plus
     *      `collateralBufferBps` for price moves before inclusion; and the vault seed. Because the
     *      vault seed is at least the market seed supply, the payload always holds enough PYUSD for
     *      the next market supply before that market's borrow returns most of it, and exactly the
     *      vault seed is left for the vault.
     */
    function _seedFunding(uint256 collateralBufferBps)
        internal view returns (address[] memory tokens, uint256[] memory amounts)
    {
        require(VAULT_SEED_MIN_ASSETS >= MARKET_SEED_SUPPLY, "EthereumSentoraSparkPYUSDVaultConfig/vault-seed-below-market-supply");

        MarketParams[] memory marketParams = _marketParams();

        tokens  = new address[](marketParams.length + 1);
        amounts = new uint256[](marketParams.length + 1);

        tokens[0]  = ASSET;
        amounts[0] = VAULT_SEED_MIN_ASSETS;

        for (uint256 i; i < marketParams.length; ++i) {
            tokens[i + 1] = marketParams[i].collateralToken;

            ( uint128 totalSupplyAssets,,,,, ) = IMorphoLike(MORPHO).market(_marketId(marketParams[i]));

            if (totalSupplyAssets != 0) continue;

            amounts[0]     += MARKET_SEED_SUPPLY - MARKET_SEED_BORROW;
            amounts[i + 1]  = _collateralFor(marketParams[i].oracle, MARKET_SEED_COLLATERAL_VALUE)
                * (10_000 + collateralBufferBps) / 10_000;
        }
    }

}

/**
 * @title  EthereumSentoraSparkPYUSDVaultPayload
 * @notice One-shot deployment payload for the Sentora x Spark PYUSD Morpho Vault V2 on Ethereum.
 *         In its constructor it:
 *           1. creates and seeds the Morpho Blue markets the vault lends to,
 *           2. creates the vault and its Morpho Market V1 adapter V2, with itself as owner,
 *           3. configures them while every timelock is 0 (curator `submit` then call),
 *           4. seeds the vault,
 *           5. raises the timelocks and abdicates,
 *           6. hands the allocator, sentinel, curator and owner roles over and keeps none.
 *         Any failure reverts the whole deployment, so the vault cannot be left half-configured
 *         behind raised timelocks, and no EOA ever holds a role on it.
 * @dev    The seeds are paid from tokens held by this contract, so the deployer transfers PYUSD and
 *         the seed collateral to the payload's deterministic address before deploying it (see
 *         Deploy.s.sol). The vault's address depends on this contract's address, the asset and
 *         VAULT_SALT, so it is known before deployment.
 *         Reproduces the vault deployed by the 126-transaction script in spark-spell-pipeline
 *         cycles/20261217/morpho-pyusd-vault (GOV-380).
 */
contract EthereumSentoraSparkPYUSDVaultPayload is EthereumSentoraSparkPYUSDVaultConfig {

    /**********************************************************************************************/
    /*** Deployed contracts                                                                     ***/
    /**********************************************************************************************/

    struct Report {
        address   vault;
        address   adapter;
        bytes32[] marketIds;
        bool[]    marketSeeded;
    }

    Report internal _report;

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    constructor() {
        require(block.chainid == ETHEREUM, "EthereumSentoraSparkPYUSDVaultPayload/invalid-chain-id");

        // Step 1: Create the markets, and seed those without supply

        MarketParams[] memory marketParams = _createAndSeedMarkets();

        // Step 2: Create the vault, with the payload as owner, and its adapter

        address vault   = IVaultV2FactoryLike(VAULT_FACTORY).createVaultV2(address(this), ASSET, VAULT_SALT);
        address adapter = IMorphoMarketV1AdapterV2FactoryLike(ADAPTER_FACTORY).createMorphoMarketV1AdapterV2(vault);

        require(IMorphoMarketV1AdapterV2Like(adapter).adaptiveCurveIrm() == IRM, "EthereumSentoraSparkPYUSDVaultPayload/adapter-irm-mismatch");

        _report.vault   = vault;
        _report.adapter = adapter;

        // Step 3: Configure the vault with every timelock at 0, then seed it

        _configureOwner(vault);
        _configureCurator(vault, adapter, marketParams);
        _configureAllocator(vault);
        _seedVault(vault);

        // Step 4: Raise the timelocks and abdicate. Only after every setting above is in place,
        //         and each contract's own `increaseTimelock` last.

        _lockAdapter(adapter);
        _lockVault(vault);

        // Step 5: Hand over, owner last, and check the payload keeps no role

        _handOver(vault);
    }

    function report() external view returns (Report memory) {
        return _report;
    }

    /**********************************************************************************************/
    /*** Step 1: Markets                                                                        ***/
    /**********************************************************************************************/

    function _createAndSeedMarkets() internal returns (MarketParams[] memory marketParams) {
        require(IMorphoLike(MORPHO).isIrmEnabled(IRM), "EthereumSentoraSparkPYUSDVaultPayload/irm-not-enabled");

        marketParams = _marketParams();

        _report.marketIds    = new bytes32[](marketParams.length);
        _report.marketSeeded = new bool[](marketParams.length);

        for (uint256 i; i < marketParams.length; ++i) {
            require(IMorphoLike(MORPHO).isLltvEnabled(marketParams[i].lltv), "EthereumSentoraSparkPYUSDVaultPayload/lltv-not-enabled");

            require(
                IMorphoChainlinkOracleV2FactoryLike(ORACLE_FACTORY).isMorphoChainlinkOracleV2(marketParams[i].oracle),
                "EthereumSentoraSparkPYUSDVaultPayload/oracle-not-from-factory"
            );

            _report.marketIds[i]    = _marketId(marketParams[i]);
            _report.marketSeeded[i] = _createAndSeedMarket(
                MORPHO,
                marketParams[i],
                MARKET_SEED_SUPPLY,
                MARKET_SEED_BORROW,
                MARKET_SEED_COLLATERAL_VALUE
            );
        }
    }

    /**********************************************************************************************/
    /*** Step 3: Configuration, every timelock at 0                                             ***/
    /**********************************************************************************************/

    function _configureOwner(address vault) internal {
        IVaultV2Like(vault).setCurator(address(this));
        IVaultV2Like(vault).setName(VAULT_NAME);
        IVaultV2Like(vault).setSymbol(VAULT_SYMBOL);
    }

    function _configureCurator(address vault, address adapter, MarketParams[] memory marketParams) internal {
        // Adapter

        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setAdapterRegistry, (ADAPTER_REGISTRY)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.addAdapter,         (adapter)));

        // Allocators. The payload is a temporary allocator for `setMaxRate`, removed in `_handOver`.

        address[] memory allocators = _allocators();

        for (uint256 i; i < allocators.length; ++i) {
            _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (allocators[i], true)));
        }

        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (address(this), true)));

        // Fees. A recipient before its fee: a non-zero fee with no recipient reverts.

        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setPerformanceFeeRecipient, (PERFORMANCE_FEE_RECIPIENT)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setPerformanceFee,          (PERFORMANCE_FEE)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setManagementFeeRecipient,  (MANAGEMENT_FEE_RECIPIENT)));

        if (MANAGEMENT_FEE > 0) {
            _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setManagementFee, (MANAGEMENT_FEE)));
        }

        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setForceDeallocatePenalty, (adapter, FORCE_DEALLOCATE_PENALTY)));

        // Caps. Allocation reverts on any id with a zero absolute cap, so every id gets one.
        // Relative caps are 100%: below that, deposits into a near-empty vault can revert.

        _setCaps(vault, _adapterIdData(adapter), ADAPTER_ABSOLUTE_CAP);

        Market[] memory markets = _markets();

        for (uint256 i; i < markets.length; ++i) {
            _setCaps(vault, _collateralIdData(markets[i].collateralToken), markets[i].cap);
            _setCaps(vault, _marketIdData(adapter, marketParams[i]),       markets[i].cap);
        }
    }

    function _setCaps(address vault, bytes memory idData, uint256 absoluteCap) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseAbsoluteCap, (idData, absoluteCap)));
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseRelativeCap, (idData, WAD)));
    }

    function _configureAllocator(address vault) internal {
        // No liquidity adapter: deposits stay idle until an allocator allocates.
        IVaultV2Like(vault).setMaxRate(MAX_RATE);
    }

    // Deposits the payload's remaining PYUSD (the vault seed plus the market seed borrows left over)
    // on behalf of 0xdEaD, so no PYUSD is left in the payload.
    function _seedVault(address vault) internal {
        uint256 assets = IERC20Like(ASSET).balanceOf(address(this));

        require(assets >= VAULT_SEED_MIN_ASSETS, "EthereumSentoraSparkPYUSDVaultPayload/vault-seed-not-funded");

        _approve(ASSET, vault, assets);
        IVaultV2Like(vault).deposit(assets, DEAD);
    }

    /**********************************************************************************************/
    /*** Step 4: Timelocks and abdications                                                      ***/
    /**********************************************************************************************/

    function _lockAdapter(address adapter) internal {
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.burnShares.selector,       TIMELOCK_SHORT);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.setSkimRecipient.selector, TIMELOCK_SHORT);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.abdicate.selector,         TIMELOCK_LONG);
        _increaseAdapterTimelock(adapter, IMorphoMarketV1AdapterV2Like.increaseTimelock.selector, TIMELOCK_LONG);
    }

    function _lockVault(address vault) internal {
        _abdicate(vault, IVaultV2Like.setAdapterRegistry.selector);
        _abdicate(vault, IVaultV2Like.setReceiveSharesGate.selector);
        _abdicate(vault, IVaultV2Like.setSendSharesGate.selector);
        _abdicate(vault, IVaultV2Like.setReceiveAssetsGate.selector);

        _increaseTimelock(vault, IVaultV2Like.setPerformanceFee.selector,          TIMELOCK_SHORT);
        _increaseTimelock(vault, IVaultV2Like.setManagementFee.selector,           TIMELOCK_SHORT);
        _increaseTimelock(vault, IVaultV2Like.setPerformanceFeeRecipient.selector, TIMELOCK_SHORT);
        _increaseTimelock(vault, IVaultV2Like.setManagementFeeRecipient.selector,  TIMELOCK_SHORT);

        _increaseTimelock(vault, IVaultV2Like.addAdapter.selector,          TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.removeAdapter.selector,       TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.increaseAbsoluteCap.selector, TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.increaseRelativeCap.selector, TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.setSendAssetsGate.selector,   TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.abdicate.selector,            TIMELOCK_LONG);
        _increaseTimelock(vault, IVaultV2Like.increaseTimelock.selector,    TIMELOCK_LONG);

        // `setIsAllocator` and `setForceDeallocatePenalty` stay at 0, as the Atlas requires.
    }

    function _abdicate(address vault, bytes4 selector) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.abdicate, (selector)));
    }

    function _increaseTimelock(address vault, bytes4 selector, uint256 duration) internal {
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.increaseTimelock, (selector, duration)));
    }

    function _increaseAdapterTimelock(address adapter, bytes4 selector, uint256 duration) internal {
        _submitAndExecuteOnAdapter(adapter, abi.encodeCall(IMorphoMarketV1AdapterV2Like.increaseTimelock, (selector, duration)));
    }

    /**********************************************************************************************/
    /*** Step 5: Handover                                                                       ***/
    /**********************************************************************************************/

    function _handOver(address vault) internal {
        IVaultV2Like vault_ = IVaultV2Like(vault);

        // `setIsAllocator` has a 0 timelock, so the payload can still remove itself.
        _submitAndExecute(vault, abi.encodeCall(IVaultV2Like.setIsAllocator, (address(this), false)));

        address[] memory sentinels = _sentinels();

        for (uint256 i; i < sentinels.length; ++i) {
            vault_.setIsSentinel(sentinels[i], true);
        }

        vault_.setCurator(CURATOR);
        vault_.setOwner(OWNER);

        require(vault_.owner()                    == OWNER,   "EthereumSentoraSparkPYUSDVaultPayload/owner-not-set");
        require(vault_.curator()                  == CURATOR, "EthereumSentoraSparkPYUSDVaultPayload/curator-not-set");
        require(vault_.isAllocator(address(this)) == false,   "EthereumSentoraSparkPYUSDVaultPayload/payload-still-allocator");
        require(vault_.isSentinel(address(this))  == false,   "EthereumSentoraSparkPYUSDVaultPayload/payload-still-sentinel");
    }

}
