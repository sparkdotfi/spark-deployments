// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ERC1967Proxy } from "../../../lib/diamond-pau/lib/openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IALMProxy }       from "../../../lib/diamond-pau/src/interfaces/IALMProxy.sol";
import { IPAUFactory }     from "../../../lib/diamond-pau/src/interfaces/IPAUFactory.sol";
import { IController }     from "../../../lib/diamond-pau/src/interfaces/IController.sol";
import { IRateLimits }     from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";
import { IAccessControls } from "../../../lib/diamond-pau/src/interfaces/IAccessControls.sol";

import { ISparkVaultController }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ITransferAssetController } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";

interface IAdministeredAgent {

    function addActor(address account) external;

    function addAdmin(address account) external;

    function addGrantor(address account) external;

    function addRevoker(address account) external;

    function adminCount() external view returns (uint256);

    function getAdmin(uint256 index) external view returns (address);

    function removeAdmin(address account) external;

}

interface IAdministeredAgentFactory {

    function deploy(address admin, bytes32 salt) external returns (address administeredAgent);

}

interface IERC20 {

    function approve(address spender, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

}

interface ISparkVault {

    function SETTER_ROLE() external view returns (bytes32);

    function TAKER_ROLE() external view returns (bytes32);

    function deposit(uint256 assets, address receiver) external returns (uint256 shares);

    function grantRole(bytes32 role, address account) external;

    function initialize(address asset, string memory name, string memory symbol, address admin) external;

    function setDepositCap(uint256 newCap) external;

