// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test, Vm } from "../../../lib/forge-std/src/Test.sol";

import { IAccessControl } from "../../../lib/diamond-pau/lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IAccessControls }         from "../../../lib/diamond-pau/src/interfaces/IAccessControls.sol";
import { IBeacon }                 from "../../../lib/diamond-pau/src/interfaces/IBeacon.sol";
import { IController }             from "../../../lib/diamond-pau/src/interfaces/IController.sol";
import { IEnumerableIntegrations } from "../../../lib/diamond-pau/src/interfaces/IEnumerableIntegrations.sol";
import { IPAUFactory }             from "../../../lib/diamond-pau/src/interfaces/IPAUFactory.sol";
import { IRateLimits }             from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { IFacet } from "../../../lib/diamond-pau/src/facets/IFacet.sol";

import { ICCTPController }          from "../../../lib/diamond-pau/src/facets/cctp/ICCTPController.sol";
import { ISparkVaultController }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ITransferAssetController } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";

import { XLayerSparkSpUSDGPayload } from "./XLayerSparkSpUSDGPayload.sol";

interface IAdministeredAgentLike {

    error NotActor();

    error NotGrantor();

    error NotRevoker();

    event ActorAdded(address indexed account, address indexed caller);

    event ActorRemoved(address indexed account, address indexed caller);

    event AdminAdded(address indexed account, address indexed caller);

    event AdminRemoved(address indexed account, address indexed caller);

    event GrantorAdded(address indexed account, address indexed caller);

    event GrantorRemoved(address indexed account, address indexed caller);

    event RevokerAdded(address indexed account, address indexed caller);

    event RevokerRemoved(address indexed account, address indexed caller);

    function addActor(address account) external;

    function call(address target, bytes memory data) external payable returns (bytes memory result);

    function removeActor(address account) external;

    function actorCount() external view returns (uint256);

    function adminCount() external view returns (uint256);

    function grantorCount() external view returns (uint256);

    function revokerCount() external view returns (uint256);

    function getActor(uint256 index) external view returns (address);

    function getAdmin(uint256 index) external view returns (address);

    function getGrantor(uint256 index) external view returns (address);

    function getRevoker(uint256 index) external view returns (address);

    function getIsActor(address account) external view returns (bool);

    function getIsAdmin(address account) external view returns (bool);

    function getIsGrantor(address account) external view returns (bool);

    function getIsRevoker(address account) external view returns (bool);

}

interface IAdministeredAgentFactoryLike {

    function isInstance(address instance) external view returns (bool);

}

interface IERC20Like {

    function allowance(address owner, address spender) external view returns (uint256);

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

    function decimals() external view returns (uint8);

}

interface ISparkVaultLike {

    function asset() external view returns (address);

    function balanceOf(address account) external view returns (uint256);

    function chi() external view returns (uint192);

    function convertToAssets(uint256 shares) external view returns (uint256);

    function decimals() external view returns (uint8);

    function deposit(uint256 assets, address receiver) external returns (uint256 shares);

    function depositCap() external view returns (uint256);

    function getRoleAdmin(bytes32 role) external view returns (bytes32);

    function getRoleMember(bytes32 role, uint256 index) external view returns (address);

    function getRoleMemberCount(bytes32 role) external view returns (uint256);

    function hasRole(bytes32 role, address account) external view returns (bool);

    function maxVsr() external view returns (uint256);

    function minVsr() external view returns (uint256);

    function name() external view returns (string memory);

    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets);

    function rho() external view returns (uint64);

    function setDepositCap(uint256 newCap) external;

    function setVsr(uint256 newVsr) external;

    function symbol() external view returns (string memory);

    function totalAssets() external view returns (uint256);

    function totalSupply() external view returns (uint256);

    function version() external view returns (string memory);

    function vsr() external view returns (uint256);

}

