// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Ethereum as SkyEthereum } from "../../../lib/sky-pau-registry/src/Ethereum.sol";

import { Arbitrum } from "../../../lib/spark-address-registry/src/Arbitrum.sol";
import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";
import { XLayer }   from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IPAUFactory } from "../../../lib/diamond-pau/src/interfaces/IPAUFactory.sol";
import { IRateLimits } from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { IFacet } from "../../../lib/diamond-pau/src/facets/IFacet.sol";

import { IERC4626Controller }       from "../../../lib/diamond-pau/src/facets/erc4626/IERC4626Controller.sol";
import { ILayerZeroFacet }          from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroFacet.sol";
import { ISparkVaultController }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ISwapAssetFacet }          from "../../../lib/diamond-pau/src/facets/swap-asset/ISwapAssetFacet.sol";
import { ITransferAssetController } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";

import { IAdministeredAgentLike } from "../../interfaces/IAdministeredAgentLike.sol";
import { ISparkVaultLike }        from "../../interfaces/ISparkVaultLike.sol";

import { DeploymentTestBase } from "../../TestBase.t.sol";

import { EthereumSparkSpUSDTPayload } from "./EthereumSparkSpUSDTPayload.sol";

interface IERC20Like {

    function allowance(address owner, address spender) external view returns (uint256);

    function balanceOf(address account) external view returns (uint256);

}

interface ISUSDSLike is IERC20Like {

    function convertToShares(uint256 assets) external view returns (uint256);

    function previewDeposit(uint256 assets) external view returns (uint256);

    function previewRedeem(uint256 shares) external view returns (uint256);

    function previewWithdraw(uint256 assets) external view returns (uint256);

    function totalAssets() external view returns (uint256);

    function totalSupply() external view returns (uint256);

}

