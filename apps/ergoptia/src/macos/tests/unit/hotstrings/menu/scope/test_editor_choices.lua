--- tests/unit/hotstrings/menu/scope/test_editor_choices.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Choices Tests
--- DESCRIPTION:
--- The display chosen inside the editor's page was kept by nothing: each start of
--- the app came back to the first one. Covers the choice from the page to the
--- saved state.
--- ==============================================================================

local helpers = require("tests.helpers")
local choices = require("hotstrings.ui.menu.editor_choices")

--- Keeps one choice in a fresh state.
--- @return table outcome The state, the answer, and how many times it was written.
local function keep(change, written)
	local state, saves = { custom_editor_view = "", custom_editor_side_form = true }, 0
	local kept = choices.keep(state, change, function()
		saves = saves + 1
		return written
	end)
	return { state = state, kept = kept, saves = saves }
end

helpers.describe("hotstring editor choices", function()
	helpers.it("writes each choice of the page under its own setting", function()
		for key, case in pairs({
			view            = { "custom_editor_view", "text" },
			side_form       = { "custom_editor_side_form", false },
			auto_close      = { "custom_close_on_add", true },
			default_section = { "custom_default_section", "work" },
		}) do
			local outcome = keep({ key = key, value = case[2] }, true)
			helpers.assert_eq(outcome.state[case[1]], case[2], key)
			helpers.assert_eq({ outcome.kept, outcome.saves }, { true, 1 }, key)
		end
	end)

	helpers.it("says when the choice did not reach the disk", function()
		helpers.assert_eq(keep({ key = "view", value = "text" }, false).kept, false)
		helpers.assert_eq(keep({ key = "view", value = "text" }, nil).kept, false)
	end)

	helpers.it("writes nothing for a choice no setting keeps", function()
		local outcome = keep({ key = "colour", value = "red" }, true)
		helpers.assert_eq({ outcome.kept, outcome.saves }, { false, 0 })
		helpers.assert_eq(outcome.state, { custom_editor_view = "", custom_editor_side_form = true })
	end)

	helpers.it("connects the page's window to the menu that keeps its choices", function()
		local wired, state, drawn = {}, {}, 0
		local editor = {
			set_update_menu = function(redraw) wired.redraw = redraw end,
			set_update_pref = function(keep_choice) wired.keep = keep_choice end,
		}
		choices.connect(editor, state, function() return true end, function() drawn = drawn + 1 end)
		wired.redraw()
		helpers.assert_eq(drawn, 1)
		helpers.assert_eq(wired.keep({ key = "view", value = "compact" }), true)
		helpers.assert_eq(state.custom_editor_view, "compact")
		choices.connect({}, state, function() return true end, function() end)
	end)
end)
