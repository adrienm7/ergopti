--- tests/unit/shortcuts/engine/lifecycle/test_facade_reports.lua

--- ==============================================================================
--- MODULE: Shortcuts Facade Reports
--- DESCRIPTION:
--- The finer promises of the facade: every child that does not settle is named,
--- a transaction overtaken mid-way touches no later child, a resume honors only
--- a switch that is still on, and a rebind that went well owes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.lifecycle.facade_desk")

local CHILD_CALLS = {
	shortcut_action_scope = "actions.force_cleanup", bindings = "bindings.stop",
	script_control = "script.stop", keyboard_shortcuts = "keyboard.stop",
	layer_wheel = "wheel.stop", shortcut_sequences = "sequences.stop",
}

helpers.describe("Shortcuts facade: a child that does not settle is named", function()
	for name, call in pairs(CHILD_CALLS) do
		-- The sequences' stop answers for them and has no refusal of its own.
		if name ~= "shortcut_sequences" then
			helpers.it("names " .. name .. " at stop", function()
				Desk.with_facade(nil, function(facade, desk)
					desk.answers[call] = false
					helpers.assert_eq(facade.stop(), false)
					helpers.assert_true(Desk.logged(desk, "Shortcut child '" .. name .. "' stop did not settle"),
						table.concat(desk.errors, "\n"))
				end)
			end)
		end
	end

	helpers.it("names shortcut_sequences at stop", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.answers["sequences.stop"] = "raise"
			helpers.assert_eq(facade.stop(), false)
			helpers.assert_true(Desk.logged(desk, "Shortcut child 'shortcut_sequences' stop did not settle"))
		end)
	end)

	local PARKED = { shortcut_action_scope = "actions.force_cleanup", bindings = "bindings.pause",
		keyboard_shortcuts = "keyboard.pause" }
	for name, call in pairs(PARKED) do
		helpers.it("names " .. name .. " at a pause and at a resume under another claim", function()
			Desk.with_facade(nil, function(facade, desk)
				desk.answers[call] = false
				local text = "Shortcut child '" .. name .. "' stop did not settle"
				helpers.assert_eq(facade.pause_bindings("script"), false)
				helpers.assert_true(Desk.logged(desk, text))
				desk.errors = {}
				helpers.assert_eq(facade.resume_bindings("other"), false)
				helpers.assert_true(Desk.logged(desk, text), table.concat(desk.errors, "\n"))
			end)
		end)
	end

	helpers.it("logs nothing for a start that goes well", function()
		Desk.with_facade(nil, function(facade, desk)
			helpers.assert_eq(facade.start(), true)
			helpers.assert_eq(#desk.errors, 0)
		end)
	end)
end)

helpers.describe("Shortcuts facade: overtaken and resumed", function()
	helpers.it("undoes only the children reached when a pause lands in one", function()
		Desk.with_facade(nil, function(facade, desk)
			local before
			desk.hooks["bindings.start"] = function()
				facade.pause_bindings("script")
				before = #desk.calls
			end
			helpers.assert_eq(facade.start(), false)
			local after = {}
			for index = before + 1, #desk.calls do after[#after + 1] = desk.calls[index] end
			helpers.assert_eq(table.concat(after, ","), "bindings.stop,actions.force_cleanup",
				"the configurable shortcuts were never reached")
		end)
	end)

	helpers.it("starts nothing at the resume of a layer that was off", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings_after_pause("script"), true)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("forgets the switch turned on then off, even once its claim is released", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			facade.set_feature_intent_under_pause(true)
			facade.set_feature_intent_under_pause(false)
			facade.release_bindings_pause_claim("feature_toggle")
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings_after_pause("script"), true)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)
end)

helpers.describe("Shortcuts facade: what a layout change owes", function()
	helpers.it("owes nothing after a rebind that went well", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.bindings_started = true
			desk.answers["bindings.has_pause_debt"] = false
			helpers.assert_eq(facade.rebind_for_layout(), true)
			helpers.assert_eq(facade.has_bindings_pause_debt(), false)
		end)
	end)

	helpers.it("owes nothing for a layout change that arrived behind a pause", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.bindings_started = true
			desk.answers["bindings.has_pause_debt"] = false
			facade.pause_bindings("script")
			helpers.assert_eq(facade.rebind_for_layout(), false)
			facade.release_bindings_pause_claim("script")
			helpers.assert_eq(facade.has_bindings_pause_debt(), false)
		end)
	end)
end)

return true
