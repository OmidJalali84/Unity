// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {Pyramid} from "../../src/Pyramid.sol";

interface IPyramid {
    function claimRewards() external;
    function upgradePlan(uint256, Pyramid.PlanType) external;
    function owner() external view returns (address);
}

contract Hii is Test {
    IPyramid frv;
    IERC20 dai;

    function setUp() public {
        dai = IERC20(0x320f0Ed6Fc42b0857e2b598B5DA85103203cf5d3);
        frv = IPyramid(0xB9b73Ba2DcEfF1AfCEa976429D565C6Fcc313394);
    }

    function testForkActiveAnotherPlan() public {
        vm.startPrank(0x6Ac97c57138BD707680A10A798bAf24aCe62Ae9D);
        console.log(frv.owner());
        // dai.approve(address(frv), 105e18);
        // frv.upgradePlan(100e18, Pyramid.PlanType.TOKEN);
        vm.stopPrank();
    }
}
