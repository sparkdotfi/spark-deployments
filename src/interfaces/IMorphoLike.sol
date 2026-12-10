// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

// Minimal interfaces for Morpho Blue (Morpho Market V1) and its Chainlink oracle factory, from
// morpho-org/morpho-blue and morpho-org/morpho-blue-oracles.

struct MarketParams {
    address loanToken;
    address collateralToken;
    address oracle;
    address irm;
    uint256 lltv;
}

interface IMorphoLike {

    function borrow(
        MarketParams memory marketParams,
        uint256              assets,
        uint256              shares,
        address              onBehalf,
        address              receiver
    ) external returns (uint256 assetsBorrowed, uint256 sharesBorrowed);

    function createMarket(MarketParams memory marketParams) external;

    function supply(
        MarketParams memory marketParams,
        uint256              assets,
        uint256              shares,
        address              onBehalf,
        bytes memory         data
    ) external returns (uint256 assetsSupplied, uint256 sharesSupplied);

    function supplyCollateral(
        MarketParams memory marketParams,
        uint256              assets,
        address              onBehalf,
        bytes memory         data
    ) external;

    function isIrmEnabled(address irm) external view returns (bool);

    function isLltvEnabled(uint256 lltv) external view returns (bool);

    function market(bytes32 id)
        external view
        returns (
            uint128 totalSupplyAssets,
            uint128 totalSupplyShares,
            uint128 totalBorrowAssets,
            uint128 totalBorrowShares,
            uint128 lastUpdate,
            uint128 fee
        );

    function position(bytes32 id, address account)
        external view
        returns (uint256 supplyShares, uint128 borrowShares, uint128 collateral);

}

interface IMorphoOracleLike {

    function price() external view returns (uint256);

}

interface IMorphoChainlinkOracleV2Like is IMorphoOracleLike {

    function BASE_FEED_1() external view returns (address);

    function BASE_FEED_2() external view returns (address);

    function BASE_VAULT() external view returns (address);

    function BASE_VAULT_CONVERSION_SAMPLE() external view returns (uint256);

    function QUOTE_FEED_1() external view returns (address);

    function QUOTE_FEED_2() external view returns (address);

    function QUOTE_VAULT() external view returns (address);

    function QUOTE_VAULT_CONVERSION_SAMPLE() external view returns (uint256);

    function SCALE_FACTOR() external view returns (uint256);

}

interface IMorphoChainlinkOracleV2FactoryLike {

    function createMorphoChainlinkOracleV2(
        address baseVault,
        uint256 baseVaultConversionSample,
        address baseFeed1,
        address baseFeed2,
        uint256 baseTokenDecimals,
        address quoteVault,
        uint256 quoteVaultConversionSample,
        address quoteFeed1,
        address quoteFeed2,
        uint256 quoteTokenDecimals,
        bytes32 salt
    ) external returns (address oracle);

    function isMorphoChainlinkOracleV2(address oracle) external view returns (bool);

}
