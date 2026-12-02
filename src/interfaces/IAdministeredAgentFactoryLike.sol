// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

interface IAdministeredAgentFactoryLike {

    function deploy(address admin, bytes32 salt) external returns (address administeredAgent);

    function isInstance(address instance) external view returns (bool);

}