abstract contract EthereumSparkSpUSDTPayloadTestBase is DeploymentTestBase {

    // The SLL PAU is deployed from the Sky PAUFactory (Sky Beacon), the spUSDT PAU from the Spark PAUFactory (Spark Beacon).
    address internal constant SKY_BEACON      = SkyEthereum.BEACON;
    address internal constant SKY_PAU_FACTORY = SkyEthereum.PAU_FACTORY;

    address internal constant SPARK_BEACON      = Ethereum.SPARK_BEACON;
    address internal constant SPARK_PAU_FACTORY = Ethereum.SPARK_PAU_FACTORY;

    address internal constant SPUSDT = Ethereum.SPARK_VAULT_V2_SPUSDT;

    uint32 internal constant LZ_EID_ARBITRUM = 30110;
    uint32 internal constant LZ_EID_XLAYER   = 30274;

    bytes32 internal constant LZ_PEER_ARBITRUM = bytes32(uint256(uint160(Arbitrum.USDT_OFT)));
    bytes32 internal constant LZ_PEER_XLAYER   = bytes32(uint256(uint160(XLayer.USDT0_OFT)));

    address internal plannerAgent;
    address internal sparkAgent;
    address internal sllAgent;

    address internal sllPAU_accessControls;
    address internal sllPAU_controller;
    address internal sllPAU_rateLimits;

    address internal spUSDTPAU_accessControls;
    address internal spUSDTPAU_almProxy;
    address internal spUSDTPAU_controller;
    address internal spUSDTPAU_rateLimits;

    function setUp() public virtual {
        vm.createSelectFork(getChain("mainnet").rpcUrl, _getBlock());

        deploymentPayload = address(new EthereumSparkSpUSDTPayload());

        EthereumSparkSpUSDTPayload.Report memory report = EthereumSparkSpUSDTPayload(deploymentPayload).report();

        plannerAgent     = report.plannerAgent;
        sparkAgent       = report.sparkAgent;
        sllAgent         = report.sllAgent;

        sllPAU_accessControls = report.sllPAU_accessControls;
        sllPAU_controller     = report.sllPAU_controller;
        sllPAU_rateLimits     = report.sllPAU_rateLimits;

        spUSDTPAU_accessControls = report.spUSDTPAU_accessControls;
        spUSDTPAU_almProxy       = report.spUSDTPAU_almProxy;
        spUSDTPAU_controller     = report.spUSDTPAU_controller;
        spUSDTPAU_rateLimits     = report.spUSDTPAU_rateLimits;

        vm.label(deploymentPayload,        "deploymentPayload");
        vm.label(plannerAgent,             "plannerAgent");
        vm.label(sparkAgent,               "sparkAgent");
        vm.label(sllAgent,                 "sllAgent");
        vm.label(sllPAU_accessControls,    "sllPAU.accessControls");
        vm.label(sllPAU_controller,        "sllPAU.controller");
        vm.label(sllPAU_rateLimits,        "sllPAU.rateLimits");
        vm.label(spUSDTPAU_accessControls, "spUSDTPAU.accessControls");
        vm.label(spUSDTPAU_almProxy,       "spUSDTPAU.almProxy");
        vm.label(spUSDTPAU_controller,     "spUSDTPAU.controller");
        vm.label(spUSDTPAU_rateLimits,     "spUSDTPAU.rateLimits");
        vm.label(Ethereum.SPARK_PROXY,     "sparkProxy");
        vm.label(Ethereum.ALM_PROXY,       "almProxy");
        vm.label(SPUSDT,                   "spUSDT");
    }

    function _getBlock() internal pure returns (uint256) {
        return 26483696; // Nov-24-2026 08:03:35 AM +UTC
    }

    /**********************************************************************************************/
    /*** Helper Functions                                                                       ***/
    /**********************************************************************************************/

    function _deployedContracts() internal view returns (address[] memory deployed) {
        deployed = new address[](10);

        deployed[0] = plannerAgent;
        deployed[1] = sparkAgent;
        deployed[2] = sllAgent;
        deployed[3] = sllPAU_accessControls;
        deployed[4] = sllPAU_controller;
        deployed[5] = sllPAU_rateLimits;
        deployed[6] = spUSDTPAU_accessControls;
        deployed[7] = spUSDTPAU_almProxy;
        deployed[8] = spUSDTPAU_controller;
        deployed[9] = spUSDTPAU_rateLimits;
    }

    function _agents() internal view returns (address[] memory agents) {
        agents = new address[](3);

        agents[0] = plannerAgent;
        agents[1] = sparkAgent;
        agents[2] = sllAgent;
    }

    // Role based access controlled contracts deployed by the deploymentPayload.
    function _accessControlled() internal view returns (address[] memory accessControlled) {
        accessControlled = new address[](5);

        accessControlled[0] = sllPAU_accessControls;
        accessControlled[1] = sllPAU_rateLimits;
        accessControlled[2] = spUSDTPAU_accessControls;
        accessControlled[3] = spUSDTPAU_almProxy;
        accessControlled[4] = spUSDTPAU_rateLimits;
    }

    function _roles() internal pure returns (bytes32[] memory roles) {
        roles = new bytes32[](3);

        roles[0] = DEFAULT_ADMIN_ROLE;
        roles[1] = ALLOCATOR_ROLE;
        roles[2] = CONTROLLER_ROLE;
    }

    function _layerZeroKey(bytes32 peer, uint32 eid) internal pure returns (bytes32) {
        return ILayerZeroFacet(Ethereum.LAYERZERO_FACET).getTransferRateLimitKey(
            Ethereum.USDT_OFT,
            peer,
            eid,
            Ethereum.USDT
        );
    }

}

