// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";

import { MorphoVaultV2DeployBase } from "../../MorphoVaultV2DeployBase.sol";

import { EthereumSentoraSparkPYUSDVaultPayload } from "./EthereumSentoraSparkPYUSDVaultPayload.sol";

// Funds the payload's CREATE2 address, then deploys it. Broadcast with --slow.
contract Deploy is MorphoVaultV2DeployBase {

    bytes32 internal constant SALT = keccak256("spark.eth.sentoraSparkPYUSDVaultPayload");

    /**
     * @dev Sent to the payload's address before it is deployed: several times what the seeds need
     *      at December 2026 prices, so prices can move before inclusion. The payload uses exactly
     *      what each seed needs and refunds the rest to its REFUND_RECIPIENT.
     */
    function funding() public pure returns (address[] memory tokens, uint256[] memory amounts) {
        tokens  = new address[](5);
        amounts = new uint256[](5);

        ( tokens[0], amounts[0] ) = ( Ethereum.PYUSD, 5e6      );  // 1 per market supply and 1 for the vault seed; each seed borrow returns 0.9
        ( tokens[1], amounts[1] ) = ( Ethereum.WETH,  0.005e18 );  // 1.8 PYUSD of collateral is about 0.00125 WETH
        ( tokens[2], amounts[2] ) = ( Ethereum.WBTC,  15_000   );  // about 3,850 sats
        ( tokens[3], amounts[3] ) = ( Ethereum.CBBTC, 15_000   );  // about 3,850 sats
        ( tokens[4], amounts[4] ) = ( Ethereum.WEETH, 0.005e18 );  // about 0.0011 weETH
    }

    function _deployPayload() internal override returns (address) {
        ( address[] memory tokens, uint256[] memory amounts ) = funding();

        return _fundAndDeploy(type(EthereumSentoraSparkPYUSDVaultPayload).creationCode, SALT, tokens, amounts);
    }

    function _getOutputPath() internal pure override returns (string memory) {
        return "/src/deployments/20261201-mainnet-sentora-spark-pyusd-vault/deployments.json";
    }

}
