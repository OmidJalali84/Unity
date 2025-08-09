// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {Unity} from "../../src/Unity.sol";
import {DAI} from "../mocks/DAI.sol";

contract FravashiUnit is Test {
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

        vm.startPrank(daiHolder);
        dai.approve(address(frv), type(uint256).max);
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

    function register(address user) public {
        fundDAI(user);
        string memory username = string(abi.encodePacked(user));
        vm.startPrank(user);
        dai.approve(address(frv), FUND_AMOUNT);
        frv.register(user, businessWallet, ENTR_AMOUNT, username, Unity.PlanType.UNITY);
        vm.stopPrank();
    }

    function register(address user, uint256 amount) public {
        fundDAI(user);
        string memory username = string(abi.encodePacked(user));
        vm.startPrank(user);
        dai.approve(address(frv), FUND_AMOUNT);
        frv.register(user, businessWallet, amount, username, Unity.PlanType.UNITY);
        vm.stopPrank();
    }

    function register(address user, address upline) public {
        fundDAI(user);
        string memory username = string(abi.encodePacked(user));

        vm.startPrank(user);
        dai.approve(address(frv), FUND_AMOUNT);
        frv.register(user, upline, ENTR_AMOUNT, username, Unity.PlanType.UNITY);
        vm.stopPrank();
    }

    function register(address user, address upline, uint256 amount) public {
        fundDAI(user, amount * 2);
        string memory username = string(abi.encodePacked(user));

        vm.startPrank(user);
        dai.approve(address(frv), amount * 2);
        frv.register(user, upline, amount, username, Unity.PlanType.UNITY);
        vm.stopPrank();
    }

    function register(address user, address upline, uint256 amount, Unity.PlanType plan) public {
        fundDAI(user, amount * 2);
        string memory username = string(abi.encodePacked(user));

        vm.startPrank(user);
        dai.approve(address(frv), amount * 2);
        frv.register(user, upline, amount, username, plan);
        vm.stopPrank();
    }

    function testregisterPreConditions() public {
        fundDAI(user1, 1000000e6);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        vm.expectRevert("Insufficient Amount");
        frv.register(user1, businessWallet, 5e5, "lswrjgnr", Unity.PlanType.UNITY);
        vm.expectRevert("Cannot stake less than level 1 entrance");
        frv.register(user1, businessWallet, 49e6, "lswrjgnr", Unity.PlanType.STAKE);
        vm.stopPrank();

        vm.startPrank(businessWallet);
        frv.pauseStake();
        vm.stopPrank();

        vm.startPrank(user1);
        vm.expectRevert("EnforcedPause");
        frv.register(user1, businessWallet, 5000e6, "lswrjgnr", Unity.PlanType.STAKE);

        vm.expectRevert("Referrer Does Not Exist");
        frv.register(user1, user2, 500e6, "lswrjgnr", Unity.PlanType.UNITY);

        frv.register(user1, businessWallet, 500e6, "Username", Unity.PlanType.UNITY);

        vm.expectRevert("User already in UNITY plan");
        frv.register(user1, businessWallet, 500e6, "Username", Unity.PlanType.UNITY);

        vm.expectRevert("Username Already Exists");
        frv.register(user2, businessWallet, 500e6, "Username", Unity.PlanType.UNITY);
        vm.stopPrank();

        vm.startPrank(businessWallet);
        frv.unpauseStake();

        vm.startPrank(user1);
        vm.expectRevert("Not in UNIRX plan");
        frv.upgradePlan(500e6, Unity.PlanType.UNIRX);
        vm.expectRevert("Use stakeMore() for STAKE plan upgrades");
        frv.upgradePlan(500e6, Unity.PlanType.STAKE);
        vm.expectRevert("Not registered in STAKE plan");
        frv.stakeMore(500e6);

        frv.register(user1, address(0), 500e6, "Username2", Unity.PlanType.STAKE);
        frv.register(user1, address(0), 50e6, "Username3", Unity.PlanType.UNIRX);
        assertEq(frv.getUser(user1).username, "Username");
        vm.stopPrank();
    }

    function testSimpleRegister() public {
        vm.assertEq(dai.balanceOf(address(frv)), 50e6);
        register(user1);
        uint256 taxAmount = (ENTR_AMOUNT * 5) / 100;
        vm.assertEq(dai.balanceOf(user1), FUND_AMOUNT - ENTR_AMOUNT - taxAmount);
        Unity.User memory user = frv.getUser(user1);
        vm.assertEq(frv.getUser(businessWallet).firstDirectLockAmount, 0);
        vm.assertEq(user.referrer, businessWallet);
        vm.assertEq(dai.balanceOf(businessWallet), ENTR_AMOUNT * 90 / 100);
        vm.assertEq(dai.balanceOf(address(frv)), taxAmount + 50e6);
        vm.assertEq(frv.getUser(user1).unityPlan.unlockedLevels, 5);
        vm.assertEq(frv.getUser(user1).unirxPlan.unlockedLevels, 5);
        vm.assertEq(frv.getUser(user1).stakePlan.unlockedLevels, 2);
    }

    function testFirstDirect() public {
        register(user1);

        uint256 balance1User1 = dai.balanceOf(user1);
        register(user2, user1, 100e6);
        uint256 balance2User1 = dai.balanceOf(user1);

        vm.assertEq(balance2User1 - balance1User1, 90e6);
        vm.assertEq(frv.getUser(user1).firstDirectLockAmount, 0);

        register(user3);

        uint256 balance1User3 = dai.balanceOf(user3);
        register(user4, user3, 500e6);
        uint256 balance2User3 = dai.balanceOf(user3);

        vm.assertEq(balance2User3 - balance1User3, 135e6);
        vm.assertEq(frv.getUser(user3).firstDirectLockAmount, 315e6);
    }

    function testMiddleAndRightRegister() public {
        uint256 balanceContract1 = dai.balanceOf(address(frv));
        register(user1);

        uint256 balanceOwner1 = dai.balanceOf(businessWallet);
        uint256 balanceContract2 = dai.balanceOf(address(frv));
        uint256 taxAmount = (ENTR_AMOUNT * 5) / 100;
        uint256 ownerTax = (ENTR_AMOUNT * 30) / 100;

        vm.assertEq(balanceOwner1, ENTR_AMOUNT * 90 / 100);
        vm.assertEq(balanceContract2 - balanceContract1, taxAmount);

        register(user2);
        uint256 balanceOwner2 = dai.balanceOf(businessWallet);
        uint256 balanceContract3 = dai.balanceOf(address(frv));
        //(ENTR_AMOUNT * 60) / 100)
        //ownerTax

        vm.assertEq(balanceOwner2 - balanceOwner1, (((ENTR_AMOUNT * 8) / 100)));

        uint256 liquidityTax = ENTR_AMOUNT * 10 * 10 / 10000;
        uint256 credit = ENTR_AMOUNT * 10 * 10 / 10000;

        // vm.assertEq(balanceContract3 - balanceContract1, taxAmount + liquidityTax + credit);

        register(user3);
        uint256 balanceOwner3 = dai.balanceOf(businessWallet);
        uint256 balanceContract4 = dai.balanceOf(address(frv));
        //(ENTR_AMOUNT * 60) / 100
        vm.assertEq(balanceOwner3 - balanceOwner2, ((ENTR_AMOUNT * 8) / 100));
        vm.assertEq(balanceContract4 - balanceContract3, taxAmount + liquidityTax + credit); //because the balance in third situation is less
    }

    function testRegisterInDeeperLevels() public {
        register(user1);
        register(user2);
        register(user3);

        uint256 balanceOwner1 = dai.balanceOf(businessWallet);
        uint256 balanceContract1 = dai.balanceOf(address(frv));
        register(user4, user1);
        uint256 balanceOwner2 = dai.balanceOf(businessWallet);
        uint256 balanceContract2 = dai.balanceOf(address(frv));

        //ENTR_AMOUNT * 10 / 100
        vm.assertEq(balanceOwner2 - balanceOwner1, 0);

        uint256 taxAmount = (ENTR_AMOUNT * 5) / 100;

        vm.assertEq(balanceContract2 - balanceContract1, taxAmount);

        uint256 balanceUser1 = dai.balanceOf(user1);
        register(user5, user1);
        uint256 balanceOwner3 = dai.balanceOf(businessWallet);
        uint256 balanceContract3 = dai.balanceOf(address(frv));
        uint256 balanceUser2 = dai.balanceOf(user1);
        uint256 liquidityTax = ENTR_AMOUNT * 10 * 10 / 10000;
        uint256 credit = ENTR_AMOUNT * 10 * 10 / 10000;

        //(ENTR_AMOUNT * 80) / 100
        vm.assertEq(balanceUser2 - balanceUser1, ((ENTR_AMOUNT * 8) / 100));
        vm.assertEq(balanceContract3 - balanceContract2, (liquidityTax * 2) + (credit * 2) + taxAmount);
        vm.assertEq(balanceOwner3 - balanceOwner2, ((ENTR_AMOUNT * 8) / 100));
    }

    function testFourthDirect() public {
        register(user1);
        register(user2);
        register(user3);
        vm.warp(31 days + 2);

        register(user4, user1);
        register(user5, user1);
        register(user8, user1);
        register(user6, user2);
        register(user9, user2);
        register(user10, user2);

        register(user7);
        register(user11);
        register(user12);
        vm.assertEq(frv.getUser(user12).referrer, businessWallet);

        register(user13, user3);
    }

    function testLockTokens() public {
        vm.assertEq(frv.price(), 1e14);

        register(user1);
        vm.assertEq(frv.lockedAmount(user1), ENTR_AMOUNT * 1e4 * 1e12);

        vm.expectRevert();
        vm.prank(user1);
        frv.transfer(user2, 100e6);

        register(user3);
        uint256 frvBalance1 = frv.lockedAmount(user3);
        vm.assertEq(frv.lockedAmount(user3), frvBalance1);

        vm.warp(block.timestamp + 31 days);
        vm.assertEq(frv.lockedAmount(user3), frvBalance1);

        vm.startPrank(user3);
        dai.approve(address(frv), 525e6);
        frv.upgradePlan(500e6, Unity.PlanType.UNITY);

        uint256 frvBalance2 = frv.lockedAmount(user3);
        vm.assertEq(frv.lockedAmount(user3), frvBalance2);

        vm.warp(block.timestamp + 335 days);

        vm.expectRevert();
        frv.transfer(user4, frvBalance2);

        console.log(block.timestamp);
        Unity.Lock[] memory locks = frv.getLocks(user3);

        console.log("amount", 0, locks[0].amount);
        console.log("release time", 0, locks[0].releaseTime);
        vm.assertEq(locks[0].amount, frvBalance1);

        console.log("amount", 1, locks[1].amount);
        console.log("release time", 1, locks[1].releaseTime);
        vm.assertEq(locks[1].amount, frvBalance2 - frvBalance1);
    }

    function testUpgradePlan1() public {
        register(user1);
        register(user2, businessWallet, 500e6);
        register(user3);

        register(user4, user2);
        register(user5, user2, 500e6);
        register(user6, user5);
        register(user7, user6, 500e6);
        register(user8, user7);
        register(user9, user8, 500e6);
        register(user10, user9, 100e6);
        register(user11, user10);
        register(user12, user11);
        register(user13, user12);
        register(user14, user13);
        register(user15, user14, 10e6);
        register(user16, user15);
        register(user17, user16);
        register(user18, user17, 70e6);
        register(user19, user18);
        register(user20, user19);
        register(user21, user19, 450e6);
        register(user22, user21);
        register(user23, user21);
        register(user24, user21);
        vm.assertEq(frv.getUser(user21).unityPlan.unlockedLevels, 10);

        uint256 user19Balance = dai.balanceOf(user19);

        vm.prank(user20);
        frv.upgradePlan(100e6, Unity.PlanType.UNITY);

        uint256 user19Balance1 = dai.balanceOf(user19);
        vm.assertEq(user19Balance1 - user19Balance, 0);

        vm.assertEq(frv.getUser(user21).unityPlan.unlockedLevels, 10);
    }

    function testUpgradePlan2() public {
        register(user1, businessWallet, 10e6);
        vm.assertEq(frv.balanceOf(user1), 0);
        vm.assertEq(frv.lockedAmount(user1), 10e22);

        vm.assertEq(frv.getUser(user1).unityPlan.unlockedLevels, 5);

        uint256 user1balance1 = dai.balanceOf(user1);

        uint256 priceBefore = frv.price();
        vm.assertEq(priceBefore, 101e12);

        register(user2, user1, 500e6);
        uint256 user1balance2 = dai.balanceOf(user1);
        uint256 user1FravashiBalance1 = frv.lockedAmount(user1);
        uint256 contractbalance2 = dai.balanceOf(address(frv));

        vm.assertEq(frv.lockedAmount(user1), 10e22);
        vm.assertEq(frv.getUser(user1).firstDirectLockAmount, 441e6);
        vm.assertEq(user1balance2 - user1balance1, 9e6);

        uint256 ownerBalance1 = dai.balanceOf(businessWallet);
        vm.startPrank(user1);
        dai.approve(address(frv), 1000e6);
        frv.upgradePlan(100e6, Unity.PlanType.UNITY);
        vm.stopPrank();
        uint256 ownerBalance2 = dai.balanceOf(businessWallet);

        uint256 user1balance3 = dai.balanceOf(user1);
        uint256 user1FravashiBalance2 = frv.lockedAmount(user1);
        uint256 contractbalance3 = dai.balanceOf(address(frv));

        vm.assertEq(user1balance3 - user1balance2, 0);
        vm.assertEq(user1FravashiBalance2 - user1FravashiBalance1, 0);
        vm.assertEq(contractbalance2 - contractbalance3, 100e6);
        vm.assertEq(ownerBalance2 - ownerBalance1, 90e6);

        vm.assertEq(frv.getUser(user1).unityPlan.unlockedLevels, 7);
        vm.assertEq(frv.lockedAmount(user1), 10e22);
        vm.assertEq(frv.getUser(user1).firstDirectLockAmount, 336e6);

        register(user3, user1);
        register(user4, user1);
        register(user5, user1);

        uint256 credit = ENTR_AMOUNT * 10 * 10 / 10000;

        vm.assertEq(frv.getUser(user1).unityPlan.credit, credit * 3);

        fundDAI(user1, 500e6);
        uint256 user1balance4 = dai.balanceOf(user1);
        uint256 user1FravashiBalance3 = frv.lockedAmount(user1);

        uint256 priceBefore2 = frv.price();
        vm.startPrank(user1);
        dai.approve(address(frv), 5000e6);
        frv.upgradePlan(500e6, Unity.PlanType.UNITY);
        vm.stopPrank();

        uint256 user1balance5 = dai.balanceOf(user1);
        uint256 user1FravashiBalance4 = frv.lockedAmount(user1);
        uint256 sentDai = 500e6 - 336e6 - (credit * 3) + 25e6;
        console.log(priceBefore2);
        uint256 unityEquivalent = ((sentDai - 25e6) * 1e18 * 1e12) / priceBefore2;

        vm.assertEq(user1balance4 - user1balance5, sentDai);
        vm.assertEq(user1FravashiBalance4 - user1FravashiBalance3, unityEquivalent);
        vm.assertEq(frv.getUser(user1).firstDirectLockAmount, 0);
        vm.assertEq(frv.getUser(user1).unityPlan.entryAmount, 610e6);
        vm.assertEq(frv.getUser(user1).directs, 4);
        vm.assertEq(frv.getUser(user1).unityPlan.unlockedLevels, 20);
    }

    function testUpgradePlan3() public {
        register(user1, 100e6);

        uint256 userBalance1 = dai.balanceOf(user1);
        uint256 contractBalance1 = dai.balanceOf(address(frv));
        vm.prank(user1);
        frv.upgradePlan(100e6, Unity.PlanType.UNITY);
        uint256 userBalance2 = dai.balanceOf(user1);
        uint256 contractBalance2 = dai.balanceOf(address(frv));

        vm.assertEq(userBalance1 - userBalance2, 105e6);
        vm.assertEq(contractBalance2 - contractBalance1, 5e6);
    }

    function testUpgradePlan4() public {
        register(user1);
        register(user2, user1, 500e6);
        vm.assertEq(frv.getUser(user1).firstDirectLockAmount, 315e6);
        uint256 user1Balance1 = dai.balanceOf(user1);
        fundDAI(user2);
        vm.startPrank(user2);
        dai.approve(address(frv), 1000e6);
        frv.upgradePlan(100e6, Unity.PlanType.UNITY);
        vm.stopPrank();
        uint256 user1Balance2 = dai.balanceOf(user1);
        vm.assertEq(frv.getUser(user1).firstDirectLockAmount, 405e6);
        vm.assertEq(user1Balance2 - user1Balance1, 0);

        register(user3, 300e6);
        register(user4, user3, 100e6);
        vm.assertEq(frv.getUser(user3).firstDirectLockAmount, 0);
        uint256 user3Balance1 = dai.balanceOf(user3);
        fundDAI(user4);
        vm.startPrank(user4);
        dai.approve(address(frv), 1000e6);
        frv.upgradePlan(100e6, Unity.PlanType.UNITY);
        vm.stopPrank();
        uint256 user3Balance2 = dai.balanceOf(user3);
        vm.assertEq(frv.getUser(user3).firstDirectLockAmount, 0);
        vm.assertEq(user3Balance2 - user3Balance1, 90e6);

        register(user5, 200e6);
        register(user6, user5, 150e6);
        vm.assertEq(frv.getUser(user5).firstDirectLockAmount, 0);
        uint256 user5Balance1 = dai.balanceOf(user5);
        fundDAI(user6);
        vm.startPrank(user6);
        dai.approve(address(frv), 1000e6);
        frv.upgradePlan(100e6, Unity.PlanType.UNITY);
        vm.stopPrank();
        uint256 user5Balance2 = dai.balanceOf(user5);
        vm.assertEq(frv.getUser(user5).firstDirectLockAmount, 45e6);
        vm.assertEq(user5Balance2 - user5Balance1, 45e6);
    }

    function testUpgradePlan5() public {
        register(user1, businessWallet, 300e6);
        register(user2, user1, 500e6);
        vm.assertEq(frv.getUser(user1).firstDirectLockAmount, 180e6);

        uint256 daiBalance1 = dai.balanceOf(user1);
        uint256 frvBalance1 = frv.balanceOf(user1);

        vm.startPrank(user1);
        dai.approve(address(frv), 1000e6);
        frv.upgradePlan(200e6, Unity.PlanType.UNITY);
        vm.stopPrank();
        uint256 daiBalance2 = dai.balanceOf(user1);
        uint256 frvBalance2 = frv.balanceOf(user1);

        vm.assertEq(daiBalance1 - daiBalance2, 30e6);
        vm.assertEq(frvBalance1 - frvBalance2, 0);
    }

    function testContractStage() public {
        register(user1);
        register(user2);
        register(user3);
        register(user4, user1);

        uint256[] memory stage = frv.getContractStage();

        vm.assertEq(stage[0], frv.totalUsers());
        vm.assertEq(stage[1], frv.usdtLiquidity());
        vm.assertEq(stage[2], frv.totalSupply());
        vm.assertEq(stage[3], frv.price());
    }

    function testLockTokens2() public {
        register(user1);
        vm.assertEq(frv.lockedAmount(user1), ENTR_AMOUNT * 1e4 * 1e12);
        vm.assertEq(frv.balanceOf(user1), 0);

        vm.prank(user1);
        vm.expectRevert("No unlocked Unity available");
        frv.withdrawUnity();

        vm.warp(block.timestamp + 366 days);
        vm.prank(user1);
        frv.withdrawUnity();

        vm.assertEq(frv.balanceOf(user1), ENTR_AMOUNT * 1e4 * 1e12);
        vm.assertEq(frv.lockedAmount(user1), 0);
    }

    function testActiveAnotherPlan() public {
        fundDAI(user1, 5000e6);
        string memory username = string(abi.encodePacked(user1));
        vm.startPrank(user1);
        dai.approve(address(frv), 5000e6);
        frv.register(user1, businessWallet, ENTR_AMOUNT, username, Unity.PlanType.STAKE);
        frv.register(user1, address(0), ENTR_AMOUNT, username, Unity.PlanType.UNITY);
        vm.stopPrank();
    }

    //-----------phase2--------------

    function testActiveAnotherPlanFirstDirect() public {
        register(user1);
        register(user2, user1);
        fundDAI(user2, 50000e6);
        vm.startPrank(user2);
        uint256 bal1 = dai.balanceOf(user1);
        uint256 credit1 = frv.getUser(user1).unirxPlan.credit;
        frv.register(user2, address(0), 500e6, "", Unity.PlanType.UNIRX);
        uint256 bal2 = dai.balanceOf(user1);
        uint256 credit2 = frv.getUser(user1).unirxPlan.credit;
        assertEq(frv.getUser(user1).firstDirect, user2);
        assertTrue(frv.getUser(user1).unirxPlan.isActive);
        assertEq(frv.getUser(user1).unirxPlan.entryAmount, 1e6);
        assertEq(bal2 - bal1, 1e6);
        assertEq(credit2 - credit1, 349e6);

        uint256 bal3 = dai.balanceOf(user1);
        uint256 creditStake1 = frv.getUser(user1).stakePlan.credit;
        frv.register(user2, address(0), 5000e6, "", Unity.PlanType.STAKE);
        uint256 bal4 = dai.balanceOf(user1);
        uint256 creditStake2 = frv.getUser(user1).stakePlan.credit;
        assertEq(bal4 - bal3, 50e6);
        assertEq(creditStake2 - creditStake1, uint256(5000e6) * 25 * 10 / 10000 - 50e6);
        assertTrue(frv.getUser(user1).stakePlan.isActive);
        assertEq(frv.getUser(user1).stakePlan.entryAmount, 50e6);
    }

    // function testActiveAnotherPlanFirstDirect2() public {
    //     register(user1);
    //     register(user2, user1);
    //     fundDAI(user2, 50000e6);
    //     vm.startPrank(user2);
    //     dai.approve(address(frv), 1e50);
    //     uint256 bal1 = dai.balanceOf(user1);
    //     // uint256 pending1 = frv.getUser(businessWallet).;
    //     frv.register(user2, user1, 50e6, "ipjbn k", Unity.PlanType.STAKE);
    //     uint256 bal2 = dai.balanceOf(user1);
    //     // uint256 pending2 = dai.balanceOf(businessWallet);
    //     assertEq(bal2 - bal1, 0);
    //     assertEq(frv._pending(user1, uint8(Unity.PlanType.STAKE)), 50e6 * 25 * 9 / 10000);

    //     frv.register(user3, user1, 5000e6, "hgjvkj,mbn ", Unity.PlanType.STAKE);
    //     uint256 bal3 = dai.balanceOf(user1);
    //     assertTrue(frv.getUser(businessWallet).stakePlan.isActive);
    //     assertEq(bal3 - bal2, 5050e6 * 25 * 9 / 10000);

    //     frv.register(user4, user1, 700e6, "hgjdmbfvkj,mbn ", Unity.PlanType.STAKE);
    //     uint256 bal4 = dai.balanceOf(user1);
    //     assertEq(bal4 - bal3, 700e6 * 25 * 9 / 10000);
    //     vm.stopPrank();
    //     vm.prank(user1);
    //     frv.stakeMore(5000e6);
    //     assertEq(frv.getUser(user1).directs, 3);
    //     assertEq(frv.getUser(user1).stakePlan.unlockedLevels, 15);
    // }

    function testTraversing() public {
        register(user1);
        register(user2, user1, 200e6);
        register(user3, user1, 100e6);
        register(user4, user2, 30e6);
        register(user5, user4);
        register(user6, user5);

        (uint256 t, uint256 p, uint256 s, uint256 tm, uint256 pm, uint256 sm, uint256 m) = frv.sumDownlineByPlan(user1);
        assertEq(t, 630e6);
        assertEq(p, 0);
        assertEq(s, 0);
        assertEq(tm, 5);
        assertEq(pm, 0);
        assertEq(sm, 0);
        assertEq(m, 5);

        register(user7, user1, 200e6, Unity.PlanType.UNIRX);
        register(user8, user1, 100e6, Unity.PlanType.STAKE);
        register(user9, user2, 30e6, Unity.PlanType.UNIRX);
        register(user10, user4, 150e6, Unity.PlanType.STAKE);
        register(user11, user5, 150e6, Unity.PlanType.UNIRX);

        (uint256 t2, uint256 p2, uint256 s2, uint256 tm2, uint256 pm2, uint256 sm2, uint256 m2) =
            frv.sumDownlineByPlan(user1);
        assertEq(t2, 630e6);
        assertEq(p2, 383e6);
        assertEq(s2, 250e6);
        assertEq(tm2, 5);
        assertEq(pm2, 6);
        assertEq(sm2, 2);
        assertEq(m2, 10);
    }

    function testUpgradeOwner() public {
        fundDAI(businessWallet, 10000e6);
        vm.startPrank(businessWallet);
        dai.approve(address(frv), 1e50);
        frv.upgradePlan(100e6, Unity.PlanType.UNITY);
    }

    function testChangeLevel1() public {
        vm.prank(businessWallet);
        frv.changeLevel1Entrance(5e6);
        fundDAI(user1);
        string memory username = string(abi.encodePacked(user1));
        vm.startPrank(user1);
        dai.approve(address(frv), 1e60);
        vm.expectRevert("Insufficient Amount");
        frv.register(user1, businessWallet, 1e6, username, Unity.PlanType.UNITY);
        vm.stopPrank();
    }
}
