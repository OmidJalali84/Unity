// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {Pyramid} from "../../../../src/Pyramid.sol";
import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {DAI} from "../../mocks/DAI.sol";

contract HandlerReferral is Test {
    Pyramid frv;
    DAI dai;
    address defi = address(1000);
    address businessWallet = address(2);
    address daiHolder = address(4);
    address supportWallet = address(3);

    constructor() {
        dai = new DAI(daiHolder, type(uint256).max);

        frv = new Pyramid(businessWallet, address(dai), supportWallet);

        vm.startPrank(daiHolder);
        dai.approve(address(frv), type(uint256).max);
        frv.addLiquidity(50e18);
        vm.stopPrank();
    }

    function fundDAI(address user, uint256 amount) internal {
        vm.prank(daiHolder);
        dai.transfer(user, amount);
    }

    function register(address user, uint256 registerAmount) public {
        vm.assume(user != address(0) && user != businessWallet && user != daiHolder);

        registerAmount = bound(registerAmount, 50e18, 10000e18);

        address[] memory registeredUsers = frv.getUsers();

        address upline = businessWallet;
        if (registeredUsers.length != 1) {
            uint256 rand = uint256(keccak256(abi.encodePacked(block.timestamp, registeredUsers.length)));
            uint256 chosenIndex = rand % registeredUsers.length;
            upline = registeredUsers[chosenIndex];
        }

        string memory username = string(abi.encodePacked(user));

        uint256 rand2 = uint256(keccak256(abi.encodePacked(block.timestamp, registeredUsers.length)));
        uint256 chosenIndex2 = rand2 % 3;

        Pyramid.PlanType plan = chosenIndex2 == 0
            ? Pyramid.PlanType.TOKEN
            : chosenIndex2 == 0 ? Pyramid.PlanType.POINT : Pyramid.PlanType.STAKE;

        if (plan == Pyramid.PlanType.TOKEN) {
            vm.assume(!frv.getUser(user).tokenPlan.isActive);
        }
        if (plan == Pyramid.PlanType.POINT) {
            vm.assume(!frv.getUser(user).pointPlan.isActive);
        }
        if (plan == Pyramid.PlanType.STAKE) {
            vm.assume(!frv.getUser(user).stakePlan.isActive);
        }
        vm.prank(daiHolder);
        frv.register(user, businessWallet, registerAmount, username, plan);
    }
}
