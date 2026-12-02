// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IBeacon }                 from "../../../lib/diamond-pau/src/interfaces/IBeacon.sol";
import { IEnumerableIntegrations } from "../../../lib/diamond-pau/src/interfaces/IEnumerableIntegrations.sol";

import { BeaconConfig } from "../../../lib/diamond-pau/src/libraries/BeaconConfig.sol";

import { Arbitrum } from "../../../lib/spark-address-registry/src/Arbitrum.sol";

import { DeploymentTestBase } from "../../TestBase.t.sol";

import { ArbitrumSparkBeaconPayload } from "./ArbitrumSparkBeaconPayload.sol";

abstract contract ArbitrumSparkBeaconPayloadTestBase is DeploymentTestBase {

    uint256 internal constant INTEGRATION_COUNT = 7;

    address internal beacon;

    function setUp() public virtual {
        vm.createSelectFork(getChain("arbitrum_one").rpcUrl);

        deploymentPayload = address(new ArbitrumSparkBeaconPayload());

        ArbitrumSparkBeaconPayload.Report memory report
            = ArbitrumSparkBeaconPayload(deploymentPayload).report();

        beacon = report.beacon;

        vm.label(deploymentPayload,             "deploymentPayload");
        vm.label(beacon,                        "beacon");
        vm.label(Arbitrum.SPARK_EXECUTOR,       "beacon.admin");
        vm.label(Arbitrum.AAVE_FACET,           "aaveFacet");
        vm.label(Arbitrum.CCTP_FACET,           "cctpFacet");
        vm.label(Arbitrum.ERC4626_FACET,        "erc4626Facet");
        vm.label(Arbitrum.LAYER_ZERO_FACET,     "layerZeroFacet");
        vm.label(Arbitrum.SPARK_VAULT_FACET,    "sparkVaultFacet");
        vm.label(Arbitrum.TRANSFER_ASSET_FACET, "transferAssetFacet");
        vm.label(Arbitrum.UNISWAP_V4_FACET,     "uniswapV4Facet");
    }

    /**********************************************************************************************/
    /*** Helper Functions                                                                       ***/
    /**********************************************************************************************/

    // Integrations in the order the deploymentPayload configures them.
    function _expectedIntegrations()
        internal pure returns (IEnumerableIntegrations.Integration[] memory integrations)
    {
        integrations = new IEnumerableIntegrations.Integration[](INTEGRATION_COUNT);

        integrations[0] = BeaconConfig.buildAaveIntegration(Arbitrum.AAVE_FACET);
        integrations[1] = BeaconConfig.buildCCTPIntegration(Arbitrum.CCTP_FACET);
        integrations[2] = BeaconConfig.buildERC4626Integration(Arbitrum.ERC4626_FACET);
        integrations[3] = BeaconConfig.buildLayerZeroIntegration(Arbitrum.LAYER_ZERO_FACET);
        integrations[4] = BeaconConfig.buildSparkVaultIntegration(Arbitrum.SPARK_VAULT_FACET);
        integrations[5] = BeaconConfig.buildTransferAssetIntegration(Arbitrum.TRANSFER_ASSET_FACET);
        integrations[6] = BeaconConfig.buildUniswapV4Integration(Arbitrum.UNISWAP_V4_FACET);
    }

}

contract ArbitrumSparkBeaconPayloadTest_Payload is ArbitrumSparkBeaconPayloadTestBase {

    function test_deploymentPayload_invalidChainId() external {
        vm.chainId(1);

        vm.expectRevert("ArbitrumSparkBeaconPayload/invalid-chain-id");
        new ArbitrumSparkBeaconPayload();
    }

    function test_deploymentPayload_holdsNoRoles() external view {
        assertEq(IBeacon(beacon).hasRole(DEFAULT_ADMIN_ROLE, deploymentPayload), false);
    }

}

contract ArbitrumSparkBeaconPayloadTest_Beacon is ArbitrumSparkBeaconPayloadTestBase {

    function test_beacon_roles() external view {
        _assertOnlyMember(beacon, DEFAULT_ADMIN_ROLE, Arbitrum.SPARK_EXECUTOR);
        _assertRoleAdmin(beacon,  DEFAULT_ADMIN_ROLE, DEFAULT_ADMIN_ROLE);

        assertEq(IBeacon(beacon).hasRole(DEFAULT_ADMIN_ROLE, deploymentPayload), false);
    }

    function test_beacon_integrations() external {
        IEnumerableIntegrations.Integration[] memory expected = _expectedIntegrations();
        IEnumerableIntegrations.Integration[] memory actual   = IBeacon(beacon).integrations();

        assertEq(actual.length, expected.length);

        for (uint256 i; i < expected.length; ++i) {
            assertEq(actual[i].id,                  expected[i].id);
            assertEq(actual[i].config.facet,        expected[i].config.facet);
            assertEq(actual[i].config.wires.length, expected[i].config.wires.length);

            _assertIntegrationWired(beacon, expected[i]);

            address facet = actual[i].config.facet;

            // Every wired delegate selector must be implemented by the facet it dispatches to.
            for (uint256 j; j < actual[i].config.wires.length; ++j) {
                bytes4 delegateSelector = actual[i].config.wires[j].delegateSelector;

                assertTrue(
                    _hasSelector(facet, delegateSelector, Arbitrum.PAU_ACCESS_CONTROLS),
                    string.concat(vm.toString(facet), ": missing delegate selector ", vm.toString(abi.encodePacked(delegateSelector)))
                );
            }
        }
    }

}
