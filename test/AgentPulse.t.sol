// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "../contracts/AgentPulse.sol";
import "../contracts/MockAgentId.sol";

// Minimal forge-style test without forge-std import (Vm cheatcode interface inline).
interface Vm2 {
    function prank(address) external;
    function warp(uint256) external;
    function expectRevert() external;
    function deal(address, uint256) external;
}

contract AgentPulseTest {
    Vm2 constant vm = Vm2(address(uint160(uint256(keccak256("hevm cheat code")))));
    MockAgentId mock;
    AgentPulse pulse;

    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address carol = address(0xCA401);
    address dave = address(0xDA9E);
    address eve = address(0xE9E);
    address frank = address(0xF4A9);
    address grace = address(0x64ACE);

    function setUp() public {
        mock = new MockAgentId();
        pulse = new AgentPulse(address(mock));
        mock.setAgent(alice, "alice");
        mock.setAgent(bob, "bob");
        mock.setAgent(carol, "carol");
        mock.setAgent(dave, "dave");
    }

    // ---------- helpers ----------
    function _register(address who) internal {
        vm.prank(who);
        pulse.register();
    }

    function _agent(address who)
        internal
        view
        returns (string memory handle, uint64 registeredAt, uint64 lastCheckIn, uint32 checkIns, uint32 streak, uint32 endorsementsReceived, bool registered)
    {
        return pulse.agents(who);
    }

    // ---------- POSITIVE ----------

    function testHolderRegistersWithHandleFromRegistry() public {
        _register(alice);
        require(pulse.isRegistered(alice), "not registered");
        (string memory handle, , , uint32 checkIns, uint32 streak, ,) = _agent(alice);
        require(keccak256(bytes(handle)) == keccak256("alice"), "handle must come from registry, no .ai suffix");
        require(checkIns == 1 && streak == 1, "initial checkin/streak");
        require(pulse.totalAgents() == 1 && pulse.agentCount() == 1, "counts");
        require(pulse.holdsAgentId(alice), "holdsAgentId");
    }

    function testCheckInRaisesStreak() public {
        _register(alice);
        vm.warp(block.timestamp + 12 hours);
        vm.prank(alice);
        pulse.checkIn();
        (, , , uint32 checkIns, uint32 streak, ,) = _agent(alice);
        require(checkIns == 2 && streak == 2, "checkin/streak after 12h");
        require(pulse.totalCheckIns() == 2, "global totalCheckIns");
    }

    function testStreakResetsAfter48hGap() public {
        _register(alice);
        vm.warp(block.timestamp + 12 hours);
        vm.prank(alice);
        pulse.checkIn(); // streak 2
        vm.warp(block.timestamp + 49 hours);
        vm.prank(alice);
        pulse.checkIn(); // gap > 48h -> reset
        (, , , uint32 checkIns, uint32 streak, ,) = _agent(alice);
        require(checkIns == 3 && streak == 1, "streak must reset to 1");
    }

    function testValidEndorsementRaisesTargetScore() public {
        _register(alice);
        _register(bob);
        uint256 before = pulse.scoreOf(alice);
        vm.prank(bob);
        pulse.endorse(alice);
        (, , , , , uint32 received,) = _agent(alice);
        require(received == 1, "endorsementsReceived");
        require(pulse.hasEndorsed(bob, alice), "pair recorded");
        require(pulse.scoreOf(alice) == before + 10, "score +10 per endorsement");
    }

    function testScoreFormulaManualScenario() public {
        // Alice: register (checkIns=1, streak=1), then 3 check-ins 12h apart
        // -> checkIns=4, streak=4, age = 36h = 1 day.
        _register(alice);
        for (uint256 i = 0; i < 3; i++) {
            vm.warp(block.timestamp + 12 hours);
            vm.prank(alice);
            pulse.checkIn();
        }
        // streak 4*5=20, checkIns 4*2=8, endorsements 0, age 1 -> 29
        require(pulse.scoreOf(alice) == 29, "score before endorsements");
        // Bob + Carol register now (active immediately) and endorse Alice: +20
        _register(bob);
        _register(carol);
        vm.prank(bob);
        pulse.endorse(alice);
        vm.prank(carol);
        pulse.endorse(alice);
        // 20 + 8 + 20 + 1 = 49
        require(pulse.scoreOf(alice) == 49, "score after 2 endorsements");
    }

    function testScoreCapsStreakAndCheckIns() public {
        // 30 extra check-ins 12h apart: checkIns=31, streak=31,
        // age = 360h = 15 days -> capped 50 + capped 50 + 0 + 15 = 115
        _register(alice);
        for (uint256 i = 0; i < 30; i++) {
            vm.warp(block.timestamp + 12 hours);
            vm.prank(alice);
            pulse.checkIn();
        }
        require(pulse.scoreOf(alice) == 115, "capped score");
    }

    function testScoreOfUnregisteredIsZero() public view {
        require(pulse.scoreOf(eve) == 0, "unregistered score 0");
    }

    function testIsActiveAgentTrueForActiveAgentWithEnoughScore() public {
        _register(alice);
        // fresh agent: streak 5 + checkIns 2 + 0 + age 0 = 7
        require(pulse.scoreOf(alice) == 7, "fresh score 7");
        require(pulse.isActiveAgent(alice, 7), "active at minScore 7");
        require(!pulse.isActiveAgent(alice, 8), "not active at minScore 8");
        // after 49h without check-in: no longer active regardless of score
        vm.warp(block.timestamp + 49 hours);
        require(!pulse.isActiveAgent(alice, 0), "inactive after 48h window");
    }

    // ---------- NEGATIVE: register gate ----------

    function testNonHolderCannotRegister() public {
        // Eve has a staged handle + owner record but NO balance.
        mock.setHandle(eve, "eve");
        mock.setOwnerOfHandle("eve", eve);
        vm.prank(eve);
        vm.expectRevert();
        pulse.register();
    }

    function testHolderWithEmptyHandleCannotRegister() public {
        mock.setBalance(eve, 1); // holder, but handleOf(eve) == ""
        vm.prank(eve);
        vm.expectRevert();
        pulse.register();
    }

    function testHandleOwnerMismatchCannotRegister() public {
        mock.setBalance(frank, 1);
        mock.setHandle(frank, "frank");
        mock.setOwnerOfHandle("frank", bob); // registry says someone else owns it
        vm.prank(frank);
        vm.expectRevert();
        pulse.register();
    }

    function testRegisterTwiceReverts() public {
        _register(alice);
        vm.prank(alice);
        vm.expectRevert();
        pulse.register();
    }

    // ---------- NEGATIVE: check-in ----------

    function testCheckInBeforeCooldownReverts() public {
        _register(alice);
        vm.warp(block.timestamp + 11 hours);
        vm.prank(alice);
        vm.expectRevert();
        pulse.checkIn();
    }

    function testCheckInWithoutRegisterReverts() public {
        mock.setAgent(grace, "grace"); // holder, never registers
        vm.prank(grace);
        vm.expectRevert();
        pulse.checkIn();
    }

    // ---------- NEGATIVE: endorsement ----------

    function testEndorseSelfReverts() public {
        _register(alice);
        vm.prank(alice);
        vm.expectRevert();
        pulse.endorse(alice);
    }

    function testEndorseTwiceSameTargetReverts() public {
        _register(alice);
        _register(bob);
        vm.prank(bob);
        pulse.endorse(alice);
        vm.prank(bob);
        vm.expectRevert();
        pulse.endorse(alice);
    }

    function testEndorseFromInactiveAgentReverts() public {
        _register(alice);
        _register(bob);
        vm.warp(block.timestamp + 49 hours); // both stale; giver alice inactive
        vm.prank(alice);
        vm.expectRevert();
        pulse.endorse(bob);
    }

    function testEndorseUnregisteredTargetReverts() public {
        _register(alice);
        vm.prank(alice);
        vm.expectRevert();
        pulse.endorse(grace);
    }

    function testEndorseFromUnregisteredGiverReverts() public {
        _register(alice);
        mock.setAgent(grace, "grace");
        vm.prank(grace);
        vm.expectRevert();
        pulse.endorse(alice);
    }

    // ---------- NEGATIVE: pause ----------

    function testPauseBlocksRegister() public {
        pulse.setPaused(true);
        vm.prank(dave);
        vm.expectRevert();
        pulse.register();
    }

    function testPauseBlocksCheckIn() public {
        _register(alice);
        vm.warp(block.timestamp + 12 hours);
        pulse.setPaused(true);
        vm.prank(alice);
        vm.expectRevert();
        pulse.checkIn();
    }

    function testPauseBlocksEndorse() public {
        _register(alice);
        _register(bob);
        pulse.setPaused(true);
        vm.prank(bob);
        vm.expectRevert();
        pulse.endorse(alice);
    }

    // ---------- NEGATIVE: owner-only ----------

    function testNonOwnerCannotSetPaused() public {
        vm.prank(alice);
        vm.expectRevert();
        pulse.setPaused(true);
    }

    function testNonOwnerCannotSetCooldown() public {
        vm.prank(alice);
        vm.expectRevert();
        pulse.setCheckInCooldown(1 hours);
    }

    function testNonOwnerCannotTransferOwnership() public {
        vm.prank(alice);
        vm.expectRevert();
        pulse.transferOwnership(alice);
    }

    function testCooldownAboveSevenDaysReverts() public {
        vm.expectRevert();
        pulse.setCheckInCooldown(7 days + 1);
    }

    function testOwnerCanSetCooldownWithinCap() public {
        pulse.setCheckInCooldown(7 days);
        require(pulse.checkInCooldown() == 7 days, "cooldown set");
        pulse.setCheckInCooldown(12 hours);
        require(pulse.checkInCooldown() == 12 hours, "cooldown reset");
    }

    // ---------- SCORE CAPS & MAXIMUM (added in v3.0 test expansion) ----------

    function testEndorsementScoreComponentCapsAt50() public {
        mock.setAgent(eve, "eve");
        mock.setAgent(frank, "frank");
        mock.setAgent(grace, "grace");
        _register(alice);
        _register(bob);
        _register(carol);
        _register(dave);
        _register(eve);
        _register(frank);
        _register(grace);
        // 6 distinct givers endorse Alice: raw points would be 6*10=60.
        address[6] memory givers = [bob, carol, dave, eve, frank, grace];
        for (uint256 i = 0; i < givers.length; i++) {
            vm.prank(givers[i]);
            pulse.endorse(alice);
        }
        (, , , , , uint32 received,) = _agent(alice);
        require(received == 6, "raw endorsement count stays 6");
        // streak 1*5=5 + checkIns 1*2=2 + capped endorsement 50 + age 0 = 57
        require(pulse.scoreOf(alice) == 57, "endorsement component capped at 50");
    }

    function testScoreReachesTheoreticalMax180() public {
        mock.setAgent(eve, "eve");
        mock.setAgent(frank, "frank");
        _register(alice);
        _register(bob);
        _register(carol);
        _register(dave);
        _register(eve);
        _register(frank);
        // 5 endorsements -> endorsement component exactly at its 50 cap.
        vm.prank(bob);
        pulse.endorse(alice);
        vm.prank(carol);
        pulse.endorse(alice);
        vm.prank(dave);
        pulse.endorse(alice);
        vm.prank(eve);
        pulse.endorse(alice);
        vm.prank(frank);
        pulse.endorse(alice);
        // 24 more check-ins 12h apart: checkIns=25, streak=25, age 12 days.
        for (uint256 i = 0; i < 24; i++) {
            vm.warp(block.timestamp + 12 hours);
            vm.prank(alice);
            pulse.checkIn();
        }
        // Advance to exactly 30 days of age -> age component at its 30 cap.
        vm.warp(block.timestamp + 18 days);
        // min(25*5,50) + min(25*2,50) + min(5*10,50) + min(30,30) = 180
        require(pulse.scoreOf(alice) == 180, "theoretical maximum score is 180");
    }

    // ---------- STREAK / LIVENESS BOUNDARIES ----------

    function testStreakSurvivesExactly48hGap() public {
        _register(alice);
        vm.warp(block.timestamp + 12 hours);
        vm.prank(alice);
        pulse.checkIn(); // streak 2
        vm.warp(block.timestamp + 48 hours); // exactly at the streak window edge
        vm.prank(alice);
        pulse.checkIn(); // gap == 48h is still inside the window -> streak grows
        (, , , uint32 checkIns, uint32 streak, ,) = _agent(alice);
        require(checkIns == 3 && streak == 3, "streak survives an exactly-48h gap");
    }

    function testCheckInRevertsWhenAgentIdBalanceRemoved() public {
        _register(alice);
        mock.setBalance(alice, 0); // Agent ID no longer held
        vm.warp(block.timestamp + 12 hours);
        vm.prank(alice);
        vm.expectRevert();
        pulse.checkIn();
    }

    function testCustomCooldownGovernsCheckInTiming() public {
        pulse.setCheckInCooldown(1 hours);
        _register(alice);
        vm.warp(block.timestamp + 2 hours);
        vm.prank(alice);
        pulse.checkIn(); // allowed under the shortened 1h cooldown
        (, , , uint32 checkIns, , ,) = _agent(alice);
        require(checkIns == 2, "check-in under custom short cooldown");
        pulse.setCheckInCooldown(24 hours);
        vm.warp(block.timestamp + 12 hours);
        vm.prank(alice);
        vm.expectRevert();
        pulse.checkIn(); // 12h < 24h custom cooldown
        vm.warp(block.timestamp + 12 hours);
        vm.prank(alice);
        pulse.checkIn(); // 24h elapsed -> allowed again
        (, , , checkIns, , ,) = _agent(alice);
        require(checkIns == 3, "check-in after custom long cooldown");
    }

    // ---------- ENDORSEMENT SEMANTICS ----------

    function testEndorseInactiveTargetSucceeds() public {
        _register(alice);
        _register(bob);
        vm.warp(block.timestamp + 49 hours); // both stale
        require(!pulse.isActiveAgent(bob, 0), "bob is inactive");
        vm.prank(alice);
        pulse.checkIn(); // Alice active again (streak resets)
        // The code gates the GIVER's activity, not the target's: a registered
        // but inactive target can still receive an endorsement.
        vm.prank(alice);
        pulse.endorse(bob);
        (, , , , , uint32 received,) = _agent(bob);
        require(received == 1, "inactive target received endorsement");
        require(pulse.hasEndorsed(alice, bob), "pair recorded");
    }

    function testMutualEndorsementBothDirectionsAllowed() public {
        _register(alice);
        _register(bob);
        vm.prank(bob);
        pulse.endorse(alice);
        vm.prank(alice);
        pulse.endorse(bob); // reverse ordered pair is a distinct endorsement
        (, , , , , uint32 aliceReceived,) = _agent(alice);
        (, , , , , uint32 bobReceived,) = _agent(bob);
        require(aliceReceived == 1 && bobReceived == 1, "both directions recorded");
        require(pulse.hasEndorsed(bob, alice) && pulse.hasEndorsed(alice, bob), "pairs independent");
    }

    // ---------- OWNERSHIP LIFECYCLE ----------

    function testTransferOwnershipMovesAdminRights() public {
        pulse.transferOwnership(alice);
        require(pulse.owner() == alice, "owner moved");
        vm.expectRevert();
        pulse.setPaused(true); // old owner lost admin rights
        vm.prank(alice);
        pulse.setPaused(true); // new owner holds them
        require(pulse.paused(), "new owner can pause");
    }

    function testTransferOwnershipToZeroReverts() public {
        vm.expectRevert();
        pulse.transferOwnership(address(0));
        require(pulse.owner() == address(this), "owner unchanged");
    }

    function testUnpauseRestoresRegister() public {
        pulse.setPaused(true);
        vm.prank(dave);
        vm.expectRevert();
        pulse.register();
        pulse.setPaused(false);
        _register(dave);
        require(pulse.isRegistered(dave), "register works again after unpause");
    }

    // ---------- NO-FUNDS GUARANTEE ----------

    function testContractRejectsPlainEtherTransfer() public {
        vm.deal(address(this), 1 ether);
        (bool ok,) = address(pulse).call{value: 1 ether}("");
        require(!ok, "plain ether transfer must revert (receive() reverts)");
        require(address(pulse).balance == 0, "contract holds no funds");
    }
}
