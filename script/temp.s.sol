// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "forge-std/Script.sol";
import "../src/Pyramid.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

interface IPyramid {
    function openClaim() external;
}

contract Deploy is Script {
    function run() external {
        vm.startBroadcast();

        IERC20 dai = IERC20(0x320f0Ed6Fc42b0857e2b598B5DA85103203cf5d3);
        dai.approve(0x7624B39b2e17F84A7bbaB1BB74D1D402eEe43c00, 1e50);
        // IPyramid pyramid = IPyramid(0x7624B39b2e17F84A7bbaB1BB74D1D402eEe43c00);
        // pyramid.openClaim();
        vm.stopBroadcast();
    }
}
