// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { MorphoVaultV2DeployBase } from "../../MorphoVaultV2DeployBase.sol";

import { XLayerSparkSpUSDGMarketPayload } from "./XLayerSparkSpUSDGMarketPayload.sol";

// Funds the payload's CREATE2 address, then deploys it. Broadcast with --slow.
contract Deploy is MorphoVaultV2DeployBase {

    bytes32 internal constant SALT = keccak256("spark.xlayer.sparkSpUSDGMarketPayload");

    /**
     * @dev Sent to the payload's address before it is deployed: several times what the seeds need
     *      at December 2026 prices, so prices can move before inclusion. The payload uses exactly
     *      what each seed needs and refunds the rest to its REFUND_RECIPIENT.
     */
    function funding() public pure returns (address[] memory tokens, uint256[] memory amounts) {
        tokens  = new address[](2);
        amounts = new uint256[](2);

        ( tokens[0], amounts[0] ) = ( XLayer.USDC, 5e6 );  // 1 for the market supply
        ( tokens[1], amounts[1] ) = ( XLayer.USDG, 5e6 );  // about 1.8 minted into spUSDG
    }

    function _deployPayload() internal override returns (address) {
        ( address[] memory tokens, uint256[] memory amounts ) = funding();

        return _fundAndDeploy(type(XLayerSparkSpUSDGMarketPayload).creationCode, SALT, tokens, amounts);
    }

    function _getOutputPath() internal pure override returns (string memory) {
        return "/src/deployments/20261205-xlayer-spark-spusdg-market/deployments.json";
    }

}
