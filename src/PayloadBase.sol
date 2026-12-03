// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IAccessControls } from "../lib/diamond-pau/src/interfaces/IAccessControls.sol";

abstract contract PayloadBase {

    /**********************************************************************************************/
    /*** Constants                                                                              ***/
    /**********************************************************************************************/

    bytes32 internal constant DEFAULT_ADMIN_ROLE = 0x00;

    /**********************************************************************************************/
    /*** Helper Functions                                                                       ***/
    /**********************************************************************************************/

    function _transferAdminRole(address target_, address admin_) internal {
        IAccessControls target = IAccessControls(target_);

        target.grantRole(DEFAULT_ADMIN_ROLE,  admin_);
        target.revokeRole(DEFAULT_ADMIN_ROLE, address(this));

        require(target.getRoleMemberCount(DEFAULT_ADMIN_ROLE)     == 1,     "default-admin-role-incorrect-count");
        require(target.hasRole(DEFAULT_ADMIN_ROLE, admin_)        == true,  "admin-not-set");
        require(target.hasRole(DEFAULT_ADMIN_ROLE, address(this)) == false, "payload-still-admin");
    }

}
