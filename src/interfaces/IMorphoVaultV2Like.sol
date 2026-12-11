// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

// Minimal interfaces for Morpho Vault V2 and the Morpho Market V1 adapter V2, from morpho-org/vault-v2
// (src/VaultV2.sol, src/adapters/MorphoMarketV1AdapterV2.sol and their factories).

interface IVaultV2FactoryLike {

    function createVaultV2(address owner, address asset, bytes32 salt) external returns (address vault);

    function isVaultV2(address account) external view returns (bool);

    function vaultV2(address owner, address asset, bytes32 salt) external view returns (address vault);

}

interface IMorphoMarketV1AdapterV2FactoryLike {

    function createMorphoMarketV1AdapterV2(address parentVault) external returns (address adapter);

    function isMorphoMarketV1AdapterV2(address account) external view returns (bool);

}

interface IAdapterRegistryLike {

    function isInRegistry(address account) external view returns (bool);

}

interface IVaultV2Like {

    // Owner

    function setCurator(address newCurator) external;

    function setIsSentinel(address account, bool newIsSentinel) external;

    function setName(string memory newName) external;

    function setOwner(address newOwner) external;

    function setSymbol(string memory newSymbol) external;

    // Curator, timelocked

    function submit(bytes calldata data) external;

    function revoke(bytes calldata data) external;

    function abdicate(bytes4 selector) external;

    function addAdapter(address account) external;

    function increaseAbsoluteCap(bytes memory idData, uint256 newAbsoluteCap) external;

    function increaseRelativeCap(bytes memory idData, uint256 newRelativeCap) external;

    function increaseTimelock(bytes4 selector, uint256 newDuration) external;

    function removeAdapter(address account) external;

    function setAdapterRegistry(address newAdapterRegistry) external;

    function setForceDeallocatePenalty(address adapter, uint256 newForceDeallocatePenalty) external;

    function setIsAllocator(address account, bool newIsAllocator) external;

    function setManagementFee(uint256 newManagementFee) external;

    function setManagementFeeRecipient(address newManagementFeeRecipient) external;

    function setPerformanceFee(uint256 newPerformanceFee) external;

    function setPerformanceFeeRecipient(address newPerformanceFeeRecipient) external;

    function setReceiveAssetsGate(address newReceiveAssetsGate) external;

    function setReceiveSharesGate(address newReceiveSharesGate) external;

    function setSendAssetsGate(address newSendAssetsGate) external;

    function setSendSharesGate(address newSendSharesGate) external;

    // Curator or sentinel, not timelocked

    function decreaseAbsoluteCap(bytes memory idData, uint256 newAbsoluteCap) external;

    // Allocator

    function allocate(address adapter, bytes memory data, uint256 assets) external;

    function setLiquidityAdapterAndData(address newLiquidityAdapter, bytes memory newLiquidityData) external;

    function setMaxRate(uint256 newMaxRate) external;

    // Users

    function deposit(uint256 assets, address onBehalf) external returns (uint256 shares);

    function withdraw(uint256 assets, address receiver, address onBehalf) external returns (uint256 shares);

    // Views

    function abdicated(bytes4 selector) external view returns (bool);

    function absoluteCap(bytes32 id) external view returns (uint256);

    function adapterRegistry() external view returns (address);

    function adapters(uint256 index) external view returns (address);

    function adaptersLength() external view returns (uint256);

    function allocation(bytes32 id) external view returns (uint256);

    function asset() external view returns (address);

    function balanceOf(address account) external view returns (uint256);

    function convertToAssets(uint256 shares) external view returns (uint256);

    function curator() external view returns (address);

    function decimals() external view returns (uint8);

    function executableAt(bytes memory data) external view returns (uint256);

    function forceDeallocatePenalty(address adapter) external view returns (uint256);

    function isAllocator(address account) external view returns (bool);

    function isSentinel(address account) external view returns (bool);

    function liquidityAdapter() external view returns (address);

    function managementFee() external view returns (uint96);

    function managementFeeRecipient() external view returns (address);

    function maxRate() external view returns (uint64);

    function name() external view returns (string memory);

    function owner() external view returns (address);

    function performanceFee() external view returns (uint96);

    function performanceFeeRecipient() external view returns (address);

    function receiveAssetsGate() external view returns (address);

    function receiveSharesGate() external view returns (address);

    function relativeCap(bytes32 id) external view returns (uint256);

    function sendAssetsGate() external view returns (address);

    function sendSharesGate() external view returns (address);

    function symbol() external view returns (string memory);

    function timelock(bytes4 selector) external view returns (uint256);

    function totalAssets() external view returns (uint256);

    function totalSupply() external view returns (uint256);

}

interface IMorphoMarketV1AdapterV2Like {

    // Curator of the parent vault, timelocked

    function submit(bytes calldata data) external;

    function abdicate(bytes4 selector) external;

    function burnShares(bytes32 marketId) external;

    function increaseTimelock(bytes4 selector, uint256 newDuration) external;

    function setSkimRecipient(address newSkimRecipient) external;

    // Views

    function abdicated(bytes4 selector) external view returns (bool);

    function adaptiveCurveIrm() external view returns (address);

    function morpho() external view returns (address);

    function parentVault() external view returns (address);

    function skimRecipient() external view returns (address);

    function timelock(bytes4 selector) external view returns (uint256);

}
