--- tests/unit/layouts/adapters/input_source/test_keyboard_layout_group_labels.lua

--- ==============================================================================
--- MODULE: Keyboard Layout — labels after a group change
--- DESCRIPTION:
--- With several layouts loaded, an X11 group hotkey changes the active one
--- without a new keymap: the next keystroke renews the injection table in the
--- new group. The key labels and the layout's name stayed those of the group
--- read at the last full resolution, so the magic key, the keyboard map and
--- the diagnostics spoke of one layout while the driver typed in another.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.layouts.adapters.keyboard_layout_scripted_fixture")

--- Runs body over a resolved X11 session whose user then switched to `group`.
local function with_switched(group, body)
	Session.with_session({}, function(layout, state)
		helpers.assert_eq(layout.refresh(), true)
		helpers.assert_eq(layout.layout_name(), "French")
		state.live = nil
		state.answer.inverse_receipt_group = function() return group, group == nil and "unknown" or nil end
		body(layout, state)
	end)
end

helpers.describe("keyboard_layout: labels after an X11 group change (group-labels)", function()
	helpers.it("names and labels the group the table was renewed in", function()
		with_switched(2, function(layout)
			helpers.assert_eq(layout.is_ready(), true, "the table renews in the new group")
			helpers.assert_eq(layout.layout_name(), "English (US)")
			helpers.assert_eq(layout.base_symbol(16), { text = "q", dead = false })
			helpers.assert_eq(layout.base_symbol(17), { text = "w", dead = false })
		end)
	end)

	helpers.it("keeps them when the group is the same", function()
		with_switched(1, function(layout)
			helpers.assert_eq(layout.is_ready(), true)
			helpers.assert_eq(layout.layout_name(), "French")
			helpers.assert_eq(layout.base_symbol(17), { text = "^", dead = true })
		end)
	end)

	helpers.it("follows a second change, asked about in between or not", function()
		for _, asked in ipairs({ false, true }) do
			with_switched(2, function(layout, state)
				helpers.assert_eq(layout.is_ready(), true)
				if asked then helpers.assert_eq(layout.base_symbol(16).text, "q") end
				state.live = nil
				state.answer.inverse_receipt_group = nil
				helpers.assert_eq(layout.is_ready(), true)
				helpers.assert_eq(layout.base_symbol(16).text, "a")
				helpers.assert_eq(layout.layout_name(), "French")
			end)
		end
	end)

	helpers.it("renews nothing in a group it cannot name", function()
		with_switched(nil, function(layout)
			helpers.assert_eq(layout.is_ready(), false)
			helpers.assert_eq(layout.layout_name(), nil)
		end)
	end)

	helpers.it("labels no key from a keymap that was dropped", function()
		with_switched(2, function(layout, state)
			helpers.assert_eq(layout.is_ready(), true)
			state.native = false
			helpers.assert_eq(layout.refresh(), false)
			helpers.assert_eq(layout.base_symbol(16), nil)
		end)
		with_switched(2, function(layout)
			helpers.assert_eq(layout.is_ready(), true)
			layout._load_keymap_for_test(nil)
			helpers.assert_eq(layout.base_symbol(16), nil)
		end)
	end)
end)

return true
