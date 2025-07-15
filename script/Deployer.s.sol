// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import "forge-std/Script.sol";
import "../src/Unity.sol";

contract Deploy is Script {
    function run() external {
        // 1. Start broadcasting transactions
        vm.startBroadcast();

        // 2. Deploy the contract
        // constructor(address initialOwner, address _DAI, address wmatic, address wmaticFeed, address fravashicoinAddress)
        Unity u = new Unity(
            0x72C88D0c0aBF2488F4755Ba8188b8CcC226C8B0d,
            0xc2132D05D31c914a87C6611C10748AEb04B58e8F,
            0xE6550fC95b04444Fd93bd91A4BD9E81dECE145F0,
            0x0F5b7f75695b2593711Ddc6172A618cEe3f1073C
        );

        console.log(address(u.unirxToken()));

        // 3. Stop broadcasting
        vm.stopBroadcast();
    }
}
