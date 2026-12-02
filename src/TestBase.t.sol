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

    function _assertWiring(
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

    // Asserts the config and the dispatch entries of one `expected` integration on `target`,
    // which can be a Beacon or a Controller.
    function _assertIntegrationWired(address target, IEnumerableIntegrations.Integration memory expected)
        internal view
    {
        IEnumerableIntegrations.Config memory actual = IEnumerableIntegrations(target).getConfig(expected.id);

        assertEq(actual.facet,        expected.config.facet);
        assertEq(actual.wires.length, expected.config.wires.length);

        for (uint256 i; i < expected.config.wires.length; ++i) {
            IEnumerableIntegrations.Wire memory wire = expected.config.wires[i];

            assertEq(actual.wires[i].callSelector,     wire.callSelector);
            assertEq(actual.wires[i].delegateSelector, wire.delegateSelector);

            IEnumerableIntegrations.Dispatch memory dispatch =
                IEnumerableIntegrations(target).getDispatch(wire.callSelector);

            assertEq(dispatch.facet,            expected.config.facet);
            assertEq(dispatch.delegateSelector, wire.delegateSelector);
        }
    }

    // Asserts the Controller wires exactly `ids`, in order, with the Beacon's config for each.
    function _assertControllerMatchesBeacon(
        address          controller,
        address          beacon,
        bytes32[] memory ids
    )
        internal view
    {
        IEnumerableIntegrations.Integration[] memory actual = IController(controller).integrations();

        assertEq(actual.length, ids.length);

        for (uint256 i; i < ids.length; ++i) {
            assertEq(actual[i].id, ids[i]);

            IEnumerableIntegrations.Integration memory expected = IEnumerableIntegrations.Integration({
                id     : ids[i],
                config : IBeacon(beacon).getConfig(ids[i])
            });

            assertNotEq(expected.config.facet, address(0));

            assertEq(actual[i].config.facet,        expected.config.facet);
            assertEq(actual[i].config.wires.length, expected.config.wires.length);

            for (uint256 j; j < expected.config.wires.length; ++j) {
                assertEq(actual[i].config.wires[j].callSelector,     expected.config.wires[j].callSelector);
                assertEq(actual[i].config.wires[j].delegateSelector, expected.config.wires[j].delegateSelector);
            }

            _assertIntegrationWired(controller, expected);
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
