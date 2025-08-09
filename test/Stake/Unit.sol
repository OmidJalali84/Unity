// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {Unity} from "../../src/Unity.sol";
import {DAI} from "../mocks/DAI.sol";

contract StakeUnitTest is Test {
    Unity frv;
    DAI dai;

    address owner = address(1);
    address businessWallet = address(2);
    address daiHolder = address(4);
    address supportWallet = address(3);
    address feeWallet = address(100);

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

    uint256 ENTR_AMOUNT = 150e6;
    uint256 FUND_AMOUNT = 10000e6;

    function setUp() public {
        dai = new DAI(daiHolder, 1e50);
        frv = new Unity(businessWallet, address(dai), supportWallet, feeWallet);

        vm.prank(daiHolder);
        dai.transfer(supportWallet, 1e30);
        vm.prank(supportWallet);
        dai.approve(address(frv), 1e50);

        fundDAI(businessWallet, 100e6);
        vm.startPrank(businessWallet);
        dai.approve(address(frv), 10e30);
        frv.addLiquidity(50e6);
        vm.stopPrank();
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
        fundDAI(user1, 10000e6);

        uint256 userbalance1 = dai.balanceOf(user1);
        uint256 supportBalance1 = dai.balanceOf(supportWallet);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.register(user1, businessWallet, 5000e6, "Hiiii", Unity.PlanType.STAKE);
        vm.stopPrank();
        uint256 userbalance2 = dai.balanceOf(user1);
        uint256 supportBalance2 = dai.balanceOf(supportWallet);

        assertEq(userbalance1 - userbalance2, 5000e6);
        assertEq(supportBalance2 - supportBalance1, 5000e6 * 75 / 100);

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

        assertEq(userbalance3 - userbalance2, (5000e6 * 7) / 100);
        assertEq(supportBalance2 - supportBalance3, (5000e6 * 7) / 100);
    }

    function test_StakeMore() public {
        fundDAI(user1, 10000e6);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.register(user1, businessWallet, 5000e6, "Hiiii", Unity.PlanType.STAKE);
        frv.stakeMore(1000e6);
        vm.stopPrank();
    }

    function testDistributeStake() public {
        fundDAI(user1, 10000e6);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.register(user1, businessWallet, 5000e6, "Hiiii", Unity.PlanType.STAKE);
        vm.stopPrank();

        uint256 balance1 = dai.balanceOf(user1);
        fundDAI(user2, 5000e6);
        vm.startPrank(user2);
        dai.approve(address(frv), 1e30);
        frv.register(user2, user1, 1000e6, "Hiiii2", Unity.PlanType.STAKE);
        vm.stopPrank();
        uint256 balance2 = dai.balanceOf(user1);

        vm.assertEq(balance2 - balance1, 25e6 * 9 / 10);
    }

    function testClaimAfter2Months() public {
        fundDAI(user1, 5000e6);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.register(user1, businessWallet, 5000e6, "Hiiii", Unity.PlanType.STAKE);
        vm.stopPrank();

        vm.prank(businessWallet);
        frv.openClaim();

        uint256 balance1 = dai.balanceOf(user1);
        vm.warp(block.timestamp + 61 days);
        // assertEq(frv.availableRewards(user1), 5000e6 * 2 * 7 / 100);
        // assertEq(frv.totalAvailableRewards(), 5000e6 * 2 * 7 / 100);
        vm.prank(user1);
        frv.claimRewards();
        // uint256 balance2 = dai.balanceOf(user1);
        // assertEq(balance2 - balance1, 5000e6 * 2 * 7 / 100);

        // fundDAI(user2, 10000e6);
        // vm.startPrank(user2);
        // dai.approve(address(frv), 1e30);
        // frv.register(user2, businessWallet, 8000e6, "Hiiiii", Pyramid.PlanType.STAKE);
        // vm.stopPrank();

        // vm.warp(block.timestamp + 61 days);
        // assertEq(frv.availableRewards(user1), 5000e6 * 2 * 7 / 100);
        // assertEq(frv.availableRewards(user2), 8000e6 * 2 * 7 / 100);

        // assertEq(frv.totalAvailableRewards(), (5000e6 * 2 * 7 / 100) + (8000e6 * 2 * 7 / 100));
    }

    function testLongTimeStake() public {
        fundDAI(user1, 50000e6);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.register(user1, businessWallet, 5000e6, "Hiiii", Unity.PlanType.STAKE);
        vm.stopPrank();

        vm.prank(businessWallet);
        frv.openClaim();

        vm.warp(block.timestamp + 30 days);
        vm.prank(user1);
        frv.claimRewards();
    }

    function testClosePositionsAfter3X() public {
        fundDAI(user1, 50000e6);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        frv.register(user1, businessWallet, 100e6, "Hiiii", Unity.PlanType.STAKE);
        frv.stakeMore(50e6);
        frv.stakeMore(150e6);
        vm.stopPrank();

        assertEq(frv.getUser(user1).stakePlan.entryAmount, 300e6);
        assertEq(frv.getUserStakes(user1).length, 3);

        vm.warp(60 days);
        vm.prank(businessWallet);
        frv.openClaim();
        uint256 bal1 = dai.balanceOf(user1);
        vm.prank(user1);
        frv.claimRewards();
        uint256 bal2 = dai.balanceOf(user1);
        vm.assertGt(bal2, bal1);

        fundDAI(user2, 100000e6);
        vm.startPrank(user2);
        dai.approve(address(frv), 1e30);
        frv.register(user2, user1, 50000e6, "Hiiiii", Unity.PlanType.STAKE);
        vm.stopPrank();

        assertEq(frv.getUserStakes(user1).length, 0);
        assertEq(frv.getUser(user1).stakePlan.totalReward, 1125e6);

        uint256 bal3 = dai.balanceOf(user1);
        uint256 credit1 = frv.getUser(user1).stakePlan.credit;
        vm.prank(user2);
        frv.stakeMore(1000e6);
        uint256 bal4 = dai.balanceOf(user1);
        uint256 credit2 = frv.getUser(user1).stakePlan.credit;
        assertEq(bal4 - bal3, 0);
        assertEq(credit2 - credit1, 25e6);
    }
}