    function setVsrBounds(uint256 minVsr, uint256 maxVsr) external;

}

interface ISPUSDGPAUController is IController, ISparkVaultController, ITransferAssetController {}

/**
 * @title  XLayerSparkSpUSDGPayload
 * @notice One-shot deployment payload for X Layer. In its constructor it deploys the spUSDG PAU
 *         AdministeredAgent and the segregated spUSDG PAU, deploys spUSDG, configures their roles,
 *         facets, parameters and rate limits, seeds spUSDG with 1 USDG, then hands all admin
 *         rights to the Spark Executor and revokes its own.
 * @dev    The seed is deposited from USDG held by this contract, so the deployer must transfer
 *         `SEED_AMOUNT` USDG to the payload's deterministic address before deploying it.
 */
contract XLayerSparkSpUSDGPayload {

    /**********************************************************************************************/
    /*** Constants                                                                              ***/
    /**********************************************************************************************/

    uint256 internal constant XLAYER = 196;

    // Roles

    bytes32 internal constant DEFAULT_ADMIN_ROLE = 0x00;
    bytes32 internal constant ALLOCATOR_ROLE     = keccak256("ALLOCATOR_ROLE");

    bytes32 internal constant SPUSDG_ADMINISTERED_AGENT_SALT = keccak256("spark.xlayer.spUSDGAdministeredAgent");

    // spUSDG PAU Configuration

    bytes32 internal constant SPUSDG_PAU_SALT = keccak256("spark.xlayer.spUSDGPAU");

    // spUSDG configuration

    string internal constant SPUSDG_NAME   = "Spark Savings USDG";
    string internal constant SPUSDG_SYMBOL = "spUSDG";

    uint256 internal constant MIN_VSR       = 1e27;                              // 0% APY
    uint256 internal constant MAX_VSR       = 1.000000001847694957439350563e27;  // 6% APY, bc -l <<< 'scale=27; e( l(1.06)/(60 * 60 * 24 * 365) )'
    uint256 internal constant DEPOSIT_CAP   = 500_000_000e6;
    uint256 internal constant SEED_AMOUNT   = 1e6;
    address internal constant SEED_RECEIVER = address(1);

    /**********************************************************************************************/
    /*** Deployed contracts                                                                     ***/
    /**********************************************************************************************/

    struct Report {
        address agent;
        address spUSDG;
        address spUSDGPAU_accessControls;
        address spUSDGPAU_almProxy;
        address spUSDGPAU_controller;
        address spUSDGPAU_rateLimits;
    }

    Report internal _report;

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    constructor() {
        require(block.chainid == XLAYER, "XLayerSparkSpUSDGPayload/invalid-chain-id");

        // Step 1: Deploy the AdministeredAgent with the payload as temporary admin

        _report.agent = IAdministeredAgentFactory(XLayer.SPARK_ADMINISTERED_AGENT_FACTORY).deploy(
            address(this),
            SPUSDG_ADMINISTERED_AGENT_SALT
        );

        // Step 2: Deploy the spUSDG PAU with the payload as temporary admin

        IPAUFactory pauFactory = IPAUFactory(XLayer.SPARK_PAU_FACTORY);

        _report.spUSDGPAU_controller     = pauFactory.deployPAU(address(this), SPUSDG_PAU_SALT);
        _report.spUSDGPAU_accessControls = IController(_report.spUSDGPAU_controller).accessControls();
        _report.spUSDGPAU_almProxy       = IController(_report.spUSDGPAU_controller).proxy();
        _report.spUSDGPAU_rateLimits     = IController(_report.spUSDGPAU_controller).rateLimits();

        // Step 3: Deploy spUSDG with the payload as temporary admin

        _report.spUSDG = address(new ERC1967Proxy(
            XLayer.SPARK_VAULT_V2_IMPL,
            abi.encodeCall(ISparkVault.initialize, (XLayer.USDG, SPUSDG_NAME, SPUSDG_SYMBOL, address(this)))
        ));

        // Step 4: Configure the AdministeredAgent

        _configureAdministeredAgent();

        // Step 5: Configure the spUSDG PAU and spUSDG

        _configureSpUSDGPAU();

        _configureSpUSDG();

        // Step 6: Seed spUSDG

        _seedSpUSDG();

        // Step 7: Hand admin rights over to the Spark Executor and revoke the payload's admin role

        _handoffAdministeredAgent();

        _handoff(_report.spUSDGPAU_accessControls, XLayer.SPARK_EXECUTOR);
        _handoff(_report.spUSDGPAU_almProxy,       XLayer.SPARK_EXECUTOR);
        _handoff(_report.spUSDGPAU_rateLimits,     XLayer.SPARK_EXECUTOR);
        _handoff(_report.spUSDG,                   XLayer.SPARK_EXECUTOR);
    }

    function report() external view returns (Report memory) {
        return _report;
    }

    /**********************************************************************************************/
    /*** Configuration helpers                                                                  ***/
    /**********************************************************************************************/

    function _configureAdministeredAgent() internal {
        IAdministeredAgent agent = IAdministeredAgent(_report.agent);

        agent.addAdmin(XLayer.SPARK_EXECUTOR);
        agent.addActor(XLayer.ALM_RELAYER_MULTISIG);
        agent.addGrantor(XLayer.PAU_GRANTOR_MULTISIG);
        agent.addRevoker(XLayer.ALM_FREEZER_MULTISIG);
    }

    function _configureSpUSDGPAU() internal {
        IAccessControls      accessControls = IAccessControls(_report.spUSDGPAU_accessControls);
        IALMProxy            almProxy       = IALMProxy(_report.spUSDGPAU_almProxy);
        ISPUSDGPAUController controller     = ISPUSDGPAUController(_report.spUSDGPAU_controller);
        IRateLimits          rateLimits     = IRateLimits(_report.spUSDGPAU_rateLimits);

        // Roles configuration

        almProxy.grantRole(almProxy.CONTROLLER(),     _report.spUSDGPAU_controller);
        rateLimits.grantRole(rateLimits.CONTROLLER(), _report.spUSDGPAU_controller);
        accessControls.grantRole(ALLOCATOR_ROLE,      _report.agent);

        // Onboarding facets

        bytes32[] memory integrationIds = new bytes32[](2);
        integrationIds[0] = "TRANSFER_ASSET_FACET";
        integrationIds[1] = "SPARK_VAULT_FACET";

        controller.updateIntegrations(integrationIds);

        // SparkVault rate limits configuration
        rateLimits.setUnlimitedRateLimitData(controller.sparkVault_getTakeRateLimitKey(_report.spUSDG));

        // TransferAsset rate limits configuration
        rateLimits.setUnlimitedRateLimitData(controller.transferAsset_getTransferRateLimitKey(XLayer.USDG, _report.spUSDG));
    }

    function _configureSpUSDG() internal {
        ISparkVault spUSDG = ISparkVault(_report.spUSDG);

        spUSDG.setVsrBounds(MIN_VSR, MAX_VSR);
        spUSDG.setDepositCap(DEPOSIT_CAP);

        spUSDG.grantRole(spUSDG.TAKER_ROLE(),  _report.spUSDGPAU_almProxy);
        spUSDG.grantRole(spUSDG.SETTER_ROLE(), _report.agent);
    }

    function _seedSpUSDG() internal {
        require(IERC20(XLayer.USDG).balanceOf(address(this)) >= SEED_AMOUNT, "XLayerSparkSpUSDGPayload/seed-not-funded");

        IERC20(XLayer.USDG).approve(_report.spUSDG, SEED_AMOUNT);

        uint256 shares = ISparkVault(_report.spUSDG).deposit(SEED_AMOUNT, SEED_RECEIVER);

        require(shares == SEED_AMOUNT, "XLayerSparkSpUSDGPayload/seed-shares-mismatch");
    }

    function _handoffAdministeredAgent() internal {
        IAdministeredAgent agent = IAdministeredAgent(_report.agent);

        agent.removeAdmin(address(this));

        require(agent.adminCount() == 1,                     "agent-admin-count-not-one");
        require(agent.getAdmin(0)  == XLayer.SPARK_EXECUTOR, "agent-admin-not-spark-executor");
    }

    function _handoff(address target_, address admin_) internal {
        IAccessControls target = IAccessControls(target_);

        target.grantRole(DEFAULT_ADMIN_ROLE,  admin_);
        target.revokeRole(DEFAULT_ADMIN_ROLE, address(this));

        require(target.getRoleMemberCount(DEFAULT_ADMIN_ROLE)     == 1,     "default-admin-role-incorrect-count");
        require(target.hasRole(DEFAULT_ADMIN_ROLE, admin_)        == true,  "admin-not-set");
        require(target.hasRole(DEFAULT_ADMIN_ROLE, address(this)) == false, "payload-still-admin");
    }

}
