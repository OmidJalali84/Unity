// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {Unity} from "../../src/Unity.sol";
import {DAI} from "../mocks/DAI.sol";

contract FravashiUnit is Test {
    Unity frv;
    DAI dai;
    address defi;

    uint256 ENTR_AMOUNT = 150e6;
    uint256 FUND_AMOUNT = 10000e6;

    address owner = address(1);
    address businessWallet = address(2);
    address supportWallet = address(3);
    address daiHolder = address(4);
    address feeWallet = address(100);

    address user1 = address(5);
    address user2 = address(6);
    address user3 = address(7);
    address user4 = address(8);

    function setUp() public {
        dai = new DAI(daiHolder, 1e50);

        fundDAI(businessWallet, 50e6);

        frv = new Unity(businessWallet, address(dai), supportWallet, feeWallet);
        vm.prank(daiHolder);
        dai.approve(address(frv), type(uint256).max);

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

    function testPreconditionsSwap() public {
        fundDAI(user1);

        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);

        frv.getUser(user1);
        vm.expectRevert("Only users in the UNITY plan can swap");
        frv.swap(user1, false, 1e6);
        vm.stopPrank();

        register(user1);

        vm.startPrank(user1);
        dai.approve(address(frv), 1e30);
        vm.expectRevert("Invalid Receiver");
        frv.swap(address(0), false, 1e20);

        vm.expectRevert("Invalid output. Increase input amount");
        frv.swap(user1, false, 0);
        vm.stopPrank();

        vm.prank(businessWallet);
        frv.openSwap();

        fundDAI(user2);
        vm.startPrank(user2);
        dai.approve(address(frv), FUND_AMOUNT);
        frv.swap(user2, false, 1e6);
    }

    function testSwapTokens() public {
        vm.assertEq(frv.price(), 1e14);
        register(user1);
        vm.assertEq(frv.balanceOf(user1), 0);
        vm.assertEq(frv.price(), 115e12);
        vm.assertEq(frv.usdtLiquidity(), 50e6 + ((ENTR_AMOUNT * 5) / 100));
        vm.assertEq(frv.totalSupply(), 500000e18);
        vm.assertApproxEqAbs(frv.lockedAmount(user1), (ENTR_AMOUNT * 1e18 * 1e12) / 1e14, 1e12);

        fundDAI(user1);
        uint256 balance1 = dai.balanceOf(user1);
        vm.startPrank(user1);
        dai.approve(address(frv), 1e50);
        frv.swap(user1, false, 1000e6);
        vm.stopPrank();
        uint256 expectedDaiLiq = ((ENTR_AMOUNT * 5) / 100) + 1000e6 + 50e6 + 50e6;
        uint256 expectedFrvLiq = 1000e22 + 500000e18 * 1e18 / uint256(115e12);
        uint256 expectedPrice = (expectedDaiLiq * 1e18 * 1e12) / expectedFrvLiq;
        uint256 balance2 = dai.balanceOf(user1);
        vm.assertEq(frv.usdtLiquidity(), expectedDaiLiq);
        vm.assertApproxEqAbs(frv.totalSupply(), expectedFrvLiq, 1e13);
        vm.assertEq(frv.price(), expectedPrice);
        vm.assertEq(frv.balanceOf(user1), expectedFrvLiq);
        vm.assertEq(balance1 - balance2, 1050e6);

        register(user2, 100e6);
        vm.assertEq(frv.balanceOf(user2), 0);
        vm.assertEq(frv.lockedAmount(user2), (100e6 * 1e18 * 1e12) / expectedPrice);
        uint256 expectedDaiLiq2 = expectedDaiLiq + 5e6 + 1e6;
        uint256 expectedFrvLiq2 = expectedFrvLiq;
        uint256 expectedPrice2 = (expectedDaiLiq2 * 1e18) / expectedFrvLiq2;
        vm.assertEq(frv.usdtLiquidity(), expectedDaiLiq2);
        vm.assertEq(frv.totalSupply(), expectedFrvLiq2);
        vm.assertEq(frv.price(), expectedPrice2);

        uint256 daiEquivalent = ((frv.balanceOf(user1)) * expectedPrice2) / 1e6;
        uint256 balance3 = dai.balanceOf(user1);
        uint256 expectedFrvLiq3 = expectedFrvLiq2 - frv.balanceOf(user1);

        vm.startPrank(user1);
        frv.approve(address(frv), 1e50);
        frv.swap(user1, true, frv.balanceOf(user1));
        vm.stopPrank();
        uint256 balance4 = dai.balanceOf(user1);

        vm.assertEq(balance4 - balance3, daiEquivalent - ((daiEquivalent * 2) / 100));

        uint256 expectedDaiLiq3 = expectedDaiLiq2 - daiEquivalent + ((daiEquivalent * 2) / 100);
        uint256 expectedPrice3 = 1e14;

        vm.assertEq(frv.usdtLiquidity(), expectedDaiLiq3);
        vm.assertEq(frv.totalSupply(), expectedFrvLiq3);
        vm.assertEq(frv.price(), expectedPrice3);
    }

    function testSwaptyniAmount() public {
        console.log(frv.price());

        register(user1);
        register(user2);
        register(user3, 500e6);

        fundDAI(user1);

        vm.prank(user1);
        frv.swap(user1, false, 1e4);

        console.log(frv.price());
    }
}
