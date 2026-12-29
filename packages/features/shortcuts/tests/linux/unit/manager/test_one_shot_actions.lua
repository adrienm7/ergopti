--- tests/unit/shortcuts/manager/test_one_shot_actions.lua

--- ==============================================================================
--- MODULE: One-Shot Modifier Actions (Linux shortcuts)
--- DESCRIPTION:
--- The one-shot Shift and every sticky_* action arm the modifiers their id names
--- on the tap-hold engine, and report a refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

local CTRL, SHIFT, ALT, SUPER, ALTGR = 29, 42, 56, 125, 100

local STICKY = {
	sticky_ctrl = { CTRL },
	sticky_cmd = { SUPER },
	sticky_option = { ALT },
	sticky_altgr = { ALTGR },
	sticky_cmd_shift = { SUPER, SHIFT },
	sticky_cmd_option = { SUPER, ALT },
	sticky_cmd_ctrl = { SUPER, CTRL },
	sticky_option_shift = { ALT, SHIFT },
	sticky_option_ctrl = { ALT, CTRL },
	sticky_ctrl_shift = { CTRL, SHIFT },
	sticky_altgr_shift = { ALTGR, SHIFT },
	sticky_cmd_option_shift = { SUPER, ALT, SHIFT },
	sticky_cmd_option_ctrl = { SUPER, ALT, CTRL },
	sticky_cmd_shift_ctrl = { SUPER, SHIFT, CTRL },
	sticky_option_shift_ctrl = { ALT, SHIFT, CTRL },
	sticky_hyper = { CTRL, ALT, SHIFT, SUPER },
}

helpers.describe("shortcuts manager: one-shot modifiers", function()
	for id, codes in pairs(STICKY) do
		helpers.it(id .. " arms its modifiers for the next key", function()
			Fixture.with(nil, function(world, manager)
				world.armed = true
				helpers.assert_eq(manager.action_handlers()[id](), true)
				helpers.assert_eq(world.sticky, codes)
				helpers.assert_eq(world.records, { { app = "editor", key = id } })
				helpers.assert_true(not world.logged("warn", "not armed"))
				world.armed, world.refusal = false, "no engine"
				helpers.assert_eq(manager.action_handlers()[id](), false)
				helpers.assert_true(world.logged("warn", "Sticky modifiers " .. id .. " not armed: no engine."))
			end)
		end)
	end

	helpers.it("refuses an id that is no sticky action, and an unknown modifier", function()
		Fixture.with(nil, function(_, manager)
			local ok, message = pcall(manager.sticky_codes, "select_line")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("not a sticky action: select_line", 1, true) ~= nil)
			helpers.assert_true(not pcall(manager.sticky_codes, nil))
			ok, message = pcall(manager.sticky_codes, "sticky_ctrl_fn")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("unknown sticky modifier fn", 1, true) ~= nil)
		end)
	end)

	helpers.it("the one-shot Shift answers what the hook answers", function()
		Fixture.with(nil, function(world, manager)
			world.armed = true
			helpers.assert_eq(manager.action_handlers()["one_shot_shift"](), true)
			helpers.assert_eq(world.records, { { app = "editor", key = "one_shot_shift" } })
			helpers.assert_true(not world.logged("warn", "not armed"))
			world.armed, world.refusal = false, "a key already holds a one-shot Shift"
			helpers.assert_eq(manager.arm_one_shot_shift(), false)
			helpers.assert_true(world.logged("warn", "One-shot Shift not armed: a key already holds"))
		end)
	end)
end)
