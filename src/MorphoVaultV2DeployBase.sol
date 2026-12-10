// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { DeployBase } from "./DeployBase.sol";

interface IERC20TransferLike {

    function balanceOf(address account) external view returns (uint256);

    function transfer(address to, uint256 amount) external returns (bool);

}

/**
 * @dev Deploy-script helper for one-shot Morpho Vault V2 payloads that pay their seeds from tokens
 *      held at their own address. Broadcast with --slow so the funding transfers land before the
 *      deployment. If the deployment reverts, the funds stay at an address with no code: fix the
 *      cause and rerun, and the transfers then top up only what is missing.
 */
abstract contract MorphoVaultV2DeployBase is DeployBase {

    /**
     * @dev Transfers `amounts` of `tokens` from the broadcaster to the payload's CREATE2 address,
     *      then deploys `creationCode` there through the deterministic CREATE2 factory. A token may
     *      appear more than once: its amounts are summed.
     */
    function _fundAndDeploy(
        bytes     memory creationCode,
        bytes32          salt,
        address[] memory tokens,
        uint256[] memory amounts
    )
        internal returns (address payload)
    {
        require(CREATE2_FACTORY.code.length != 0, "MorphoVaultV2DeployBase/no-create2-factory");

        payload = vm.computeCreate2Address(salt, keccak256(creationCode));

        for (uint256 i; i < tokens.length; ++i) {
            if (_seenBefore(tokens, i)) continue;

            uint256 total;

            for (uint256 j = i; j < tokens.length; ++j) {
                if (tokens[j] == tokens[i]) total += amounts[j];
            }

            uint256 held = IERC20TransferLike(tokens[i]).balanceOf(payload);

            if (total <= held) continue;

            require(
                IERC20TransferLike(tokens[i]).transfer(payload, total - held),
                "MorphoVaultV2DeployBase/seed-transfer-failed"
            );
        }

        ( bool success, ) = CREATE2_FACTORY.call(abi.encodePacked(salt, creationCode));

        require(success && payload.code.length != 0, "MorphoVaultV2DeployBase/deployment-failed");
    }

    function _seenBefore(address[] memory tokens, uint256 index) private pure returns (bool) {
        for (uint256 i; i < index; ++i) {
            if (tokens[i] == tokens[index]) return true;
        }

        return false;
    }

}
