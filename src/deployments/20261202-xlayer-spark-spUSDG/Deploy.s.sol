// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { DeployBase } from "../../DeployBase.sol";

import { XLayerSparkSpUSDGPayload } from "./XLayerSparkSpUSDGPayload.sol";

interface IERC20Like {

    function balanceOf(address account) external view returns (uint256);

    function transfer(address to, uint256 amount) external returns (bool);

}

contract Deploy is DeployBase {

    bytes32 internal constant SALT = keccak256("spark.xlayer.spUSDGPayload");

    uint256 internal constant SEED_AMOUNT = 1e6;

    function _deployPayload() internal override returns (address payload) {
        // The payload seeds spUSDG from USDG held at its own address, so the deployer funds the
        // address the payload will be deployed at before deploying it.
        address predicted = vm.computeCreate2Address(SALT, keccak256(type(XLayerSparkSpUSDGPayload).creationCode));

        require(IERC20Like(XLayer.USDG).balanceOf(msg.sender) >= SEED_AMOUNT, "Deploy/deployer-missing-seed");

        require(IERC20Like(XLayer.USDG).transfer(predicted, SEED_AMOUNT), "Deploy/seed-transfer-failed");

        payload = address(new XLayerSparkSpUSDGPayload{ salt: SALT }());

        require(payload == predicted, "Deploy/unexpected-payload-address");
    }

    function _getOutputPath() internal pure override returns (string memory) {
        return "/src/deployments/20261202-xlayer-spark-spUSDG/deployments.json";
    }

}
