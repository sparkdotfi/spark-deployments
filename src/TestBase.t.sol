// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../lib/forge-std/src/Test.sol";

import { IAccessControls }         from "../lib/diamond-pau/src/interfaces/IAccessControls.sol";
import { IBeacon }                 from "../lib/diamond-pau/src/interfaces/IBeacon.sol";
import { IController }             from "../lib/diamond-pau/src/interfaces/IController.sol";
import { IEnumerableIntegrations } from "../lib/diamond-pau/src/interfaces/IEnumerableIntegrations.sol";
import { IRateLimits }             from "../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { IAdministeredAgentFactoryLike } from "./interfaces/IAdministeredAgentFactoryLike.sol";
import { IAdministeredAgentLike }        from "./interfaces/IAdministeredAgentLike.sol";

abstract contract DeploymentTestBase is Test {

    bytes32 internal constant DEFAULT_ADMIN_ROLE = 0x00;
    bytes32 internal constant ALLOCATOR_ROLE     = keccak256("ALLOCATOR_ROLE");
    bytes32 internal constant CONTROLLER_ROLE    = keccak256("CONTROLLER");

    // ControllerSharedStorage.SHARED_CONTROLLER_STORAGE_LOCATION, where `accessControls` is the
    // first field. Used by _hasSelector.
    bytes32 internal constant SHARED_CONTROLLER_STORAGE_LOCATION =
        0x77adf60bdbfedf206f8b8310f3d364080b7f61dcc0e46caac13c29bb1eb5cc00;

    address internal deploymentPayload;

    address internal user = makeAddr("user");

    /**********************************************************************************************/
    /*** Helper Functions                                                                       ***/
    /**********************************************************************************************/

    // Returns true if `facet` implements `selector`. Points the facet's shared storage at
    // `accessControls` so access checks revert with data instead of an empty revert.
    function _hasSelector(address facet, bytes4 selector, address accessControls) internal returns (bool) {
        assertGt(facet.code.length, 0, "facet has no code");

        vm.store(facet, SHARED_CONTROLLER_STORAGE_LOCATION, bytes32(uint256(uint160(accessControls))));

        // Pad so the ABI decoder does not empty-revert on missing arguments.
        bytes memory payload = abi.encodePacked(selector, new bytes(1024));

        ( bool success, bytes memory revertData ) = facet.call(payload);

        return success || revertData.length > 0;
    }

    function _callThroughAgents(
        address        caller,
        address        outerAgent,
        address        innerAgent,
        address        target,
        bytes   memory data
    )
        internal
        returns (bytes memory)
    {
        return _callThroughAgents(caller, outerAgent, innerAgent, target, data, 0);
    }

    // Calls `target` as `caller` through outerAgent -> innerAgent, forwarding `value`,
    // and returns the target's return data.
    function _callThroughAgents(
        address        caller,
        address        outerAgent,
        address        innerAgent,
        address        target,
        bytes   memory data,
        uint256        value
    )
        internal
        returns (bytes memory)
    {
        bytes memory innerCall = abi.encodeCall(IAdministeredAgentLike.call, (target, data));

        vm.prank(caller);
        bytes memory result = IAdministeredAgentLike(outerAgent).call{ value: value }(innerAgent, innerCall);

        // The outer agent returns the inner agent's return data, which wraps the target's.
        return abi.decode(result, (bytes));
    }

    /**********************************************************************************************/
    /*** Deployment Assertions                                                                  ***/
    /**********************************************************************************************/

    // Every deployed contract has code and no two addresses are the same.
    function _assertDeployedContracts(address[] memory deployed) internal view {
        for (uint256 i; i < deployed.length; ++i) {
            assertGt(deployed[i].code.length, 0);

            for (uint256 j = i + 1; j < deployed.length; ++j) {
                assertNotEq(deployed[i], deployed[j]);
            }
        }
    }

    // `account` holds none of `roles` on `accessControlled` and no role on any of `agents`.
    function _assertHoldsNoRoles(
        address          account,
        address[] memory accessControlled,
        bytes32[] memory roles,
        address[] memory agents
    )
        internal view
    {
        for (uint256 i; i < accessControlled.length; ++i) {
            for (uint256 j; j < roles.length; ++j) {
                assertEq(IAccessControls(accessControlled[i]).hasRole(roles[j], account), false);
            }
        }

        for (uint256 i; i < agents.length; ++i) {
            IAdministeredAgentLike agent = IAdministeredAgentLike(agents[i]);

            assertEq(agent.getIsAdmin(account),   false);
            assertEq(agent.getIsActor(account),   false);
            assertEq(agent.getIsRevoker(account), false);
            assertEq(agent.getIsGrantor(account), false);
        }
    }

    /**********************************************************************************************/
    /*** Access Control Assertions                                                              ***/
    /**********************************************************************************************/

    function _assertOnlyMember(address target, bytes32 role, address account) internal view {
        assertEq(IAccessControls(target).getRoleMemberCount(role), 1);
        assertEq(IAccessControls(target).getRoleMember(role, 0),   account);
    }

    function _assertRoleAdmin(address target, bytes32 role, bytes32 expectedAdmin) internal view {
        assertEq(IAccessControls(target).getRoleAdmin(role), expectedAdmin);
    }

    /**********************************************************************************************/
    /*** AdministeredAgent Assertions                                                           ***/
    /**********************************************************************************************/

    function _assertAgent(
        address          agent,
        address          admin,
        address[] memory actors,
        address[] memory revokers,
        address          grantor
    )
        internal view
    {
        IAdministeredAgentLike agent_ = IAdministeredAgentLike(agent);

        assertEq(agent_.adminCount(),      1);
        assertEq(agent_.getIsAdmin(admin), true);

        assertEq(agent_.actorCount(), actors.length);

        for (uint256 i; i < actors.length; ++i) {
            assertEq(agent_.getIsActor(actors[i]), true);
        }

        assertEq(agent_.revokerCount(), revokers.length);

        for (uint256 i; i < revokers.length; ++i) {
            assertEq(agent_.getIsRevoker(revokers[i]), true);
        }

        assertEq(agent_.grantorCount(),        1);
        assertEq(agent_.getIsGrantor(grantor), true);
    }

    // `user` cannot add an actor to any of `agents`, `admin` can.
    function _assertAgentsOnlyAdministeredBy(address[] memory agents, address admin) internal {
        address account = makeAddr("account");

        for (uint256 i; i < agents.length; ++i) {
            IAdministeredAgentLike agent = IAdministeredAgentLike(agents[i]);

            vm.prank(user);
            vm.expectRevert(IAdministeredAgentLike.NotGrantor.selector);
            agent.addActor(account);

            vm.prank(admin);
            agent.addActor(account);

            assertEq(agent.getIsActor(account), true);
        }
    }

    function _assertAgentFactoryInstances(address factory, address[] memory agents) internal view {
        for (uint256 i; i < agents.length; ++i) {
            assertEq(IAdministeredAgentFactoryLike(factory).isInstance(agents[i]), true);
        }
    }

    /**********************************************************************************************/
    /*** PAU Assertions                                                                         ***/
    /**********************************************************************************************/

    function _assertControllerInitialization(
        address controller,
        address accessControls,
        address almProxy,
        address rateLimits,
        address beacon
    )
        internal view
    {
        assertEq(IController(controller).accessControls(), accessControls);
        assertEq(IController(controller).proxy(),          almProxy);
        assertEq(IController(controller).rateLimits(),     rateLimits);
        assertEq(IController(controller).beacon(),         beacon);
    }

    function _assertIntegrationEq(
        IEnumerableIntegrations.Integration memory actualIntegration,
        IEnumerableIntegrations.Integration memory expectedIntegration
    )
        internal pure
    {
        assertEq(actualIntegration.id,                  expectedIntegration.id);
        assertEq(actualIntegration.config.facet,        expectedIntegration.config.facet);
        assertEq(actualIntegration.config.wires.length, expectedIntegration.config.wires.length);

        for (uint256 i; i < expectedIntegration.config.wires.length; ++i) {
            assertEq(actualIntegration.config.wires[i].callSelector,     expectedIntegration.config.wires[i].callSelector);
            assertEq(actualIntegration.config.wires[i].delegateSelector, expectedIntegration.config.wires[i].delegateSelector);
        }
    }

    // Asserts `target` (a Beacon or a Controller) dispatches every wire of `integration` to its facet.
    function _assertDispatches(address target, IEnumerableIntegrations.Integration memory integration)
        internal view
    {
        for (uint256 i; i < integration.config.wires.length; ++i) {
            IEnumerableIntegrations.Dispatch memory dispatch =
                IEnumerableIntegrations(target).getDispatch(integration.config.wires[i].callSelector);

            assertEq(dispatch.facet,            integration.config.facet);
            assertEq(dispatch.delegateSelector, integration.config.wires[i].delegateSelector);
        }
    }

    // Asserts the Beacon lists exactly `expectedIntegrations`, in order, dispatches each wire, and every
    // delegate selector is implemented by its facet.
    function _assertBeaconConfiguration(
        address                                      beacon,
        address                                      accessControls,
        IEnumerableIntegrations.Integration[] memory expectedIntegrations
    )
        internal
    {
        IEnumerableIntegrations.Integration[] memory actualIntegrations = IBeacon(beacon).integrations();

        assertEq(actualIntegrations.length, expectedIntegrations.length);

        for (uint256 i; i < expectedIntegrations.length; ++i) {
            _assertIntegrationEq(actualIntegrations[i], expectedIntegrations[i]);
            _assertDispatches(beacon,                   expectedIntegrations[i]);

            address facet = expectedIntegrations[i].config.facet;

            for (uint256 j; j < expectedIntegrations[i].config.wires.length; ++j) {
                bytes4 delegateSelector = expectedIntegrations[i].config.wires[j].delegateSelector;

                assertTrue(
                    _hasSelector(facet, delegateSelector, accessControls),
                    string.concat(vm.toString(facet), ": missing delegate selector ", vm.toString(abi.encodePacked(delegateSelector)))
                );
            }
        }
    }

    // Asserts the Controller wires exactly `ids`, in order, with the Beacon's config for each.
    function _assertControllerMatchesBeacon(address controller, address beacon, bytes32[] memory ids)
        internal view
    {
        IEnumerableIntegrations.Integration[] memory actualIntegrations = IController(controller).integrations();

        assertEq(actualIntegrations.length, ids.length);

        for (uint256 i; i < ids.length; ++i) {
            IEnumerableIntegrations.Integration memory expectedIntegration = IEnumerableIntegrations.Integration({
                id     : ids[i],
                config : IBeacon(beacon).getConfig(ids[i])
            });

            assertNotEq(expectedIntegration.config.facet, address(0));

            _assertIntegrationEq(actualIntegrations[i], expectedIntegration);
            _assertDispatches(controller,               expectedIntegration);
        }
    }

    function _assertRateLimit(address rateLimits, bytes32 key, uint256 maxAmount, uint256 slope) internal view {
        IRateLimits.RateLimitData memory data = IRateLimits(rateLimits).getRateLimitData(key);

        assertEq(data.maxAmount,   maxAmount);
        assertEq(data.slope,       slope);
        assertEq(data.lastAmount,  maxAmount);
        assertEq(data.lastUpdated, block.timestamp);

        assertEq(IRateLimits(rateLimits).getCurrentRateLimit(key), maxAmount);
    }

}