contract EthereumSparkSpUSDTPayloadTest_Payload is EthereumSparkSpUSDTPayloadTestBase {

    function test_deploymentPayload_invalidChainId() external {
        vm.chainId(2);

        vm.expectRevert("EthereumSparkSpUSDTPayload/invalid-chain-id");
        new EthereumSparkSpUSDTPayload();
    }

    function test_deploymentPayload_deployedAddresses() external view {
        _assertDeployedContracts(_deployedContracts());

        IPAUFactory skyFactory   = IPAUFactory(SKY_PAU_FACTORY);
        IPAUFactory sparkFactory = IPAUFactory(SPARK_PAU_FACTORY);

        assertEq(skyFactory.beacon(),   SKY_BEACON);
        assertEq(sparkFactory.beacon(), SPARK_BEACON);

        // SLL PAU comes from the Sky PAUFactory only.

        assertEq(skyFactory.isAccessControls(sllPAU_accessControls), true);
        assertEq(skyFactory.isController(sllPAU_controller),         true);
        assertEq(skyFactory.isRateLimits(sllPAU_rateLimits),         true);

        assertEq(sparkFactory.isAccessControls(sllPAU_accessControls), false);
        assertEq(sparkFactory.isController(sllPAU_controller),         false);
        assertEq(sparkFactory.isRateLimits(sllPAU_rateLimits),         false);

        // spUSDT PAU comes from the Spark PAUFactory only.

        assertEq(sparkFactory.isAccessControls(spUSDTPAU_accessControls), true);
        assertEq(sparkFactory.isALMProxy(spUSDTPAU_almProxy),             true);
        assertEq(sparkFactory.isController(spUSDTPAU_controller),         true);
        assertEq(sparkFactory.isRateLimits(spUSDTPAU_rateLimits),         true);

        assertEq(skyFactory.isAccessControls(spUSDTPAU_accessControls), false);
        assertEq(skyFactory.isALMProxy(spUSDTPAU_almProxy),             false);
        assertEq(skyFactory.isController(spUSDTPAU_controller),         false);
        assertEq(skyFactory.isRateLimits(spUSDTPAU_rateLimits),         false);

        _assertAgentFactoryInstances(SkyEthereum.ADMINISTERED_AGENT_FACTORY, _agents());
    }

    function test_deploymentPayload_holdsNoRoles() external view {
        _assertHoldsNoRoles(deploymentPayload, _accessControlled(), _roles(), _agents());
    }

}

contract EthereumSparkSpUSDTPayloadTest_AdministeredAgents is EthereumSparkSpUSDTPayloadTestBase {

    function test_plannerAgent_roles() external view {
        address[] memory actors = new address[](2);
        actors[0] = Ethereum.PLANNER_WALLET;
        actors[1] = Ethereum.ALM_RELAYER_MULTISIG;

        address[] memory revokers = new address[](1);
        revokers[0] = Ethereum.SPARK_LOW_THRESHOLD_MULTISIG;

        _assertAgent(plannerAgent, Ethereum.SPARK_PROXY, actors, revokers, Ethereum.SPARK_MEDIUM_THRESHOLD_MULTISIG);
    }

    function test_sparkVaultsAgent_roles() external view {
        address[] memory actors = new address[](1);
        actors[0] = plannerAgent;

        address[] memory revokers = new address[](2);
        revokers[0] = Ethereum.SPARK_LOW_THRESHOLD_MULTISIG;
        revokers[1] = Ethereum.SOTER_REVOKER_MULTISIG;

        _assertAgent(sparkAgent, Ethereum.SPARK_PROXY, actors, revokers, Ethereum.SOTER_GRANTOR_MULTISIG);
    }

    function test_sllAgent_roles() external view {
        address[] memory actors = new address[](1);
        actors[0] = plannerAgent;

        address[] memory revokers = new address[](2);
        revokers[0] = Ethereum.SPARK_LOW_THRESHOLD_MULTISIG;
        revokers[1] = Ethereum.SOTER_REVOKER_MULTISIG;

        _assertAgent(sllAgent, Ethereum.SPARK_PROXY, actors, revokers, Ethereum.SOTER_GRANTOR_MULTISIG);
    }

    function test_agents_onlySparkProxyAdministers() external {
        _assertAgentsOnlyAdministeredBy(_agents(), Ethereum.SPARK_PROXY);
    }

}

