// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

interface IPyramid {
    function claimRewards() external;
}

contract StakeUnitTest is Test {
    IPyramid frv;
    IERC20 dai;

    address owner = address(1);
    address businessWallet = address(2);
    address daiHolder = address(4);
    address supportWallet = address(3);

    address user1 = address(5);
    address user2 = address(6);
    address user3 = address(7);
    address user4 = address(8);
    address user5 = address(9);
    address user6 = address(10);
    address user7 = address(11);
    address user8 = address(12);
    address user9 = address(13);
    address user10 = address(14);
    address user11 = address(15);
    address user12 = address(16);
    address user13 = address(17);
    address user14 = address(18);
    address user15 = address(19);
    address user16 = address(20);
    address user17 = address(21);
    address user18 = address(22);
    address user19 = address(23);
    address user20 = address(24);
    address user21 = address(25);
    address user22 = address(26);
    address user23 = address(27);
    address user24 = address(28);
    address user25 = address(29);

    uint256 ENTR_AMOUNT = 150e18;
    uint256 FUND_AMOUNT = 10000e18;

    function setUp() public {
        dai = IERC20(0x320f0Ed6Fc42b0857e2b598B5DA85103203cf5d3);
        frv = IPyramid(0x0250d9776989a3Cc5Ee3DeAEe98Ed2be78F706C5);
    }

    function fundDAI(address user) public {
        vm.prank(daiHolder);
        dai.transfer(user, FUND_AMOUNT);
    }

    function fundDAI(address user, uint256 amount) public {
        vm.prank(daiHolder);
        dai.transfer(user, amount);
    }

    function testForkStake() public {
        vm.prank(0x81878429C68350DdB41Aaaf05cF2f03bf37e72D5);
        frv.claimRewards();
    }
}
