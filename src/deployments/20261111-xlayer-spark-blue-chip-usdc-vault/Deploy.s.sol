// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { MorphoVaultV2DeployBase } from "../../MorphoVaultV2DeployBase.sol";

import { XLayerSparkBlueChipUSDCVaultPayload } from "./XLayerSparkBlueChipUSDCVaultPayload.sol";

// Funds the payload's CREATE2 address, then deploys it. Broadcast with --slow.
contract Deploy is MorphoVaultV2DeployBase {

    address internal constant XBTC = 0xb7C00000bcDEeF966b20B3D884B98E64d2b06b4f;  // not in spark-address-registry yet

    bytes32 internal constant SALT = keccak256("spark.xlayer.sparkBlueChipUSDCVaultPayload");

    /**
     * @dev Sent to the payload's address before it is deployed: several times what the seeds need
     *      at December 2026 prices, so prices can move before inclusion. The payload uses exactly
     *      what each seed needs and refunds the rest to its REFUND_RECIPIENT.
     */
    function funding() public pure returns (address[] memory tokens, uint256[] memory amounts) {
        tokens  = new address[](3);
        amounts = new uint256[](3);

        ( tokens[0], amounts[0] ) = ( XLayer.USDC, 10e6   );  // 1 per market supply, 1 for the vault seed and about 1.8 minted into spUSDC
        ( tokens[1], amounts[1] ) = ( XBTC,        15_000 );  // about 3,850 sats
        ( tokens[2], amounts[2] ) = ( XLayer.USDG, 5e6    );  // about 1.8 minted into spUSDG
    }

    function _deployPayload() internal override returns (address) {
        ( address[] memory tokens, uint256[] memory amounts ) = funding();

        return _fundAndDeploy(type(XLayerSparkBlueChipUSDCVaultPayload).creationCode, SALT, tokens, amounts);
    }

    function _getOutputPath() internal pure override returns (string memory) {
        return "/src/deployments/20261111-xlayer-spark-blue-chip-usdc-vault/deployments.json";
    }

}