abstract contract XLayerSparkSpUSDGPayloadTestBase is Test {

    bytes32 internal constant DEFAULT_ADMIN_ROLE = 0x00;
    bytes32 internal constant ALLOCATOR_ROLE     = keccak256("ALLOCATOR_ROLE");
    bytes32 internal constant CONTROLLER_ROLE    = keccak256("CONTROLLER");
    bytes32 internal constant SETTER_ROLE        = keccak256("SETTER_ROLE");
    bytes32 internal constant TAKER_ROLE         = keccak256("TAKER_ROLE");

    // ERC-1967 implementation slot
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    // Beacon integration ids
    bytes32 internal constant TRANSFER_ASSET_FACET_ID = "TRANSFER_ASSET_FACET";
    bytes32 internal constant SPARK_VAULT_FACET_ID    = "SPARK_VAULT_FACET";

    // diamond-pau v1.14.0 rate limit tags
    bytes32 internal constant LIMIT_SPARK_VAULT_TAKE = keccak256("LIMIT_SPARK_VAULT_TAKE");
    bytes32 internal constant LIMIT_ASSET_TRANSFER   = keccak256("LIMIT_ASSET_TRANSFER");

    address internal constant PAU_BEACON = XLayer.SPARK_BEACON;

    address internal constant USDG   = XLayer.USDG;
    address internal constant USDC   = XLayer.USDC;
    address internal constant SPUSDC = XLayer.SPARK_VAULT_V2_SPUSDC;

    uint256 internal constant RAY = 1e27;

    uint256 internal constant MIN_VSR     = 1e27;
    uint256 internal constant MAX_VSR     = 1000000001847694957439350563;
    uint256 internal constant DEPOSIT_CAP = 500_000_000e6;
    uint256 internal constant SEED_AMOUNT = 1e6;

    address internal constant SEED_RECEIVER = address(1);

    address internal deploymentPayload;

    address internal agent;
    address internal spUSDG;

    address internal spUSDGPAU_accessControls;
    address internal spUSDGPAU_almProxy;
    address internal spUSDGPAU_controller;
    address internal spUSDGPAU_rateLimits;

    address internal user = makeAddr("user");

    function setUp() public virtual {
        vm.createSelectFork(vm.rpcUrl("xlayer"), _getBlock());

        deploymentPayload = _deployPayload();

        XLayerSparkSpUSDGPayload.Report memory report = XLayerSparkSpUSDGPayload(deploymentPayload).report();

        agent  = report.agent;
        spUSDG = report.spUSDG;

        spUSDGPAU_accessControls = report.spUSDGPAU_accessControls;
        spUSDGPAU_almProxy       = report.spUSDGPAU_almProxy;
        spUSDGPAU_controller     = report.spUSDGPAU_controller;
        spUSDGPAU_rateLimits     = report.spUSDGPAU_rateLimits;

        vm.label(deploymentPayload,                    "deploymentPayload");
        vm.label(agent,                                "agent");
        vm.label(spUSDG,                               "spUSDG");
        vm.label(spUSDGPAU_accessControls,             "spUSDGPAU.accessControls");
        vm.label(spUSDGPAU_almProxy,                   "spUSDGPAU.almProxy");
        vm.label(spUSDGPAU_controller,                 "spUSDGPAU.controller");
        vm.label(spUSDGPAU_rateLimits,                 "spUSDGPAU.rateLimits");
        vm.label(XLayer.SPARK_EXECUTOR,                "sparkExecutor");
        vm.label(XLayer.SPARK_PAU_FACTORY,             "pauFactory");
        vm.label(XLayer.SPARK_ADMINISTERED_AGENT_FACTORY, "agentFactory");
        vm.label(XLayer.ALM_RELAYER_MULTISIG,          "almRelayerMultisig");
        vm.label(XLayer.PAU_GRANTOR_MULTISIG,          "pauGrantorMultisig");
        vm.label(XLayer.ALM_FREEZER_MULTISIG,          "almFreezerMultisig");
        vm.label(PAU_BEACON,                           "beacon");
        vm.label(USDG,                                 "usdg");
        vm.label(SPUSDC,                               "spUSDC");
    }

    function _getBlock() internal pure returns (uint256) {
        return 77426428; // Dec-02-2026 07:11:04 AM +UTC
    }

    /**********************************************************************************************/
    /*** Helper Functions                                                                       ***/
    /**********************************************************************************************/

    // The payload seeds spUSDG from USDG held at its own address, so the address it will be
    // deployed at is funded first, as the deployer does before broadcasting.
    function _deployPayload() internal returns (address payload) {
        address predicted = vm.computeCreateAddress(address(this), vm.getNonce(address(this)));

        deal(USDG, predicted, SEED_AMOUNT);

        payload = address(new XLayerSparkSpUSDGPayload());

        assertEq(payload, predicted);
    }

    function _deployedContracts() internal view returns (address[6] memory) {
        return [
            agent,
            spUSDG,
            spUSDGPAU_accessControls,
            spUSDGPAU_almProxy,
            spUSDGPAU_controller,
            spUSDGPAU_rateLimits
        ];
    }

    // Role based access controlled contracts deployed by the deploymentPayload.
    function _accessControlled() internal view returns (address[4] memory) {
        return [spUSDGPAU_accessControls, spUSDGPAU_almProxy, spUSDGPAU_rateLimits, spUSDG];
    }

    function _takeKey(address controller, address vault) internal pure returns (bytes32) {
        return ISparkVaultController(controller).sparkVault_getTakeRateLimitKey(vault);
    }

    function _transferKey(address controller, address asset, address destination) internal pure returns (bytes32) {
        return ITransferAssetController(controller).transferAsset_getTransferRateLimitKey(asset, destination);
    }

    // Calls `target` as the ALM Relayer Multisig through the agent and returns the return data.
    function _callThroughAgent(address target, bytes memory data) internal returns (bytes memory) {
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        return IAdministeredAgentLike(agent).call(target, data);
    }

    /**********************************************************************************************/
    /*** Assertion Helpers                                                                      ***/
    /**********************************************************************************************/

    function _assertWiring(address controller, address accessControls, address almProxy, address rateLimits)
        internal view
    {
        assertEq(IController(controller).accessControls(), accessControls);
        assertEq(IController(controller).proxy(),          almProxy);
        assertEq(IController(controller).rateLimits(),     rateLimits);
        assertEq(IController(controller).beacon(),         PAU_BEACON);
    }

    // Asserts the Controller wires exactly `ids`, in order, with the Beacon's config for each.
    function _assertIntegrations(address controller, bytes32[] memory ids) internal view {
        IEnumerableIntegrations.Integration[] memory actual = IController(controller).integrations();

        assertEq(actual.length, ids.length);

        for (uint256 i; i < ids.length; ++i) {
            assertEq(actual[i].id, ids[i]);

            IEnumerableIntegrations.Config memory expected = IBeacon(PAU_BEACON).getConfig(ids[i]);

            assertNotEq(expected.facet, address(0));

            assertEq(actual[i].config.facet,        expected.facet);
            assertEq(actual[i].config.wires.length, expected.wires.length);

            for (uint256 j; j < expected.wires.length; ++j) {
                assertEq(actual[i].config.wires[j].callSelector,     expected.wires[j].callSelector);
                assertEq(actual[i].config.wires[j].delegateSelector, expected.wires[j].delegateSelector);

                IEnumerableIntegrations.Dispatch memory dispatch =
                    IController(controller).getDispatch(expected.wires[j].callSelector);

                assertEq(dispatch.facet,            expected.facet);
                assertEq(dispatch.delegateSelector, expected.wires[j].delegateSelector);
            }
        }
    }

    function _assertUnlimitedRateLimit(address rateLimits, bytes32 key) internal view {
        IRateLimits.RateLimitData memory data = IRateLimits(rateLimits).getRateLimitData(key);

        assertEq(data.maxAmount,   type(uint256).max);
        assertEq(data.slope,       0);
        assertEq(data.lastAmount,  type(uint256).max);
        assertEq(data.lastUpdated, block.timestamp);

        assertEq(IRateLimits(rateLimits).getCurrentRateLimit(key), type(uint256).max);
    }

    function _assertRateLimitUnset(address rateLimits, bytes32 key) internal view {
        IRateLimits.RateLimitData memory data = IRateLimits(rateLimits).getRateLimitData(key);

        assertEq(data.maxAmount,   0);
        assertEq(data.slope,       0);
        assertEq(data.lastAmount,  0);
        assertEq(data.lastUpdated, 0);
    }

    function _assertOnlyMember(address target, bytes32 role, address account) internal view {
        assertEq(IAccessControls(target).getRoleMemberCount(role), 1);
        assertEq(IAccessControls(target).getRoleMember(role, 0),   account);
    }

    function _assertAgent(address agent_, address actor, address grantor, address revoker) internal view {
        IAdministeredAgentLike agent__ = IAdministeredAgentLike(agent_);

        assertEq(agent__.adminCount(),                      1);
        assertEq(agent__.getAdmin(0),                       XLayer.SPARK_EXECUTOR);
        assertEq(agent__.getIsAdmin(XLayer.SPARK_EXECUTOR), true);

        assertEq(agent__.actorCount(),        1);
        assertEq(agent__.getActor(0),         actor);
        assertEq(agent__.getIsActor(actor),   true);

        assertEq(agent__.grantorCount(),        1);
        assertEq(agent__.getGrantor(0),         grantor);
        assertEq(agent__.getIsGrantor(grantor), true);

        assertEq(agent__.revokerCount(),        1);
        assertEq(agent__.getRevoker(0),         revoker);
        assertEq(agent__.getIsRevoker(revoker), true);
    }

    function _assertAddresses(address[] memory actual, address[] memory expected) internal pure {
        assertEq(actual.length, expected.length);

        for (uint256 i; i < expected.length; ++i) {
            assertEq(actual[i], expected[i]);
        }
    }

    function _single(address account) internal pure returns (address[] memory accounts) {
        accounts    = new address[](1);
        accounts[0] = account;
    }

}

