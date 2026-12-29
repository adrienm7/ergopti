--- tests/unit/shortcuts/ui/test_action_picker_successor.lua

--- ==============================================================================
--- MODULE: Action Picker Successor
--- DESCRIPTION:
--- A picker opened while an earlier one is still being built keeps the user's
--- choice: the abandoned window is deleted and never takes the picker back.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.support.shortcuts.action_picker_window_fixture")

--- Replaces the first picker, while its window factory runs, by a second one.
local function replace_while_building(picker, h, chosen, also)
	h.on_show = function()
		h.on_show = nil
		helpers.assert_eq(picker.close(), true)
		helpers.assert_eq(h.open({ title = "Second", items = {} }, function(id)
			chosen[#chosen + 1] = id
			return true
		end), true)
		if also then also() end
	end
	helpers.assert_eq(h.open(), false, "the replaced picker did not open")
end

helpers.describe("action picker replaced while its window is built", function()
	helpers.it("(successor) leaves the second picker able to confirm", function()
		with_picker(function(picker, h)
			local chosen = {}
			replace_while_building(picker, h, chosen)
			helpers.assert_eq(h.views[1].deleted, true)
			helpers.assert_eq(h.views[2].deleted, false)
			h.post({ action = "confirm", id = "picked" }, h.views[2])
			helpers.assert_eq(chosen, { "picked" })
			helpers.assert_eq(h.views[2].deleted, true)
		end)
	end)

	helpers.it("(successor) reports an abandoned window it cannot delete", function()
		for _, mode in ipairs({ "refuse", "throw" }) do
			with_picker(function(picker, h)
				local chosen = {}
				replace_while_building(picker, h, chosen, function() h.delete_mode = mode end)
				helpers.assert_true(h.logged("error", "superseded window was not deleted"), mode)
				h.delete_mode = nil
				h.post({ action = "confirm", id = "picked" }, h.views[2])
				helpers.assert_eq(chosen, { "picked" }, mode)
			end)
		end
	end)

	helpers.it("(successor) logs nothing when the abandoned window goes", function()
		with_picker(function(picker, h)
			replace_while_building(picker, h, {})
			helpers.assert_eq(h.logged("error", "superseded window"), false)
		end)
	end)

	helpers.it("(successor) retries an abandoned window nothing replaced", function()
		with_picker(function(picker, h)
			h.on_show = function()
				h.on_show = nil
				picker.close()
				h.delete_mode = "refuse"
			end
			helpers.assert_eq(h.open(), false)
			helpers.assert_eq(h.open(), false, "the window it could not delete still owns the picker")
			h.delete_mode = nil
			helpers.assert_eq(h.open(), true)
			helpers.assert_eq(h.views[1].deleted, true)
		end)
	end)
end)
