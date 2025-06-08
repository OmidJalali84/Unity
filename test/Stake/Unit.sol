// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {Pyramid} from "../../src/Pyramid.sol";
import {DAI} from "../mocks/DAI.sol";

contract StakeUnitTest is Test {
    Pyramid frv;
    DAI dai;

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
        dai = new DAI(daiHolder, 1e50);
        frv = new Pyramid(businessWallet, address(dai), supportWallet);

        vm.prank(daiHolder);
        dai.transfer(supportWallet, 1e30);
        vm.prank(supportWallet);
        dai.approve(address(frv), 1e50);
    }

    function fundDAI(address user) public {
        vm.prank(daiHolder);
        dai.transfer(user, FUND_AMOUNT);
    }

    function fundDAI(address user, uint256 amount) public {
        vm.prank(daiHolder);
        dai.transfer(user, amount);
    }

    function testStake() public {
        fundDAI(user1, 1000e18);

        uint256 userbalance1 = dai.balanceOf(user1);
        uint256 supportBalance1 = dai.balanceOf(supportWallet);
        uint256 ownerBalance1 = dai.balanceOf(businessWallet);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.stake(700e18, businessWallet);
        vm.stopPrank();
        uint256 userbalance2 = dai.balanceOf(user1);
        uint256 supportBalance2 = dai.balanceOf(supportWallet);
        uint256 ownerBalance2 = dai.balanceOf(businessWallet);

        assertEq(userbalance1 - userbalance2, 700e18);
        assertEq(supportBalance2 - supportBalance1, (700e18 * 80) / 100);
        assertEq(ownerBalance2 - ownerBalance1, ((700e18 * 20) / 100) - 7e17);

        vm.warp(block.timestamp + 3 days);

        vm.prank(businessWallet);
        frv.openClaim();

        vm.expectRevert("Nothing to claim");
        vm.prank(user1);
        frv.claimRewards();

        vm.warp(block.timestamp + 28 days);

        vm.prank(user1);
        frv.claimRewards();
        uint256 userbalance3 = dai.balanceOf(user1);
        uint256 supportBalance3 = dai.balanceOf(supportWallet);

        assertEq(userbalance3 - userbalance2, (700e18 * 5) / 100);
        assertEq(supportBalance2 - supportBalance3, (700e18 * 5) / 100);
    }

    function testRemoveAfterMoreThan2Times() public {
        fundDAI(user1, 5000e18);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.stake(5000e18, businessWallet);
        vm.stopPrank();

        vm.prank(businessWallet);
        frv.openClaim();

        vm.startPrank(user1);
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.startPrank(user1);
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.startPrank(user1);
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        frv.claimRewards();
        vm.warp(block.timestamp + 31 days);
        vm.expectRevert("Nothing to claim");
        frv.claimRewards();
    }
}