contract XLayerSparkSpUSDGPayloadTest_Payload is XLayerSparkSpUSDGPayloadTestBase {

    function test_deploymentPayload_invalidChainId() external {
        vm.chainId(1);

        vm.expectRevert("XLayerSparkSpUSDGPayload/invalid-chain-id");
        new XLayerSparkSpUSDGPayload();
    }

    function test_deploymentPayload_seedNotFunded() external {
        vm.expectRevert("XLayerSparkSpUSDGPayload/seed-not-funded");
        new XLayerSparkSpUSDGPayload();
    }

    function test_deploymentPayload_deployedAddresses() external view {
        address[6] memory deployed = _deployedContracts();

        for (uint256 i; i < deployed.length; ++i) {
            assertGt(deployed[i].code.length, 0);

            for (uint256 j = i + 1; j < deployed.length; ++j) {
                assertNotEq(deployed[i], deployed[j]);
            }
        }

        IPAUFactory pauFactory = IPAUFactory(XLayer.SPARK_PAU_FACTORY);

        assertEq(pauFactory.beacon(), PAU_BEACON);

        assertEq(pauFactory.isAccessControls(spUSDGPAU_accessControls), true);
        assertEq(pauFactory.isALMProxy(spUSDGPAU_almProxy),             true);
        assertEq(pauFactory.isController(spUSDGPAU_controller),         true);
        assertEq(pauFactory.isRateLimits(spUSDGPAU_rateLimits),         true);

        IAdministeredAgentFactoryLike agentFactory = IAdministeredAgentFactoryLike(XLayer.SPARK_ADMINISTERED_AGENT_FACTORY);

        assertEq(agentFactory.isInstance(agent), true);

        // spUSDG is a proxy to the same implementation as spUSDC.
        assertEq(vm.load(spUSDG, IMPLEMENTATION_SLOT), bytes32(uint256(uint160(XLayer.SPARK_VAULT_V2_IMPL))));
        assertEq(vm.load(spUSDG, IMPLEMENTATION_SLOT), vm.load(SPUSDC, IMPLEMENTATION_SLOT));
    }

    function test_deploymentPayload_holdsNoRoles() external view {
        address[4] memory accessControlled = _accessControlled();

        bytes32[5] memory roles = [DEFAULT_ADMIN_ROLE, ALLOCATOR_ROLE, CONTROLLER_ROLE, TAKER_ROLE, SETTER_ROLE];

        for (uint256 i; i < accessControlled.length; ++i) {
            for (uint256 j; j < roles.length; ++j) {
                assertEq(IAccessControls(accessControlled[i]).hasRole(roles[j], deploymentPayload), false);
            }
        }

        assertEq(IAdministeredAgentLike(agent).getIsAdmin(deploymentPayload),   false);
        assertEq(IAdministeredAgentLike(agent).getIsActor(deploymentPayload),   false);
        assertEq(IAdministeredAgentLike(agent).getIsRevoker(deploymentPayload), false);
        assertEq(IAdministeredAgentLike(agent).getIsGrantor(deploymentPayload), false);

        // The seed is fully deposited and nothing is left behind.
        assertEq(IERC20Like(USDG).balanceOf(deploymentPayload),       0);
        assertEq(IERC20Like(USDG).allowance(deploymentPayload, spUSDG), 0);
        assertEq(ISparkVaultLike(spUSDG).balanceOf(deploymentPayload),  0);
    }

}

