// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/DeadmanSwitch.sol";

contract MockToken {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function transfer(address to, uint256 a) external returns (bool) {
        require(balanceOf[msg.sender] >= a); balanceOf[msg.sender] -= a; balanceOf[to] += a; return true;
    }
}

contract DeadmanSwitchTest is Test {
    DeadmanSwitch ds;
    MockToken token;
    address alice; // owner
    address bob = makeAddr("bob"); // beneficiary

    function setUp() public {
        alice = address(this);
        ds = new DeadmanSwitch(bob, 30 days);
        vm.deal(address(ds), 10 ether);
        token = new MockToken();
        token.mint(address(ds), 5000e18);
        ds.registerToken(address(token));
    }

    // ─── Constructor ─────────────────────────────────────────────────
    function test_constructor() public view {
        assertEq(ds.owner(), alice);
        assertEq(ds.beneficiary(), bob);
        assertEq(ds.inactivityPeriod(), 30 days);
    }

    function test_constructor_zeroBeneficiary() public {
        vm.expectRevert(bytes("zero beneficiary"));
        new DeadmanSwitch(address(0), 30 days);
    }

    function test_constructor_tooShort() public {
        vm.expectRevert(bytes("period too short"));
        new DeadmanSwitch(bob, 1 hours);
    }

    function test_constructor_tooLong() public {
        vm.expectRevert(bytes("period too long"));
        new DeadmanSwitch(bob, 400 days);
    }

    // ─── Check In ────────────────────────────────────────────────────
    function test_checkIn() public {
        vm.warp(block.timestamp + 10 days);
        ds.checkIn();
        assertEq(ds.lastCheckIn(), block.timestamp);
    }

    function test_checkIn_notOwner() public {
        vm.prank(bob);
        vm.expectRevert(bytes("not owner"));
        ds.checkIn();
    }

    // ─── Trigger ─────────────────────────────────────────────────────
    function test_trigger() public {
        vm.warp(block.timestamp + 30 days);
        ds.trigger();
        assertTrue(ds.triggered());
        assertEq(bob.balance, 10 ether);
    }

    function test_trigger_notExpired() public {
        vm.expectRevert(bytes("not expired"));
        ds.trigger();
    }

    function test_trigger_alreadyTriggered() public {
        vm.warp(block.timestamp + 30 days);
        ds.trigger();
        vm.expectRevert(bytes("already triggered"));
        ds.trigger();
    }

    function test_checkIn_resetsTimer() public {
        vm.warp(block.timestamp + 20 days);
        ds.checkIn();
        vm.warp(block.timestamp + 20 days); // 20 more, not 30 from check-in
        vm.expectRevert(bytes("not expired"));
        ds.trigger();
        vm.warp(block.timestamp + 10 days); // now 30 from check-in
        ds.trigger();
        assertTrue(ds.triggered());
    }

    // ─── Claim Tokens ────────────────────────────────────────────────
    function test_claimToken() public {
        vm.warp(block.timestamp + 30 days);
        ds.trigger();
        vm.prank(bob);
        ds.claimToken(address(token));
        assertEq(token.balanceOf(bob), 5000e18);
    }

    function test_claimToken_notTriggered() public {
        vm.prank(bob);
        vm.expectRevert(bytes("not triggered"));
        ds.claimToken(address(token));
    }

    function test_claimToken_notBeneficiary() public {
        vm.warp(block.timestamp + 30 days);
        ds.trigger();
        vm.expectRevert(bytes("not beneficiary"));
        ds.claimToken(address(token));
    }

    function test_claimToken_noBalance() public {
        vm.warp(block.timestamp + 30 days);
        ds.trigger();
        MockToken empty = new MockToken();
        vm.prank(bob);
        vm.expectRevert(bytes("no balance"));
        ds.claimToken(address(empty));
    }

    function test_claimAllTokens() public {
        MockToken token2 = new MockToken();
        token2.mint(address(ds), 1000e18);
        ds.registerToken(address(token2));

        vm.warp(block.timestamp + 30 days);
        ds.trigger();
        vm.prank(bob);
        ds.claimAllTokens();
        assertEq(token.balanceOf(bob), 5000e18);
        assertEq(token2.balanceOf(bob), 1000e18);
    }

    // ─── Admin ───────────────────────────────────────────────────────
    function test_registerToken() public view {
        assertTrue(ds.isRegistered(address(token)));
        assertEq(ds.registeredTokenCount(), 1);
    }

    function test_registerToken_zero() public {
        vm.expectRevert(bytes("zero token"));
        ds.registerToken(address(0));
    }

    function test_registerToken_duplicate() public {
        vm.expectRevert(bytes("already registered"));
        ds.registerToken(address(token));
    }

    function test_setBeneficiary() public {
        address charlie = makeAddr("charlie");
        ds.setBeneficiary(charlie);
        assertEq(ds.beneficiary(), charlie);
    }

    function test_setBeneficiary_zero() public {
        vm.expectRevert(bytes("zero beneficiary"));
        ds.setBeneficiary(address(0));
    }

    function test_setInactivityPeriod() public {
        ds.setInactivityPeriod(60 days);
        assertEq(ds.inactivityPeriod(), 60 days);
    }

    function test_setInactivityPeriod_tooShort() public {
        vm.expectRevert(bytes("period too short"));
        ds.setInactivityPeriod(1 hours);
    }

    // ─── Views ───────────────────────────────────────────────────────
    function test_timeUntilTrigger() public view {
        assertTrue(ds.timeUntilTrigger() > 0);
    }

    function test_timeUntilTrigger_expired() public {
        vm.warp(block.timestamp + 30 days);
        assertEq(ds.timeUntilTrigger(), 0);
    }

    function test_timeUntilTrigger_triggered() public {
        vm.warp(block.timestamp + 30 days);
        ds.trigger();
        assertEq(ds.timeUntilTrigger(), 0);
    }

    receive() external payable {}
}
