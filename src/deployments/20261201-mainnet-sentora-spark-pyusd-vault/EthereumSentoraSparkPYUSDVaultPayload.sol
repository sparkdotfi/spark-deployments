// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";

import { MarketParams } from "../../interfaces/IMorphoLike.sol";

import { IVaultV2Like } from "../../interfaces/IMorphoVaultV2Like.sol";

import { MorphoVaultV2PayloadBase } from "../../MorphoVaultV2PayloadBase.sol";

/**
 * @title  EthereumSentoraSparkPYUSDVaultConfig
 * @notice Everything specific to this vault: roles, fees, timelocks, markets, seeds and protocol
 *         addresses, and the seed funding. The payload, Deploy.s.sol and the tests all read it here.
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
     *      `bufferBps` for price moves before inclusion; and the vault seed. Because the vault seed
     *      is at least the market seed supply, the payload always holds enough PYUSD for the next
     *      market supply before that market's borrow returns most of it.
     */
    function _seedFunding(uint256 bufferBps) internal view returns (address[] memory tokens, uint256[] memory amounts) {
        require(VAULT_SEED_MIN_ASSETS >= MARKET_SEED_SUPPLY, "EthereumSentoraSparkPYUSDVaultConfig/vault-seed-below-market-supply");

        MarketParams[] memory marketParams = _marketParams();

        tokens  = new address[](marketParams.length + 1);
        amounts = new uint256[](marketParams.length + 1);

        tokens[0]  = ASSET;
        amounts[0] = VAULT_SEED_MIN_ASSETS;

        for (uint256 i; i < marketParams.length; ++i) {
            tokens[i + 1] = marketParams[i].collateralToken;

            if (!_needsSeed(MORPHO, marketParams[i])) continue;

            amounts[0]     += MARKET_SEED_SUPPLY - MARKET_SEED_BORROW;
            amounts[i + 1]  = _withBuffer(_collateralFor(marketParams[i].oracle, MARKET_SEED_COLLATERAL_VALUE), bufferBps);
        }
    }

}

/**
 * @title  EthereumSentoraSparkPYUSDVaultPayload
 * @notice One-shot deployment payload for the Sentora x Spark PYUSD Morpho Vault V2 on Ethereum.
 *         Its constructor creates and seeds the markets, creates and configures the vault and
 *         adapter, seeds the vault, locks them and hands them over, keeping no role. Any failure
 *         reverts the whole deployment, so no EOA ever holds a role on the vault and it cannot be
 *         left half-configured.
 * @dev    The seeds are paid from tokens held by this contract, so the deployer transfers PYUSD and
 *         the seed collateral to the payload's deterministic address before deploying it (see
 *         Deploy.s.sol). Reproduces the vault deployed by the 126-transaction script in
 *         spark-spell-pipeline cycles/20261217/morpho-pyusd-vault (GOV-380).
 */
contract EthereumSentoraSparkPYUSDVaultPayload is EthereumSentoraSparkPYUSDVaultConfig {

    struct Report {
        address   vault;
        address   adapter;
        bytes32[] marketIds;
        bool[]    marketSeeded;
    }

    Report internal _report;

    constructor() {
        require(block.chainid == ETHEREUM, "EthereumSentoraSparkPYUSDVaultPayload/invalid-chain-id");

        // Step 1: Markets. Every oracle prices PYUSD at 1 and is factory-made. A market without
        //         supply is seeded; one that someone else created or seeded is used as it is.

        Market[]       memory markets      = _markets();
        MarketParams[] memory marketParams = _marketParams();

        _report.marketIds    = new bytes32[](markets.length);
        _report.marketSeeded = new bool[](markets.length);

        for (uint256 i; i < markets.length; ++i) {
            _checkFactoryOracle(ORACLE_FACTORY, markets[i].oracle);

            _report.marketIds[i]    = _marketId(marketParams[i]);
            _report.marketSeeded[i] = _createAndSeedMarket(
                MORPHO, marketParams[i], MARKET_SEED_SUPPLY, MARKET_SEED_BORROW, MARKET_SEED_COLLATERAL_VALUE
            );
        }

        // Step 2: Vault, with the payload as owner, and its adapter

        address vault   = _createVault(VAULT_FACTORY, ASSET, VAULT_SALT);
        address adapter = _createAdapter(ADAPTER_FACTORY, vault, IRM);

        _report.vault   = vault;
        _report.adapter = adapter;

        // Step 3: Owner settings

        IVaultV2Like(vault).setCurator(address(this));
        IVaultV2Like(vault).setName(VAULT_NAME);
        IVaultV2Like(vault).setSymbol(VAULT_SYMBOL);

        // Step 4: Curator settings, every timelock at 0

        _setAdapterRegistry(vault, ADAPTER_REGISTRY);
        _addAdapter(vault, adapter);

        _addAllocator(vault, ALLOCATOR_SENTORA_SAFE);
        _addAllocator(vault, ALLOCATOR_SENTORA_EOA);
        _addAllocator(vault, address(this));  // for `setMaxRate`; `_handOver` removes it

        _setPerformanceFee(vault, PERFORMANCE_FEE, PERFORMANCE_FEE_RECIPIENT);
        _setManagementFee(vault,  MANAGEMENT_FEE,  MANAGEMENT_FEE_RECIPIENT);

        _setForceDeallocatePenalty(vault, adapter, FORCE_DEALLOCATE_PENALTY);

        _setAdapterCaps(vault, adapter, ADAPTER_ABSOLUTE_CAP);

        for (uint256 i; i < markets.length; ++i) {
            _setMarketCaps(vault, adapter, marketParams[i], markets[i].cap);
        }

        // Step 5: Allocator settings. No liquidity adapter: deposits stay idle until allocated.

        IVaultV2Like(vault).setMaxRate(MAX_RATE);

        // Step 6: Vault seed, the PYUSD left after the market seeds

        _seedVault(vault, VAULT_SEED_MIN_ASSETS);

        // Step 7: Timelocks and abdications

        _lockAdapter(adapter, TIMELOCK_SHORT, TIMELOCK_LONG);
        _lockVault(vault,     TIMELOCK_SHORT, TIMELOCK_LONG);

        // Step 8: Sentinels, then hand over, owner last

        IVaultV2Like(vault).setIsSentinel(SENTINEL_SOTER_GOVOPS, true);
        IVaultV2Like(vault).setIsSentinel(SENTINEL_SOTER,        true);
        IVaultV2Like(vault).setIsSentinel(SENTINEL_SENTORA,      true);
        IVaultV2Like(vault).setIsSentinel(SENTINEL_SPARK,        true);

        _handOver(vault, adapter, CURATOR, OWNER);
    }

    function report() external view returns (Report memory) {
        return _report;
    }

}