contract XLayerSparkSpUSDGPayloadTest_AdministeredAgent is XLayerSparkSpUSDGPayloadTestBase {

    function test_agent_roles() external view {
        _assertAgent(agent, XLayer.ALM_RELAYER_MULTISIG, XLayer.PAU_GRANTOR_MULTISIG, XLayer.ALM_FREEZER_MULTISIG);
    }

    // The same operational Safes and the Spark Executor hold roles on both X Layer PAUs.
    function test_agent_matchesSpUSDCPAUAgent() external view {
        IAdministeredAgentLike spUSDCAgent = IAdministeredAgentLike(XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);
        IAdministeredAgentLike spUSDGAgent = IAdministeredAgentLike(agent);

        assertEq(spUSDCAgent.adminCount(),   1);
        assertEq(spUSDCAgent.actorCount(),   2);
        assertEq(spUSDCAgent.grantorCount(), 1);
        assertEq(spUSDCAgent.revokerCount(), 1);

        assertEq(spUSDGAgent.getAdmin(0),   spUSDCAgent.getAdmin(0));
        assertEq(spUSDGAgent.getActor(0),   spUSDCAgent.getActor(0));
        assertEq(spUSDGAgent.getGrantor(0), spUSDCAgent.getGrantor(0));
        assertEq(spUSDGAgent.getRevoker(0), spUSDCAgent.getRevoker(0));
    }

    function test_agent_grantorAddsAndFreezerRemovesActors() external {
        IAdministeredAgentLike agent_ = IAdministeredAgentLike(agent);

        address account = makeAddr("account");

        vm.prank(XLayer.PAU_GRANTOR_MULTISIG);
        agent_.addActor(account);

        assertEq(agent_.actorCount(), 2);

        vm.startPrank(XLayer.ALM_FREEZER_MULTISIG);
        agent_.removeActor(account);
        agent_.removeActor(XLayer.ALM_RELAYER_MULTISIG);
        vm.stopPrank();

        assertEq(agent_.actorCount(), 0);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert(IAdministeredAgentLike.NotActor.selector);
        agent_.call(spUSDGPAU_controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (spUSDG, 1)));
    }

}

