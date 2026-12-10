// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { MorphoVaultV2DeployBase } from "../../MorphoVaultV2DeployBase.sol";

import { XLayerSparkBlueChipUSDCVaultConfig, XLayerSparkBlueChipUSDCVaultPayload } from "./XLayerSparkBlueChipUSDCVaultPayload.sol";

// Funds the payload's CREATE2 address with the seeds, then deploys it. Broadcast with --slow.
contract Deploy is MorphoVaultV2DeployBase, XLayerSparkBlueChipUSDCVaultConfig {

    bytes32 internal constant SALT = keccak256("spark.xlayer.sparkBlueChipUSDCVaultPayload");

    // Extra collateral over the oracle minimum, for price moves before inclusion.
    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;  // 10%

    function _deployPayload() internal override returns (address) {
        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        return _fundAndDeploy(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode, SALT, tokens, amounts);
    }

    function _getOutputPath() internal pure override returns (string memory) {
        return "/src/deployments/20261111-xlayer-spark-blue-chip-usdc-vault/deployments.json";
    }

}
