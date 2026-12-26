--- tests/unit/shortcuts/sequences/test_layout_switch_pairs.lua

--- ==============================================================================
--- MODULE: The System's Layout Switch Pairs (Linux)
--- DESCRIPTION:
--- Which modifier pairs each XKB grp option switches the layout with, the
--- session read once, and whether a bound release uses one of them.
--- ==============================================================================

local helpers = require("tests.helpers")

local function with_session(options, body)
	local world = { reads = 0, options = options }
	local restore = helpers.keep_loaded({ "layouts.adapters.keyboard_layout" })
	package.loaded["layouts.adapters.keyboard_layout"] = { session_options = function()
		world.reads = world.reads + 1
		return world.options
	end }
	local ok, err = pcall(body, helpers.load_module("shortcuts.engine.layout_switch"), world)
	restore()
	if not ok then error(err, 0) end
end

helpers.describe("Linux layout switch pairs (layout-switch-keys)", function()
	helpers.it("names the pairs of each option", function()
		local Switch = require("shortcuts.engine.layout_switch")
		local ctrl_left = { "left_ctrl", "left_shift" }
		helpers.assert_eq(Switch.pairs_of("grp:ctrl_shift_toggle"), { ctrl_left, { "left_ctrl", "right_shift" } })
		helpers.assert_eq(Switch.pairs_of("grp:lctrl_lshift_toggle"), { ctrl_left })
		helpers.assert_eq(Switch.pairs_of("grp:lctrl_lshift_toggle_rctrl_rshift_toggle"), { ctrl_left })
		helpers.assert_eq(Switch.pairs_of("caps:none, grp:shifts_toggle"), { { "left_shift", "right_shift" } })
		helpers.assert_eq(Switch.pairs_of("caps:none,grp:alt_shift_toggle"), {})
		helpers.assert_eq(Switch.pairs_of(""), {})
	end)

	helpers.it("asks the desktop once, and again only when told", function()
		with_session("grp:shifts_toggle", function(Switch, world)
			helpers.assert_eq(Switch.current(), { { "left_shift", "right_shift" } })
			world.options = ""
			helpers.assert_eq(#Switch.current(), 1, "kept")
			helpers.assert_eq(world.reads, 1)
			helpers.assert_eq(Switch.current(true), {})
			helpers.assert_eq(world.reads, 2)
		end)
	end)

	helpers.it("says a release meets the switch only on the same ordered pair", function()
		with_session("grp:shifts_toggle", function(Switch, world)
			helpers.assert_eq(Switch.meets({}), false)
			helpers.assert_eq(world.reads, 0, "nothing bound asks nothing")
			helpers.assert_eq(Switch.meets({ { "left_shift", "right_shift" } }), true)
			helpers.assert_eq(Switch.meets({ { "right_shift", "left_shift" } }), false)
			helpers.assert_eq(Switch.meets({ { "left_shift", "left_ctrl" } }), false)
			helpers.assert_eq(Switch.meets({ { "left_ctrl", "right_shift" } }), false)
			helpers.assert_eq(Switch.meets({ { "left_ctrl", "left_alt" }, { "left_shift", "right_shift" } }), true)
		end)
	end)
end)
