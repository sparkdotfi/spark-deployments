// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IAccessControl } from "../../../lib/diamond-pau/lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IPAUFactory } from "../../../lib/diamond-pau/src/interfaces/IPAUFactory.sol";
import { IRateLimits } from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { ISparkVaultController }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ITransferAssetController } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";

import { IAdministeredAgentLike } from "../../interfaces/IAdministeredAgentLike.sol";
import { ISparkVaultLike }        from "../../interfaces/ISparkVaultLike.sol";

import { DeploymentTestBase } from "../../TestBase.t.sol";

import { XLayerSparkSpUSDGPayload } from "./XLayerSparkSpUSDGPayload.sol";

interface IERC20Like {

    function allowance(address owner, address spender) external view returns (uint256);

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

    function decimals() external view returns (uint8);

}

abstract contract XLayerSparkSpUSDGPayloadTestBase is DeploymentTestBase {

    bytes32 internal constant SETTER_ROLE = keccak256("SETTER_ROLE");
    bytes32 internal constant TAKER_ROLE  = keccak256("TAKER_ROLE");

    // ERC-1967 implementation slot
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    address internal constant PAU_BEACON = XLayer.SPARK_BEACON;

    address internal constant SPUSDC = XLayer.SPARK_VAULT_V2_SPUSDC;
    address internal constant USDG   = XLayer.USDG;

    uint256 internal constant RAY = 1e27;

    uint256 internal constant MIN_VSR     = 1e27;
    uint256 internal constant MAX_VSR     = 1000000001847694957439350563;
    uint256 internal constant DEPOSIT_CAP = 500_000_000e6;
    uint256 internal constant SEED_AMOUNT = 1e6;

    address internal constant SEED_RECEIVER = address(1);

    address internal spUSDG;

    address internal spUSDGPAU_accessControls;
    address internal spUSDGPAU_almProxy;
    address internal spUSDGPAU_controller;
    address internal spUSDGPAU_rateLimits;

    function setUp() public virtual {
        vm.createSelectFork("https://rpc.xlayer.tech", _getBlock());

        deploymentPayload = _deployPayload();

        XLayerSparkSpUSDGPayload.Report memory report = XLayerSparkSpUSDGPayload(deploymentPayload).report();

        spUSDG = report.spUSDG;

        spUSDGPAU_accessControls = report.spUSDGPAU_accessControls;
        spUSDGPAU_almProxy       = report.spUSDGPAU_almProxy;
        spUSDGPAU_controller     = report.spUSDGPAU_controller;
        spUSDGPAU_rateLimits     = report.spUSDGPAU_rateLimits;

        vm.label(deploymentPayload,           "deploymentPayload");
        vm.label(spUSDG,                      "spUSDG");
        vm.label(spUSDGPAU_accessControls,    "spUSDGPAU.accessControls");
        vm.label(spUSDGPAU_almProxy,          "spUSDGPAU.almProxy");
        vm.label(spUSDGPAU_controller,        "spUSDGPAU.controller");
        vm.label(spUSDGPAU_rateLimits,        "spUSDGPAU.rateLimits");
        vm.label(XLayer.SPARK_EXECUTOR,       "sparkExecutor");
        vm.label(XLayer.SPARK_PAU_FACTORY,    "pauFactory");
        vm.label(XLayer.ALM_RELAYER_MULTISIG, "almRelayerMultisig");
        vm.label(XLayer.PAU_GRANTOR_MULTISIG, "pauGrantorMultisig");
        vm.label(XLayer.ALM_FREEZER_MULTISIG, "almFreezerMultisig");
        vm.label(PAU_BEACON,                  "beacon");
        vm.label(SPUSDC,                      "spUSDC");
        vm.label(USDG,                        "usdg");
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

    function _deployedContracts() internal view returns (address[] memory deployed) {
        deployed = new address[](5);

        deployed[0] = spUSDG;
        deployed[1] = spUSDGPAU_accessControls;
        deployed[2] = spUSDGPAU_almProxy;
        deployed[3] = spUSDGPAU_controller;
        deployed[4] = spUSDGPAU_rateLimits;
    }

    // The pre-existing agent the payload grants roles to.
    function _agents() internal pure returns (address[] memory agents) {
        agents = new address[](1);

        agents[0] = XLayer.SPUSDC_PAU_ADMINISTERED_AGENT;
    }

    // Role based access controlled contracts deployed by the deploymentPayload.
    function _accessControlled() internal view returns (address[] memory accessControlled) {
        accessControlled = new address[](4);

        accessControlled[0] = spUSDGPAU_accessControls;
        accessControlled[1] = spUSDGPAU_almProxy;
        accessControlled[2] = spUSDGPAU_rateLimits;
        accessControlled[3] = spUSDG;
    }

    function _roles() internal pure returns (bytes32[] memory roles) {
        roles = new bytes32[](5);

        roles[0] = DEFAULT_ADMIN_ROLE;
        roles[1] = ALLOCATOR_ROLE;
        roles[2] = CONTROLLER_ROLE;
        roles[3] = TAKER_ROLE;
        roles[4] = SETTER_ROLE;
    }

    function _takeKey() internal view returns (bytes32) {
        return ISparkVaultController(spUSDGPAU_controller).sparkVault_getTakeRateLimitKey(spUSDG);
    }

    function _transferKey() internal view returns (bytes32) {
        return ITransferAssetController(spUSDGPAU_controller).transferAsset_getTransferRateLimitKey(USDG, spUSDG);
    }

    // Calls `target` as the ALM Relayer Multisig through the spUSDC PAU agent and returns the
    // target's return data.
    function _callThroughAgent(address target, bytes memory data) internal returns (bytes memory) {
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        return IAdministeredAgentLike(XLayer.SPUSDC_PAU_ADMINISTERED_AGENT).call(target, data);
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
        _assertDeployedContracts(_deployedContracts());

        IPAUFactory pauFactory = IPAUFactory(XLayer.SPARK_PAU_FACTORY);

        assertEq(pauFactory.beacon(), PAU_BEACON);

        assertEq(pauFactory.isAccessControls(spUSDGPAU_accessControls), true);
        assertEq(pauFactory.isALMProxy(spUSDGPAU_almProxy),             true);
        assertEq(pauFactory.isController(spUSDGPAU_controller),         true);
        assertEq(pauFactory.isRateLimits(spUSDGPAU_rateLimits),         true);

        // spUSDG is a proxy to the same implementation as spUSDC.
        assertEq(vm.load(spUSDG, IMPLEMENTATION_SLOT), bytes32(uint256(uint160(XLayer.SPARK_VAULT_V2_IMPL))));
        assertEq(vm.load(spUSDG, IMPLEMENTATION_SLOT), vm.load(SPUSDC, IMPLEMENTATION_SLOT));
    }

    function test_deploymentPayload_holdsNoRoles() external view {
        _assertHoldsNoRoles(deploymentPayload, _accessControlled(), _roles(), _agents());

        // The seed is fully deposited and nothing is left behind.
        assertEq(IERC20Like(USDG).balanceOf(deploymentPayload),         0);
        assertEq(IERC20Like(USDG).allowance(deploymentPayload, spUSDG), 0);
        assertEq(ISparkVaultLike(spUSDG).balanceOf(deploymentPayload),  0);
    }

}

contract XLayerSparkSpUSDGPayloadTest_SpUSDCPAUAgent is XLayerSparkSpUSDGPayloadTestBase {

    // The payload does not touch the agent itself: these are the actors that operate the spUSDG PAU.
    function test_spUSDCPAUAgent_roles() external view {
        address[] memory actors = new address[](2);
        actors[0] = XLayer.ALM_RELAYER_MULTISIG;
        actors[1] = XLayer.PLANNER_WALLET;

        address[] memory revokers = new address[](1);
        revokers[0] = XLayer.ALM_FREEZER_MULTISIG;

        _assertAgent(XLayer.SPUSDC_PAU_ADMINISTERED_AGENT, XLayer.SPARK_EXECUTOR, actors, revokers, XLayer.PAU_GRANTOR_MULTISIG);
    }

    // The agent is the sole allocator of both PAUs and the sole setter of both vaults.
    function test_spUSDCPAUAgent_operatesBothPAUs() external view {
        _assertOnlyMember(XLayer.SPUSDC_PAU_ACCESS_CONTROLS, ALLOCATOR_ROLE, XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);
        _assertOnlyMember(spUSDGPAU_accessControls,          ALLOCATOR_ROLE, XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);

        _assertOnlyMember(SPUSDC, SETTER_ROLE, XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);
        _assertOnlyMember(spUSDG, SETTER_ROLE, XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);
    }

    function test_spUSDCPAUAgent_onlySparkExecutorAdministers() external {
        _assertAgentsOnlyAdministeredBy(_agents(), XLayer.SPARK_EXECUTOR);
    }

    // Emergency action 1: the freezer removes the relayer, which can then no longer reach the spUSDG PAU.
    function test_spUSDCPAUAgent_grantorAddsAndFreezerRemovesActors() external {
        IAdministeredAgentLike agent = IAdministeredAgentLike(XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);

        address account = makeAddr("account");

        vm.prank(XLayer.PAU_GRANTOR_MULTISIG);
        agent.addActor(account);

        assertEq(agent.actorCount(),        3);
        assertEq(agent.getIsActor(account), true);

        vm.startPrank(XLayer.ALM_FREEZER_MULTISIG);
        agent.removeActor(account);
        agent.removeActor(XLayer.ALM_RELAYER_MULTISIG);
        vm.stopPrank();

        assertEq(agent.actorCount(),                             1);
        assertEq(agent.getIsActor(XLayer.ALM_RELAYER_MULTISIG), false);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert(IAdministeredAgentLike.NotActor.selector);
        agent.call(spUSDGPAU_controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (spUSDG, 1)));
    }

}

