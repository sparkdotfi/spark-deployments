// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { DeployBase } from "../../DeployBase.sol";

import {
    EthereumSentoraSparkPYUSDVaultConfig,
    EthereumSentoraSparkPYUSDVaultPayload
} from "./EthereumSentoraSparkPYUSDVaultPayload.sol";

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
contract Deploy is DeployBase, EthereumSentoraSparkPYUSDVaultConfig {

    bytes32 internal constant SALT = keccak256("spark.eth.sentoraSparkPYUSDVaultPayload");

    // Extra collateral over the oracle minimum. The payload posts all the collateral it holds, so
    // the buffer only overcollateralizes the seed borrows.
    uint256 internal constant COLLATERAL_BUFFER_BPS = 1_000;  // 10%

    function _deployPayload() internal override returns (address payload) {
        address predicted = vm.computeCreate2Address(SALT, keccak256(type(EthereumSentoraSparkPYUSDVaultPayload).creationCode));

        ( address[] memory tokens, uint256[] memory amounts ) = _seedFunding(COLLATERAL_BUFFER_BPS);

        for (uint256 i; i < tokens.length; ++i) {
            uint256 held = IERC20Like(tokens[i]).balanceOf(predicted);

            if (amounts[i] <= held) continue;

            require(IERC20Like(tokens[i]).transfer(predicted, amounts[i] - held), "Deploy/seed-transfer-failed");
        }

        payload = address(new EthereumSentoraSparkPYUSDVaultPayload{ salt: SALT }());

        require(payload == predicted, "Deploy/unexpected-payload-address");
    }

    function _getOutputPath() internal pure override returns (string memory) {
        return "/src/deployments/20261201-mainnet-sentora-spark-pyusd-vault/deployments.json";
    }

}
