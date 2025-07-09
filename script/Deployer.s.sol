// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "forge-std/Script.sol";
import "../src/Pyramid.sol";

contract Deploy is Script {
    function run() external {
        // 1. Start broadcasting transactions
        vm.startBroadcast();

        // 2. Deploy the contract
        // constructor(address initialOwner, address _DAI, address wmatic, address wmaticFeed, address fravashicoinAddress)
        Pyramid p = new Pyramid(
            0x6Ac97c57138BD707680A10A798bAf24aCe62Ae9D,
            0x320f0Ed6Fc42b0857e2b598B5DA85103203cf5d3,
            0x6Ac97c57138BD707680A10A798bAf24aCe62Ae9D
        );

        console.log(address(p.pointToken()));

        // 3. Stop broadcasting
        vm.stopBroadcast();
    }
}
