// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    IMorphoChainlinkOracleV2FactoryLike,
    IMorphoChainlinkOracleV2Like,
    IMorphoLike,
    IMorphoOracleLike,
    MarketParams
} from "./interfaces/IMorphoLike.sol";

import { IMorphoMarketV1AdapterV2Like, IVaultV2Like } from "./interfaces/IMorphoVaultV2Like.sol";

interface IERC20MinimalLike {

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

}

interface IERC4626MinimalLike {

    function asset() external view returns (address);

    function convertToAssets(uint256 shares) external view returns (uint256);

    function deposit(uint256 assets, address receiver) external returns (uint256 shares);

}

/**
 * @title  MorphoVaultV2PayloadBase
 * @notice Helpers for one-shot payloads that create and configure a Morpho Vault V2 with a Morpho
 *         Market V1 adapter V2, and the Morpho Blue markets it lends to, in their constructor.
 * @dev    A new VaultV2 and adapter start with every timelock at 0. While the payload is owner and
 *         curator, a curator change is `submit(data)` followed by the call itself, in the same
 *         transaction. Raising the timelocks is the last configuration step, before the handover.
 */
abstract contract MorphoVaultV2PayloadBase {

    /**********************************************************************************************/
    /*** Constants                                                                              ***/
    /**********************************************************************************************/

    address internal constant DEAD = 0x000000000000000000000000000000000000dEaD;

    uint256 internal constant WAD = 1e18;

    // Morpho Blue prices collateral in loan tokens scaled by 1e36.
    uint256 internal constant ORACLE_PRICE_SCALE = 1e36;

    /**********************************************************************************************/
    /*** Timelocked calls                                                                       ***/
    /**********************************************************************************************/

    // Requires the timelock of `data`'s selector to be 0 and this contract to be the curator.
    function _submitAndExecute(address vault, bytes memory data) internal {
        IVaultV2Like(vault).submit(data);
        _call(vault, data);
    }

    // Requires the adapter timelock of `data`'s selector to be 0 and this contract to be the parent
    // vault's curator.
    function _submitAndExecuteOnAdapter(address adapter, bytes memory data) internal {
        IMorphoMarketV1AdapterV2Like(adapter).submit(data);
        _call(adapter, data);
    }

    function _call(address target, bytes memory data) private {
        ( bool success, bytes memory returnData ) = target.call(data);

        if (!success) {
            assembly ("memory-safe") {
                revert(add(returnData, 32), mload(returnData))
            }
        }
    }

    /**********************************************************************************************/
    /*** Cap ids                                                                                ***/
    /**********************************************************************************************/

    // The id data the Morpho Market V1 adapter V2 returns for an allocation (adapter `ids`).

    function _adapterIdData(address adapter) internal pure returns (bytes memory) {
        return abi.encode("this", adapter);
    }

    function _collateralIdData(address collateralToken) internal pure returns (bytes memory) {
        return abi.encode("collateralToken", collateralToken);
    }

    function _marketIdData(address adapter, MarketParams memory marketParams) internal pure returns (bytes memory) {
        return abi.encode("this/marketParams", adapter, marketParams);
    }

    function _marketId(MarketParams memory marketParams) internal pure returns (bytes32) {
        return keccak256(abi.encode(marketParams));
    }

    /**********************************************************************************************/
    /*** Markets                                                                                ***/
    /**********************************************************************************************/

    /**
     * @dev Creates `marketParams` on Morpho Blue if it does not exist. If it has no supply, seeds it:
     *      supplies `supplyAssets` on behalf of `DEAD`, posts this contract's whole balance of the
     *      collateral token (at least `collateralValue` worth, in loan tokens, at the oracle price)
     *      and borrows `borrowAssets` to this contract. The borrow gives the market a utilization,
     *      so the AdaptiveCurveIrm rate does not decay from an empty market. The seed position stays
     *      with this contract, which holds no role afterwards.
     *      A market that already has supply is used as it is, so a market created or seeded by
     *      someone else beforehand cannot block the payload.
     * @return seeded Whether this call seeded the market.
     */
    function _createAndSeedMarket(
        address             morpho,
        MarketParams memory marketParams,
        uint256             supplyAssets,
        uint256             borrowAssets,
        uint256             collateralValue
    )
        internal returns (bool seeded)
    {
        bytes32 id = _marketId(marketParams);

        ( uint128 totalSupplyAssets,,,, uint128 lastUpdate, ) = IMorphoLike(morpho).market(id);

        if (lastUpdate == 0) IMorphoLike(morpho).createMarket(marketParams);

        if (totalSupplyAssets != 0) return false;

        _approve(marketParams.loanToken, morpho, supplyAssets);
        IMorphoLike(morpho).supply(marketParams, supplyAssets, 0, DEAD, "");

        uint256 collateral    = IERC20MinimalLike(marketParams.collateralToken).balanceOf(address(this));
        uint256 minCollateral = _collateralFor(marketParams.oracle, collateralValue);

        require(collateral >= minCollateral, "MorphoVaultV2PayloadBase/seed-collateral-not-funded");

        _approve(marketParams.collateralToken, morpho, collateral);
        IMorphoLike(morpho).supplyCollateral(marketParams, collateral, address(this), "");
        IMorphoLike(morpho).borrow(marketParams, borrowAssets, 0, address(this), address(this));

        return true;
    }

    // Collateral worth `value` loan tokens at the oracle price, rounded up.
    function _collateralFor(address oracle, uint256 value) internal view returns (uint256) {
        uint256 price = IMorphoOracleLike(oracle).price();

        return (value * ORACLE_PRICE_SCALE + price - 1) / price;
    }

    /**********************************************************************************************/
    /*** Oracles                                                                                ***/
    /**********************************************************************************************/

    /**
     * @dev Returns `expected`, creating it through the Morpho Chainlink oracle factory if it has no
     *      code yet. The factory deploys with CREATE2 from its own address, so the oracle's address
     *      depends only on the inputs and the salt, not on the caller: anyone creating it first
     *      with the same inputs leaves the same oracle, which is then reused.
     */
    function _getOrCreateVaultOracle(
        address oracleFactory,
        address expected,
        address baseVault,
        uint256 conversionSample,
        uint256 baseTokenDecimals,
        uint256 quoteTokenDecimals,
        bytes32 salt
    )
        internal returns (address oracle)
    {
        if (expected.code.length != 0) return expected;

        oracle = IMorphoChainlinkOracleV2FactoryLike(oracleFactory).createMorphoChainlinkOracleV2(
            baseVault, conversionSample, address(0), address(0), baseTokenDecimals,
            address(0), 1,               address(0), address(0), quoteTokenDecimals,
            salt
        );

        require(oracle == expected, "MorphoVaultV2PayloadBase/unexpected-oracle-address");
    }

    /**
     * @dev Requires `oracle` to be factory-made (so immutable) and to price `baseVault` shares by
     *      `convertToAssets` alone, with no feeds: the vault's asset is read 1:1 as the loan token.
     *      Assumes the vault's asset and the loan token have the same decimals.
     */
    function _checkVaultOracle(address oracleFactory, address oracle, address baseVault, uint256 conversionSample)
        internal view
    {
        IMorphoChainlinkOracleV2Like oracle_ = IMorphoChainlinkOracleV2Like(oracle);

        require(
            IMorphoChainlinkOracleV2FactoryLike(oracleFactory).isMorphoChainlinkOracleV2(oracle),
            "MorphoVaultV2PayloadBase/oracle-not-from-factory"
        );

        require(oracle_.BASE_VAULT()                    == baseVault,        "MorphoVaultV2PayloadBase/oracle-base-vault");
        require(oracle_.BASE_VAULT_CONVERSION_SAMPLE()  == conversionSample, "MorphoVaultV2PayloadBase/oracle-conversion-sample");
        require(oracle_.QUOTE_VAULT()                   == address(0),       "MorphoVaultV2PayloadBase/oracle-quote-vault");
        require(oracle_.QUOTE_VAULT_CONVERSION_SAMPLE() == 1,                "MorphoVaultV2PayloadBase/oracle-quote-sample");

        require(
            oracle_.BASE_FEED_1()  == address(0) && oracle_.BASE_FEED_2()  == address(0) &&
            oracle_.QUOTE_FEED_1() == address(0) && oracle_.QUOTE_FEED_2() == address(0),
            "MorphoVaultV2PayloadBase/oracle-feeds"
        );

        require(oracle_.SCALE_FACTOR() == ORACLE_PRICE_SCALE / conversionSample, "MorphoVaultV2PayloadBase/oracle-scale");

        require(
            oracle_.price() == oracle_.SCALE_FACTOR() * IERC4626MinimalLike(baseVault).convertToAssets(conversionSample),
            "MorphoVaultV2PayloadBase/oracle-price"
        );
    }

    /**********************************************************************************************/
    /*** Tokens                                                                                 ***/
    /**********************************************************************************************/

    // Deposits this contract's whole balance of `vault`'s asset into `vault`, if it has any.
    function _depositAllInto(address vault) internal {
        address asset   = IERC4626MinimalLike(vault).asset();
        uint256 balance = IERC20MinimalLike(asset).balanceOf(address(this));

        if (balance == 0) return;

        _approve(asset, vault, balance);
        IERC4626MinimalLike(vault).deposit(balance, address(this));
    }

    // Tolerates tokens that return nothing from `approve`.
    function _approve(address token, address spender, uint256 amount) internal {
        ( bool success, bytes memory returnData ) =
            token.call(abi.encodeCall(IERC20MinimalLike.approve, (spender, amount)));

        require(
            success && (returnData.length == 0 || abi.decode(returnData, (bool))),
            "MorphoVaultV2PayloadBase/approve-failed"
        );
    }

}
