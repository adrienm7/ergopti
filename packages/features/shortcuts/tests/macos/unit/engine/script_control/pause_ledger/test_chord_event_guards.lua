--- tests/unit/shortcuts/engine/script_control/pause_ledger/test_chord_event_guards.lua

--- ==============================================================================
--- MODULE: Script Control Chord Event Guards
--- DESCRIPTION:
--- A key event the system cannot describe passes through without an error, a
--- chord needs a right Option press the tap saw, and a sentinel is accepted as
--- the system delivers it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local SLOT = "script_altgr_enter"





-- ===================================
-- ===================================
-- ======= 1/ Scenario Helpers =======
-- ===================================
-- ===================================

local function started(scenario)
	Desk.run(function(desk)
		desk.start()
		desk.forget_logs()
		scenario(desk)
	end)
end

--- The errors the tap callback raised, as the logger recorded them.
local function raised(desk)
	for _, record in ipairs(desk.logs) do
		if record.level == "callback" then return record.text end
	end
	return nil
end





-- ====================================
-- ====================================
-- ======= 2/ Unreadable Events =======
-- ====================================
-- ====================================

helpers.describe("script control: a chord key the system cannot describe", function()
	local cases = {
		{ name = "no flags table", edit = function(desk) desk.backing.getFlags = function() return nil end end },
		{ name = "no raw flags", edit = function(desk) desk.backing.rawFlags = function() return nil end end },
		{ name = "no modifier masks", edit = function() hs.eventtap.event.rawFlagMasks = nil end },
	}
	for _, case in ipairs(cases) do
		helpers.it("passes through with " .. case.name, function()
			started(function(desk)
				desk.arm()
				local event = desk.real_key(Desk.PHYSICAL[SLOT])
				case.edit(desk)
				helpers.assert_eq(desk.send(event), false)
				helpers.assert_nil(raised(desk))
			end)
		end)
	end

	helpers.it("passes through when neither Option bit is set", function()
		started(function(desk)
			desk.arm()
			helpers.assert_eq(desk.send(desk.real_key(Desk.PHYSICAL[SLOT], { alt = true }, 0x100)), false)
			helpers.assert_eq(#desk.deferred, 0)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Chord Sequences =======
-- ==================================
-- ==================================

helpers.describe("script control: the right Option press a chord needs", function()
	helpers.it("runs no chord for a key when the tap saw no press", function()
		started(function(desk)
			helpers.assert_eq(desk.send(desk.real_key(Desk.PHYSICAL[SLOT])), false)
			helpers.assert_eq(#desk.deferred, 0)
		end)
	end)

	helpers.it("runs the chord of the very first press after a start", function()
		started(function(desk)
			desk.send(Desk.flags(Desk.RIGHT_OPTION))
			helpers.assert_eq(desk.send(desk.real_key(Desk.PHYSICAL[SLOT])), true)
		end)
	end)

	helpers.it("allows no action delivery before the tap ever started", function()
		Desk.run(function(desk)
			local action = desk.sc.get_shortcut_actions()[SLOT]
			local guard = desk.sc.capture_action_delivery_guard(desk.sc.BINDING_PREFIX .. SLOT, action)
			helpers.assert_eq(guard(), false)
			desk.start()
			guard = desk.sc.capture_action_delivery_guard(desk.sc.BINDING_PREFIX .. SLOT, action)
			helpers.assert_eq(guard(), true)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 4/ Sentinels =======
-- ============================
-- ============================

helpers.describe("script control: sentinel events", function()
	helpers.it("accepts a tagged sentinel delivered as a native event", function()
		started(function(desk)
			local event = desk.real_key(Desk.SENTINEL[SLOT], { ctrl = true, shift = true })
			desk.backing.getType = function() return Desk.KEY_DOWN end
			helpers.assert_eq(desk.send(event), true)
		end)
	end)

	helpers.it("says which slot has no sentinel keycode", function()
		started(function(desk)
			local keycodes = package.loaded["platform.input.keycodes"]
			local sentinels = {}
			for slot, name in pairs(keycodes.SCRIPT_CHORD_SENTINELS) do sentinels[slot] = name end
			sentinels[SLOT] = nil
			keycodes.SCRIPT_CHORD_SENTINELS = sentinels
			desk.send(Desk.key(0))
			helpers.assert_true((raised(desk) or ""):find("script control: no sentinel for " .. SLOT, 1, true) ~= nil,
				tostring(raised(desk)))
		end)
	end)
end)
