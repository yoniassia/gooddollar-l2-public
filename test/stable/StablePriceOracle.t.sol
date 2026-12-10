// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {StablePriceOracle} from "../../src/stable/StablePriceOracle.sol";

contract StablePriceOracleTest is Test {
    StablePriceOracle oracle;
    address admin = address(0xA11CE);
    bytes32 constant ETH = bytes32("ETH");

    function setUp() public {
        oracle = new StablePriceOracle(admin);
    }

    function test_adminSetsPrice() public {
        vm.prank(admin);
        oracle.setPrice(ETH, 3_000e18);
        assertEq(oracle.getPrice(ETH), 3_000e18);
    }

    function test_unsetPriceReverts() public {
        vm.expectRevert(abi.encodeWithSelector(StablePriceOracle.PriceNotSet.selector, ETH));
        oracle.getPrice(ETH);
    }

    function test_onlyAdminSetsPrice() public {
        vm.expectRevert(StablePriceOracle.NotAdmin.selector);
        oracle.setPrice(ETH, 1);
    }

    function test_transferAdmin() public {
        address next = address(0xB0B);
        vm.prank(admin);
        oracle.transferAdmin(next);
        assertEq(oracle.admin(), next);

        vm.prank(admin);
        vm.expectRevert(StablePriceOracle.NotAdmin.selector);
        oracle.setPrice(ETH, 1);
    }

    function test_transferAdminRejectsZero() public {
        vm.prank(admin);
        vm.expectRevert(StablePriceOracle.ZeroAddress.selector);
        oracle.transferAdmin(address(0));
    }
}
