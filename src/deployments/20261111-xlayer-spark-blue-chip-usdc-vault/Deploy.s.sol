// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { DeployBase } from "../../DeployBase.sol";

import {
    XLayerSparkBlueChipUSDCVaultConfig,
    XLayerSparkBlueChipUSDCVaultPayload
} from "./XLayerSparkBlueChipUSDCVaultPayload.sol";

interface IERC20Like {

    function balanceOf(address account) external view returns (uint256);

    function transfer(address to, uint256 amount) external returns (bool);

}

/**
 * @dev Funds the payload's deterministic address with the seeds, then deploys it. Broadcast with
 *      --slow so the funding transfers land before the deployment. If the deployment reverts, the
 *      funds stay at an address with no code: fix the cause and rerun; the transfers then top up
 *      only what is missing.
 */
contract Deploy is DeployBase, XLayerSparkBlueChipUSDCVaultConfig {

    bytes32 internal constant SALT = keccak256("spark.xlayer.sparkBlueChipUSDCVaultPayload");

    // Extra collateral over the oracle minimum. The payload posts all the collateral it holds, so
    // the buffer only overcollateralizes the seed borrows.
    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;  // 10%

    function _deployPayload() internal override returns (address payload) {
        address predicted = vm.computeCreate2Address(SALT, keccak256(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode));

        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        // A token can appear more than once (spUSDC's asset is USDC): fund the total per token.
        for (uint256 i; i < tokens.length; ++i) {
            uint256 total;

            for (uint256 j; j < tokens.length; ++j) {
                if (tokens[j] == tokens[i]) {
                    if (j < i) { total = type(uint256).max; break; }  // funded at its first occurrence
                    total += amounts[j];
                }
            }

            if (total == type(uint256).max) continue;

            uint256 held = IERC20Like(tokens[i]).balanceOf(predicted);

            if (total <= held) continue;

            require(IERC20Like(tokens[i]).transfer(predicted, total - held), "Deploy/seed-transfer-failed");
        }

        payload = address(new XLayerSparkBlueChipUSDCVaultPayload{ salt: SALT }());

        require(payload == predicted, "Deploy/unexpected-payload-address");
    }

    function _getOutputPath() internal pure override returns (string memory) {
        return "/src/deployments/20261111-xlayer-spark-blue-chip-usdc-vault/deployments.json";
    }

}
