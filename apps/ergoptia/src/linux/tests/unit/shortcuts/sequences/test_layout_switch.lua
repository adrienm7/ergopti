--- tests/unit/shortcuts/sequences/test_layout_switch.lua

--- ==============================================================================
--- MODULE: The System's Layout Switch Keys
--- DESCRIPTION:
--- Which modifier pairs XKB's `grp:` options switch the layout with, as the
--- sequence editor and the menu warn about them.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs body(LayoutSwitch, asked) over a session whose options are `options`.
local function with_options(options, body)
	local names = { "shortcuts.engine.layout_switch", "layouts.adapters.keyboard_layout" }
	local saved, asked = {}, { times = 0 }
	for _, name in ipairs(names) do saved[name], package.loaded[name] = package.loaded[name], nil end
	package.loaded["layouts.adapters.keyboard_layout"] = {
		session_options = function() asked.times = asked.times + 1 return options end,
	}
	local ok, detail = xpcall(function() body(require("shortcuts.engine.layout_switch"), asked) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(detail, 0) end
end

local SEARCH = { { "left_ctrl", "left_shift" } }

helpers.describe("layout switch: XKB options (release-chord)", function()
	helpers.it("(release-chord) Ctrl+Shift switching the layout is met by the shipped pair", function()
		for _, options in ipairs({ "grp:ctrl_shift_toggle", "compose:menu,grp:lctrl_lshift_toggle" }) do
			with_options(options, function(LayoutSwitch)
				helpers.assert_true(LayoutSwitch.meets(SEARCH), options)
				helpers.assert_true(not LayoutSwitch.meets({}), "nothing is bound")
			end)
		end
	end)

	helpers.it("(release-chord) other options meet nothing", function()
		for _, options in ipairs({ "", "grp:alt_shift_toggle", "grp:win_space_toggle,caps:escape", "grp:shifts_toggle" }) do
			with_options(options, function(LayoutSwitch) helpers.assert_true(not LayoutSwitch.meets(SEARCH), options) end)
		end
	end)

	helpers.it("(release-chord) the menu asks the desktop once, the editor every time it opens", function()
		with_options("grp:ctrl_shift_toggle", function(LayoutSwitch, asked)
			LayoutSwitch.meets(SEARCH)
			LayoutSwitch.meets(SEARCH)
			helpers.assert_eq(asked.times, 1)
			LayoutSwitch.current(true)
			helpers.assert_eq(asked.times, 2)
		end)
	end)
end)
