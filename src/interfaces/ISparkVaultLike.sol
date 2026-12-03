// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

interface ISparkVaultLike {

    function SETTER_ROLE() external view returns (bytes32);

    function TAKER_ROLE() external view returns (bytes32);

    function asset() external view returns (address);

    function balanceOf(address account) external view returns (uint256);

    function chi() external view returns (uint192);

    function convertToAssets(uint256 shares) external view returns (uint256);

    function decimals() external view returns (uint8);

    function deposit(uint256 assets, address receiver) external returns (uint256 shares);

    function depositCap() external view returns (uint256);

    function grantRole(bytes32 role, address account) external;

    function initialize(address asset, string memory name, string memory symbol, address admin) external;

    function hasRole(bytes32 role, address account) external view returns (bool);

    function maxVsr() external view returns (uint256);

    function minVsr() external view returns (uint256);

    function name() external view returns (string memory);

    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets);

    function rho() external view returns (uint64);

    function setDepositCap(uint256 newCap) external;

    function setVsr(uint256 newVsr) external;

    function setVsrBounds(uint256 minVsr, uint256 maxVsr) external;

    function symbol() external view returns (string memory);

    function totalAssets() external view returns (uint256);

    function totalSupply() external view returns (uint256);

    function version() external view returns (string memory);

    function vsr() external view returns (uint256);

}