contract XLayerSparkSpUSDGPayloadTest_SpUSDGPAU is XLayerSparkSpUSDGPayloadTestBase {

    function test_spUSDGPAU_initialization() external view {
        _assertControllerInitialization(spUSDGPAU_controller, spUSDGPAU_accessControls, spUSDGPAU_almProxy, spUSDGPAU_rateLimits, PAU_BEACON);
    }

    function test_spUSDGPAU_roles() external view {
        _assertOnlyMember(spUSDGPAU_accessControls, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(spUSDGPAU_accessControls, ALLOCATOR_ROLE,     XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);

        _assertOnlyMember(spUSDGPAU_almProxy, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(spUSDGPAU_almProxy, CONTROLLER_ROLE,    spUSDGPAU_controller);

        _assertOnlyMember(spUSDGPAU_rateLimits, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(spUSDGPAU_rateLimits, CONTROLLER_ROLE,    spUSDGPAU_controller);

        _assertRoleAdmin(spUSDGPAU_accessControls, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(spUSDGPAU_accessControls, ALLOCATOR_ROLE);

        _assertRoleAdmin(spUSDGPAU_almProxy, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(spUSDGPAU_almProxy, CONTROLLER_ROLE);

        _assertRoleAdmin(spUSDGPAU_rateLimits, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(spUSDGPAU_rateLimits, CONTROLLER_ROLE);
    }

    function test_spUSDGPAU_integrations() external view {
        bytes32[] memory ids = new bytes32[](2);
        ids[0] = "TRANSFER_ASSET_FACET";
        ids[1] = "SPARK_VAULT_FACET";

        _assertControllerMatchesBeacon(spUSDGPAU_controller, PAU_BEACON, ids);
    }

    // Both rate limits are unlimited.
    function test_spUSDGPAU_rateLimits() external view {
        _assertRateLimit(spUSDGPAU_rateLimits, _takeKey(),     type(uint256).max, 0);
        _assertRateLimit(spUSDGPAU_rateLimits, _transferKey(), type(uint256).max, 0);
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
        _assertOnlyMember(spUSDG, SETTER_ROLE,        XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);

        _assertRoleAdmin(spUSDG, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(spUSDG, TAKER_ROLE);
        _assertRoleAdmin(spUSDG, SETTER_ROLE);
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

        // spUSDC: taker is its PAU's ALMProxy, setter is the shared agent, admin is the Spark Executor.
        _assertOnlyMember(SPUSDC, DEFAULT_ADMIN_ROLE, XLayer.SPARK_EXECUTOR);
        _assertOnlyMember(SPUSDC, TAKER_ROLE,         XLayer.SPUSDC_PAU_ALM_PROXY);
        _assertOnlyMember(SPUSDC, SETTER_ROLE,        XLayer.SPUSDC_PAU_ADMINISTERED_AGENT);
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

        assertEq(usdg.balanceOf(spUSDG),             SEED_AMOUNT + AMOUNT);
        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), 0);

        _callThroughAgent(spUSDGPAU_controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (spUSDG, AMOUNT)));

        assertEq(usdg.balanceOf(spUSDG),             SEED_AMOUNT);
        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), AMOUNT);

        // Taking moves idle liquidity out, it does not change the vault's accounting.
        assertEq(vault.totalAssets(), SEED_AMOUNT + AMOUNT);
        assertEq(vault.totalSupply(), SEED_AMOUNT + AMOUNT);

        // The rate limit is unlimited and is not consumed.
        assertEq(IRateLimits(spUSDGPAU_rateLimits).getCurrentRateLimit(_takeKey()), type(uint256).max);
    }

    function test_e2e_relayer_transfersUSDGToSpUSDG() external {
        IERC20Like usdg = IERC20Like(USDG);

        _callThroughAgent(spUSDGPAU_controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (spUSDG, AMOUNT)));

        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), AMOUNT);

        _callThroughAgent(spUSDGPAU_controller, abi.encodeCall(ITransferAssetController.transferAsset_transfer, (USDG, spUSDG, AMOUNT)));

        assertEq(usdg.balanceOf(spUSDGPAU_almProxy), 0);
        assertEq(usdg.balanceOf(spUSDG),             SEED_AMOUNT + AMOUNT);

        // The rate limit is unlimited and is not consumed.
        assertEq(IRateLimits(spUSDGPAU_rateLimits).getCurrentRateLimit(_transferKey()), type(uint256).max);
    }

    function test_e2e_relayer_setsVsrWithinBounds() external {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        _callThroughAgent(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (MAX_VSR)));

        assertEq(vault.vsr(), MAX_VSR);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert("SparkVault/vsr-too-high");
        IAdministeredAgentLike(XLayer.SPUSDC_PAU_ADMINISTERED_AGENT).call(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (MAX_VSR + 1)));

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert("SparkVault/vsr-too-low");
        IAdministeredAgentLike(XLayer.SPUSDC_PAU_ADMINISTERED_AGENT).call(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (MIN_VSR - 1)));

        // Emergency action 2: an actor stops VSR accrual at once.
        _callThroughAgent(spUSDG, abi.encodeCall(ISparkVaultLike.setVsr, (RAY)));

        assertEq(vault.vsr(), RAY);

        // The agent cannot change the bounds or the cap.
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vm.expectRevert(abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, XLayer.SPUSDC_PAU_ADMINISTERED_AGENT, DEFAULT_ADMIN_ROLE));
        IAdministeredAgentLike(XLayer.SPUSDC_PAU_ADMINISTERED_AGENT).call(spUSDG, abi.encodeCall(ISparkVaultLike.setDepositCap, (0)));
    }

    // Post-check 4: deposit 10 USDG, then redeem it, both at the 1:1 initial rate.
    function test_e2e_user_depositsAndRedeemsAtPar() external {
        ISparkVaultLike vault = ISparkVaultLike(spUSDG);

        address depositor = makeAddr("depositor");

        deal(USDG, depositor, 10e6);

        vm.startPrank(depositor);

        IERC20Like(USDG).approve(spUSDG, 10e6);

        assertEq(vault.deposit(10e6, depositor), 10e6);

        assertEq(vault.balanceOf(depositor),            10e6);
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