contract XLayerSparkSpUSDGPayloadTest_SpUSDGPAU is XLayerSparkSpUSDGPayloadTestBase {

    function test_spUSDGPAU_wiring() external view {
        _assertWiring(spUSDGPAU_controller, spUSDGPAU_accessControls, spUSDGPAU_almProxy, spUSDGPAU_rateLimits);
    }

    function test_spUSDGPAU_roles() external view {
        _assertOnlyMember(spUSDGPAU_accessControls, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(spUSDGPAU_accessControls, ALLOCATOR_ROLE,     agent);

        _assertOnlyMember(spUSDGPAU_almProxy, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(spUSDGPAU_almProxy, CONTROLLER_ROLE,    spUSDGPAU_controller);

        _assertOnlyMember(spUSDGPAU_rateLimits, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(spUSDGPAU_rateLimits, CONTROLLER_ROLE,    spUSDGPAU_controller);

        address[3] memory accessControlled = [spUSDGPAU_accessControls, spUSDGPAU_almProxy, spUSDGPAU_rateLimits];

        for (uint256 i; i < accessControlled.length; ++i) {
            assertEq(IAccessControls(accessControlled[i]).getRoleAdmin(DEFAULT_ADMIN_ROLE), DEFAULT_ADMIN_ROLE);
            assertEq(IAccessControls(accessControlled[i]).getRoleAdmin(ALLOCATOR_ROLE),     DEFAULT_ADMIN_ROLE);
            assertEq(IAccessControls(accessControlled[i]).getRoleAdmin(CONTROLLER_ROLE),    DEFAULT_ADMIN_ROLE);
        }
    }

    function test_spUSDGPAU_integrations() external view {
        bytes32[] memory ids = new bytes32[](2);
        ids[0] = TRANSFER_ASSET_FACET_ID;
        ids[1] = SPARK_VAULT_FACET_ID;

        _assertIntegrations(spUSDGPAU_controller, ids);
    }

    function test_spUSDGPAU_rateLimits() external view {
        _assertUnlimitedRateLimit(spUSDGPAU_rateLimits, _takeKey(spUSDGPAU_controller, spUSDG));
        _assertUnlimitedRateLimit(spUSDGPAU_rateLimits, _transferKey(spUSDGPAU_controller, USDG, spUSDG));
    }

}

contract XLayerSparkSpUSDGPayloadTest_SpUSDG is XLayerSparkSpUSDGPayloadTestBase {

    function test_spUSDG_configuration() external view {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        assertEq(vault.asset(),    USDG);
        assertEq(vault.name(),     "Spark Savings USDG");
        assertEq(vault.symbol(),   "spUSDG");
        assertEq(vault.decimals(), 6);
        assertEq(vault.decimals(), IERC20Like(USDG).decimals());

        assertEq(vault.minVsr(),     MIN_VSR);
        assertEq(vault.maxVsr(),     MAX_VSR);
        assertEq(vault.vsr(),        RAY);
        assertEq(vault.chi(),        RAY);
        assertEq(vault.rho(),        block.timestamp);
        assertEq(vault.depositCap(), DEPOSIT_CAP);

        assertEq(vault.version(), ISparkVaultLike(SPUSDC).version());
    }

    function test_spUSDG_roles() external view {
        _assertOnlyMember(spUSDG, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(spUSDG, TAKER_ROLE,         spUSDGPAU_almProxy);
        _assertOnlyMember(spUSDG, SETTER_ROLE,        agent);

        assertEq(ISparkVaultLike(spUSDG).getRoleAdmin(DEFAULT_ADMIN_ROLE), DEFAULT_ADMIN_ROLE);
        assertEq(ISparkVaultLike(spUSDG).getRoleAdmin(TAKER_ROLE),         DEFAULT_ADMIN_ROLE);
        assertEq(ISparkVaultLike(spUSDG).getRoleAdmin(SETTER_ROLE),        DEFAULT_ADMIN_ROLE);
    }

    function test_spUSDG_seed() external view {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        assertEq(vault.totalSupply(),                SEED_AMOUNT);
        assertEq(vault.totalAssets(),                SEED_AMOUNT);
        assertEq(vault.balanceOf(SEED_RECEIVER),     SEED_AMOUNT);
        assertEq(vault.convertToAssets(SEED_AMOUNT), SEED_AMOUNT);

        assertEq(IERC20Like(USDG).balanceOf(spUSDG), SEED_AMOUNT);
    }

    function test_spUSDG_parametersMatchSpUSDC() external view {
        ISparkVaultLike spUSDC = ISparkVaultLike(SPUSDC);
        ISparkVaultLike vault  = ISparkVaultLike(spUSDG);

        assertEq(vault.minVsr(),     spUSDC.minVsr());
        assertEq(vault.maxVsr(),     spUSDC.maxVsr());
        assertEq(vault.depositCap(), spUSDC.depositCap());

        assertEq(vault.balanceOf(SEED_RECEIVER), spUSDC.balanceOf(SEED_RECEIVER));

        // spUSDC: taker is its PAU's ALMProxy, setter is its PAU's agent, admin is the Spark Executor.
        assertEq(spUSDC.getRoleMemberCount(DEFAULT_ADMIN_ROLE), 1);
        assertEq(spUSDC.getRoleMember(DEFAULT_ADMIN_ROLE, 0),   XLayer.SPARK_EXECUTOR);
        assertEq(spUSDC.getRoleMemberCount(TAKER_ROLE),         1);
        assertEq(spUSDC.getRoleMember(TAKER_ROLE, 0),           XLayer.SPUSDC_PAU_ALM_PROXY);
        assertEq(spUSDC.getRoleMemberCount(SETTER_ROLE),        1);
        assertEq(spUSDC.getRoleMember(SETTER_ROLE, 0),          XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);
    }

}

contract XLayerSparkSpUSDGPayloadTest_E2E is XLayerSparkSpUSDGPayloadTestBase {

    uint256 internal constant AMOUNT = 1_000_000e6;

    function setUp() public override {
        super.setUp();

        deal(USDG, user, AMOUNT);

        vm.startPrank(user);
        IERC20Like(USDG).approve(spUSDG, AMOUNT);
        ISparkVaultLike(spUSDG).deposit(AMOUNT, user);
        vm.stopPrank();
    }

    function test_e2e_relayer_sparkVaultTake() external {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);
        IERC20Like      usdg  = IERC20Like(USDG);

        bytes32 takeKey = _takeKey(spUSDGPAU_controller, spUSDG);

        assertEq(usdg.balanceOf(spUSDG),             SEED_AMOUNT + AMOUNT);
        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), 0);

        _callThroughAgent(spUSDGPAU_controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (spUSDG, AMOUNT)));

        assertEq(usdg.balanceOf(spUSDG),             SEED_AMOUNT);
        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), AMOUNT);

        // Taking moves idle liquidity out, it does not change the vault's accounting.
        assertEq(vault.totalAssets(), SEED_AMOUNT + AMOUNT);
        assertEq(vault.totalSupply(), SEED_AMOUNT + AMOUNT);

        // The rate limit is unlimited and is not consumed.
        assertEq(IRateLimits(spUSDGPAU_rateLimits).getCurrentRateLimit(takeKey), type(uint256).max);
    }

    function test_e2e_relayer_transfersUSDGToSpUSDG() external {
        IERC20Like usdg = IERC20Like(USDG);

        bytes32 transferKey = _transferKey(spUSDGPAU_controller, USDG, spUSDG);

        _callThroughAgent(spUSDGPAU_controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (spUSDG, AMOUNT)));

        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), AMOUNT);

        _callThroughAgent(spUSDGPAU_controller, abi.encodeCall(ITransferAssetController.transferAsset_transfer, (USDG, spUSDG, AMOUNT)));

        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), 0);
        assertEq(usdg.balanceOf(spUSDG),             SEED_AMOUNT + AMOUNT);

        assertEq(IRateLimits(spUSDGPAU_rateLimits).getCurrentRateLimit(transferKey), type(uint256).max);
    }

    function test_e2e_relayer_setsVsrWithinBounds() external {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        _callThroughAgent(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (MAX_VSR)));

        assertEq(vault.vsr(), MAX_VSR);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert("SparkVault/vsr-too-high");
        IAdministeredAgentLike(agent).call(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (MAX_VSR + 1)));

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert("SparkVault/vsr-too-low");
        IAdministeredAgentLike(agent).call(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (MIN_VSR - 1)));

        // Emergency action 2: an actor stops VSR accrual at once.
        _callThroughAgent(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (RAY)));

        assertEq(vault.vsr(), RAY);

        // The agent cannot change the bounds or the cap.
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert(abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, agent, DEFAULT_ADMIN_ROLE));
        IAdministeredAgentLike(agent).call(spUSDG, abi.encodeCall(ISparkVaultLike.setDepositCap, (0)));
    }

    // Post-check 4: deposit 10 USDG, then redeem it, both at the 1:1 initial rate.
    function test_e2e_user_depositsAndRedeemsAtPar() external {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        address depositor = makeAddr("depositor");

        deal(USDG, depositor, 10e6);

        vm.startPrank(depositor);

        IERC20Like(USDG).approve(spUSDG, 10e6);

        assertEq(vault.deposit(10e6, depositor), 10e6);

        assertEq(vault.balanceOf(depositor),        10e6);
        assertEq(IERC20Like(USDG).balanceOf(depositor), 0);

        assertEq(vault.redeem(10e6, depositor, depositor), 10e6);

        vm.stopPrank();

        assertEq(vault.balanceOf(depositor),            0);
        assertEq(IERC20Like(USDG).balanceOf(depositor), 10e6);
    }

    function test_e2e_depositCapEnforced() external {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        uint256 headroom = DEPOSIT_CAP - vault.totalAssets();

        deal(USDG, user, headroom + 1);

        vm.startPrank(user);

        IERC20Like(USDG).approve(spUSDG, headroom + 1);

        vault.deposit(headroom, user);

        assertEq(vault.totalAssets(), DEPOSIT_CAP);

        vm.expectRevert("SparkVault/deposit-cap-exceeded");
        vault.deposit(1, user);

        vm.stopPrank();
    }

    // Emergency action 2: the Spark Executor stops new deposits, withdrawals continue.
    function test_e2e_sparkExecutor_stopsDeposits() external {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        vm.prank(XLayer.SPARK_EXECUTOR);
        vault.setDepositCap(0);

        deal(USDG, user, 1);

        vm.startPrank(user);

        IERC20Like(USDG).approve(spUSDG, 1);

        vm.expectRevert("SparkVault/deposit-cap-exceeded");
        vault.deposit(1, user);

        assertEq(vault.redeem(AMOUNT, user, user), AMOUNT);

        vm.stopPrank();

        assertEq(IERC20Like(USDG).balanceOf(user), AMOUNT + 1);
        assertEq(vault.totalAssets(),              SEED_AMOUNT);
    }

}