contract EthereumSparkSpUSDTPayloadTest_SLLPAU is EthereumSparkSpUSDTPayloadTestBase {

    function test_sllPAU_initialization() external view {
        _assertControllerInitialization(sllPAU_controller, sllPAU_accessControls, Ethereum.ALM_PROXY, sllPAU_rateLimits, SKY_BEACON);
    }

    function test_sllPAU_roles() external view {
        _assertOnlyMember(sllPAU_accessControls, DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);
        _assertOnlyMember(sllPAU_accessControls, ALLOCATOR_ROLE,     sllAgent);

        _assertOnlyMember(sllPAU_rateLimits, DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);
        _assertOnlyMember(sllPAU_rateLimits, CONTROLLER_ROLE,    sllPAU_controller);

        _assertRoleAdmin(sllPAU_accessControls, DEFAULT_ADMIN_ROLE, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(sllPAU_accessControls, ALLOCATOR_ROLE,     DEFAULT_ADMIN_ROLE);

        _assertRoleAdmin(sllPAU_rateLimits, DEFAULT_ADMIN_ROLE, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(sllPAU_rateLimits, CONTROLLER_ROLE,    DEFAULT_ADMIN_ROLE);
    }

    function test_sllPAU_integrations() external view {
        _assertControllerMatchesBeacon(sllPAU_controller, SKY_BEACON, new bytes32[](0));
    }

    function test_sllPAU_rateLimits() external view {
        ISwapAssetFacet swapAssetFacet = ISwapAssetFacet(Ethereum.SWAP_ASSET_FACET);

        _assertRateLimit(
            sllPAU_rateLimits,
            swapAssetFacet.getInitiateSwapRateLimitKey(Ethereum.USDS, spUSDTPAU_almProxy, spUSDTPAU_controller, Ethereum.USDT),
            10_000_000e18,
            uint256(200_000_000e18) / 1 days
        );
        _assertRateLimit(
            sllPAU_rateLimits,
            swapAssetFacet.getInitiateSwapRateLimitKey(Ethereum.USDT, spUSDTPAU_almProxy, spUSDTPAU_controller, Ethereum.USDS),
            10_000_000e6,
            uint256(200_000_000e6) / 1 days
        );
    }

}

contract EthereumSparkSpUSDTPayloadTest_SpUSDTPAU is EthereumSparkSpUSDTPayloadTestBase {

    function test_spUSDTPAU_initialization() external view {
        _assertControllerInitialization(spUSDTPAU_controller, spUSDTPAU_accessControls, spUSDTPAU_almProxy, spUSDTPAU_rateLimits, SPARK_BEACON);
    }

    function test_spUSDTPAU_roles() external view {
        _assertOnlyMember(spUSDTPAU_accessControls, DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);
        _assertOnlyMember(spUSDTPAU_accessControls, ALLOCATOR_ROLE,     sparkAgent);

        _assertOnlyMember(spUSDTPAU_almProxy, DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);
        _assertOnlyMember(spUSDTPAU_almProxy, CONTROLLER_ROLE,    spUSDTPAU_controller);

        _assertOnlyMember(spUSDTPAU_rateLimits, DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);
        _assertOnlyMember(spUSDTPAU_rateLimits, CONTROLLER_ROLE,    spUSDTPAU_controller);

        _assertRoleAdmin(spUSDTPAU_accessControls, DEFAULT_ADMIN_ROLE, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(spUSDTPAU_accessControls, ALLOCATOR_ROLE,     DEFAULT_ADMIN_ROLE);

        _assertRoleAdmin(spUSDTPAU_almProxy, DEFAULT_ADMIN_ROLE, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(spUSDTPAU_almProxy, CONTROLLER_ROLE,    DEFAULT_ADMIN_ROLE);

        _assertRoleAdmin(spUSDTPAU_rateLimits, DEFAULT_ADMIN_ROLE, DEFAULT_ADMIN_ROLE);
        _assertRoleAdmin(spUSDTPAU_rateLimits, CONTROLLER_ROLE,    DEFAULT_ADMIN_ROLE);
    }

    function test_spUSDTPAU_integrations() external view {
        bytes32[] memory ids = new bytes32[](3);
        ids[0] = "ERC4626_FACET";
        ids[1] = "SPARK_VAULT_FACET";
        ids[2] = "TRANSFER_ASSET_FACET";

        _assertControllerMatchesBeacon(spUSDTPAU_controller, SPARK_BEACON, ids);
    }

    function test_spUSDTPAU_rateLimits() external view {
        _assertRateLimit(
            spUSDTPAU_rateLimits,
            IERC4626Controller(spUSDTPAU_controller).erc4626_getDepositRateLimitKey(Ethereum.SUSDS, Ethereum.USDS),
            type(uint256).max,
            0
        );
        _assertRateLimit(
            spUSDTPAU_rateLimits,
            IERC4626Controller(spUSDTPAU_controller).erc4626_getWithdrawRateLimitKey(Ethereum.SUSDS),
            type(uint256).max,
            0
        );
        _assertRateLimit(
            spUSDTPAU_rateLimits,
            ISparkVaultController(spUSDTPAU_controller).sparkVault_getTakeRateLimitKey(SPUSDT),
            10_000_000e6,
            uint256(200_000_000e6) / 1 days
        );
        _assertRateLimit(
            spUSDTPAU_rateLimits,
            ITransferAssetController(spUSDTPAU_controller).transferAsset_getTransferRateLimitKey(Ethereum.USDT, SPUSDT),
            10_000_000e6,
            uint256(200_000_000e6) / 1 days
        );

        _assertRateLimit(spUSDTPAU_rateLimits, _layerZeroKey(LZ_PEER_ARBITRUM, LZ_EID_ARBITRUM), 5_000_000e6, uint256(25_000_000e6) / 1 days);
        _assertRateLimit(spUSDTPAU_rateLimits, _layerZeroKey(LZ_PEER_XLAYER, LZ_EID_XLAYER),     5_000_000e6, uint256(25_000_000e6) / 1 days);

        ISwapAssetFacet swapAssetFacet = ISwapAssetFacet(Ethereum.SWAP_ASSET_FACET);

        _assertRateLimit(
            spUSDTPAU_rateLimits,
            swapAssetFacet.getCompleteSwapRateLimitKey(Ethereum.USDT, Ethereum.ALM_PROXY, Ethereum.USDS),
            10_000_000e6,
            uint256(200_000_000e6) / 1 days
        );

        _assertRateLimit(
            spUSDTPAU_rateLimits,
            swapAssetFacet.getCompleteSwapRateLimitKey(Ethereum.USDS, Ethereum.ALM_PROXY, Ethereum.USDT),
            10_000_000e18,
            uint256(200_000_000e18) / 1 days
        );
    }

    function test_spUSDTPAU_erc4626_maxExchangeRate() external view {
        assertEq(IERC4626Controller(spUSDTPAU_controller).erc4626_EXCHANGE_RATE_PRECISION(),          1e36);
        assertEq(IERC4626Controller(spUSDTPAU_controller).erc4626_getMaxExchangeRate(Ethereum.SUSDS), 1e76);
    }

}

contract EthereumSparkSpUSDTPayloadTest_E2E is EthereumSparkSpUSDTPayloadTestBase {

    function setUp() public override {
        super.setUp();

        deal(Ethereum.USDT, spUSDTPAU_almProxy, 1_000_000e6);
    }

    // The planner hot wallet reaches the spUSDT PAU only through plannerAgent -> sparkAgent.
    function test_e2e_planner_cannotBypassAgents() external {
        bytes memory transferCall = abi.encodeCall(
            ITransferAssetController.transferAsset_transfer,
            (Ethereum.USDT, SPUSDT, 1_000_000e6)
        );

        // Not an allocator of the spUSDT PAU.
        vm.prank(Ethereum.PLANNER_WALLET);
        vm.expectRevert(
            abi.encodeWithSelector(
                IFacet.AccessControlUnauthorizedAccount.selector, Ethereum.PLANNER_WALLET, ALLOCATOR_ROLE
            )
        );
        ITransferAssetController(spUSDTPAU_controller).transferAsset_transfer(Ethereum.USDT, SPUSDT, 1_000_000e6);

        // Not an actor of sparkAgent.
        vm.prank(Ethereum.PLANNER_WALLET);
        vm.expectRevert(IAdministeredAgentLike.NotActor.selector);
        IAdministeredAgentLike(sparkAgent).call(spUSDTPAU_controller, transferCall);

        // plannerAgent is not an allocator of the spUSDT PAU either.
        vm.prank(Ethereum.PLANNER_WALLET);
        vm.expectRevert(
            abi.encodeWithSelector(IFacet.AccessControlUnauthorizedAccount.selector, plannerAgent, ALLOCATOR_ROLE)
        );
        IAdministeredAgentLike(plannerAgent).call(spUSDTPAU_controller, transferCall);
    }

    function test_e2e_planner_transfersUSDTToSpUSDT() external {
        bytes32 transferKey = ITransferAssetController(spUSDTPAU_controller)
            .transferAsset_getTransferRateLimitKey(Ethereum.USDT, SPUSDT);

        uint256 vaultBalance = IERC20Like(Ethereum.USDT).balanceOf(SPUSDT);

        assertEq(IERC20Like(Ethereum.USDT).balanceOf(spUSDTPAU_almProxy), 1_000_000e6);

        _callThroughPlannerAgent(
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Ethereum.USDT, SPUSDT, 1_000_000e6))
        );

        assertEq(IERC20Like(Ethereum.USDT).balanceOf(spUSDTPAU_almProxy), 0);
        assertEq(IERC20Like(Ethereum.USDT).balanceOf(SPUSDT),             vaultBalance + 1_000_000e6);

        assertEq(IRateLimits(spUSDTPAU_rateLimits).getCurrentRateLimit(transferKey), 10_000_000e6 - 1_000_000e6);
    }

    function test_e2e_planner_erc4626DepositWithdrawRedeemCycle() external {
        ISUSDSLike susds = ISUSDSLike(Ethereum.SUSDS);
        IERC20Like usds  = IERC20Like(Ethereum.USDS);

        bytes32 depositKey  = IERC4626Controller(spUSDTPAU_controller).erc4626_getDepositRateLimitKey(Ethereum.SUSDS, Ethereum.USDS);
        bytes32 withdrawKey = IERC4626Controller(spUSDTPAU_controller).erc4626_getWithdrawRateLimitKey(Ethereum.SUSDS);

        deal(Ethereum.USDS, spUSDTPAU_almProxy, 1_000_000e18);

        uint256 totalAssets = susds.totalAssets();
        uint256 totalSupply = susds.totalSupply();

        assertEq(susds.balanceOf(spUSDTPAU_almProxy), 0);

        // Deposit

        uint256 expectedShares = susds.previewDeposit(1_000_000e18);

        uint256 shares = abi.decode(
            _callThroughPlannerAgent(
                abi.encodeCall(IERC4626Controller.erc4626_deposit, (Ethereum.SUSDS, 1_000_000e18, expectedShares))
            ),
            (uint256)
        );

        assertEq(shares, expectedShares);

        assertEq(usds.balanceOf(spUSDTPAU_almProxy),  0);
        assertEq(susds.balanceOf(spUSDTPAU_almProxy), shares);

        assertEq(usds.allowance(spUSDTPAU_almProxy, Ethereum.SUSDS), 0);

        assertEq(susds.totalSupply(), totalSupply + shares);
        assertEq(susds.totalAssets(), totalAssets + 1_000_000e18 - 1);

        // Withdraw

        uint256 expectedSharesBurned = susds.previewWithdraw(400_000e18);

        uint256 sharesBurned = abi.decode(
            _callThroughPlannerAgent(
                abi.encodeCall(IERC4626Controller.erc4626_withdraw, (Ethereum.SUSDS, 400_000e18, expectedSharesBurned))
            ),
            (uint256)
        );

        assertEq(sharesBurned, expectedSharesBurned);

        assertEq(usds.balanceOf(spUSDTPAU_almProxy),  400_000e18);
        assertEq(susds.balanceOf(spUSDTPAU_almProxy), shares - sharesBurned);

        // Redeem the remaining shares

        uint256 remainingShares = susds.balanceOf(spUSDTPAU_almProxy);
        uint256 expectedAssets  = susds.previewRedeem(remainingShares);

        uint256 assets = abi.decode(
            _callThroughPlannerAgent(
                abi.encodeCall(IERC4626Controller.erc4626_redeem, (Ethereum.SUSDS, remainingShares, expectedAssets))
            ),
            (uint256)
        );

        assertEq(assets, expectedAssets);

        assertEq(usds.balanceOf(spUSDTPAU_almProxy),  400_000e18 + assets);
        assertEq(susds.balanceOf(spUSDTPAU_almProxy), 0);

        assertEq(susds.totalSupply(), totalSupply);

        // Same block, so no yield accrues and only rounding is lost.
        assertEq(usds.balanceOf(spUSDTPAU_almProxy), 1_000_000e18 - 2);

        assertEq(IRateLimits(spUSDTPAU_rateLimits).getCurrentRateLimit(depositKey),  type(uint256).max);
        assertEq(IRateLimits(spUSDTPAU_rateLimits).getCurrentRateLimit(withdrawKey), type(uint256).max);
    }

    function test_e2e_planner_sparkVaultTake() external {
        ISparkVaultLike spUSDT = ISparkVaultLike(SPUSDT);
        IERC20Like      usdt   = IERC20Like(Ethereum.USDT);

        bytes32 takeKey = ISparkVaultController(spUSDTPAU_controller).sparkVault_getTakeRateLimitKey(SPUSDT);

        // The deploymentPayload does not grant the TAKER_ROLE, so the spUSDT admin has to.
        vm.startPrank(Ethereum.SPARK_PROXY);
        spUSDT.grantRole(spUSDT.TAKER_ROLE(), spUSDTPAU_almProxy);
        vm.stopPrank();

        // Top up spUSDT so the take does not depend on its current idle liquidity.
        uint256 vaultBalance = usdt.balanceOf(SPUSDT) + 1_000_000e6;
        uint256 almBalance   = usdt.balanceOf(spUSDTPAU_almProxy);

        deal(Ethereum.USDT, SPUSDT, vaultBalance);

        uint256 totalAssets = spUSDT.totalAssets();
        uint256 totalSupply = spUSDT.totalSupply();

        _callThroughPlannerAgent(abi.encodeCall(ISparkVaultController.sparkVault_take, (SPUSDT, 1_000_000e6)));

        assertEq(usdt.balanceOf(SPUSDT),            vaultBalance - 1_000_000e6);
        assertEq(usdt.balanceOf(spUSDTPAU_almProxy), almBalance   + 1_000_000e6);

        // Taking moves idle liquidity out, it does not change the vault's accounting.
        assertEq(spUSDT.totalAssets(), totalAssets);
        assertEq(spUSDT.totalSupply(), totalSupply);

        // The rate limit is consumed by the taken amount.
        assertEq(IRateLimits(spUSDTPAU_rateLimits).getCurrentRateLimit(takeKey), 10_000_000e6 - 1_000_000e6);
    }

    /**********************************************************************************************/
    /*** Helper Functions                                                                       ***/
    /**********************************************************************************************/

    // Calls the spUSDT PAU Controller as the planner hot wallet through plannerAgent -> sparkAgent,
    // and returns the Controller's return data.
    function _callThroughPlannerAgent(bytes memory controllerCall) internal returns (bytes memory) {
        return _callThroughAgents(Ethereum.PLANNER_WALLET, plannerAgent, sparkAgent, spUSDTPAU_controller, controllerCall);
    }

}
