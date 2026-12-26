--- tests/unit/shortcuts/engine/lifecycle/test_facade_rebind.lua

--- ==============================================================================
--- MODULE: Shortcuts Facade Layout Rebind
--- DESCRIPTION:
--- A keyboard layout change releases every registration before taking the new
--- ones. A refusal on the way leaves a recovery claim: the layer still counts
--- as on, the next rebind or start recovers it, and a pause or the switch keeps
--- it parked.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.lifecycle.facade_desk")

local REBIND = "keyboard.stop,bindings.rebind,keyboard.start"
local RECOVER = "bindings.resume_hotkeys_after_pause,keyboard.resume_after_pause"

--- Runs a scenario whose layout rebind has just been refused.
local function after_refused_rebind(options, scenario)
	Desk.with_facade(options, function(facade, desk)
		desk.bindings_started = true
		desk.answers["bindings.rebind"] = false
		helpers.assert_eq(facade.rebind_for_layout(), false)
		desk.answers["bindings.rebind"] = nil
		desk.bindings_started = false
		Desk.take(desk)
		scenario(facade, desk)
	end)
end

helpers.describe("Shortcuts facade: layout rebind", function()
	helpers.it("releases every old registration before the new ones", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.bindings_started = true
			helpers.assert_eq(facade.rebind_for_layout(), true)
			helpers.assert_eq(Desk.take(desk), REBIND)
			desk.answers["bindings.has_pause_debt"] = false
			helpers.assert_eq(facade.has_bindings_pause_debt(), false, "no recovery is owed")
		end)
	end)

	helpers.it("never starts a layer that is off, or parked", function()
		Desk.with_facade(nil, function(facade, desk)
			helpers.assert_eq(facade.rebind_for_layout(), false)
			desk.bindings_started = true
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.rebind_for_layout(), false)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("releases everything again when a new registration is refused", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.bindings_started = true
			desk.answers["keyboard.start"] = false
			helpers.assert_eq(facade.rebind_for_layout(), false)
			helpers.assert_eq(Desk.take(desk),
				REBIND .. ",keyboard.pause,bindings.pause_hotkeys_only,keyboard.pause")
		end)
	end)

end)

helpers.describe("Shortcuts facade: a refused rebind", function()
	local ROLLBACKS = {
		{ without = { "bindings.pause_hotkeys_only" }, undo = "keyboard.pause,bindings.pause,keyboard.pause" },
		{ without = { "bindings.pause_hotkeys_only", "bindings.pause", "keyboard.pause" },
			undo = "keyboard.stop,bindings.stop,keyboard.stop" },
	}
	for _, case in ipairs(ROLLBACKS) do
		helpers.it("releases with what the children offer: " .. case.undo, function()
			Desk.with_facade({ without = case.without }, function(facade, desk)
				desk.bindings_started = true
				desk.answers["keyboard.start"] = false
				helpers.assert_eq(facade.rebind_for_layout(), false)
				helpers.assert_eq(Desk.take(desk), REBIND .. "," .. case.undo)
			end)
		end)
	end

	helpers.it("still counts the layer on and owing after a refused rebind", function()
		after_refused_rebind(nil, function(facade, desk)
			helpers.assert_eq(facade.is_bindings_started(), true)
			helpers.assert_eq(facade.has_bindings_pause_debt(), true)
			helpers.assert_eq(desk.calls[1], nil, "the claim answers without asking the child")
			facade.pause_bindings("script")
			helpers.assert_eq(facade.is_bindings_started(), false, "parked is not on")
		end)
	end)

	helpers.it("recovers at the next layout change, without touching the action scope", function()
		after_refused_rebind(nil, function(facade, desk)
			helpers.assert_eq(facade.rebind_for_layout(), true)
			helpers.assert_eq(Desk.take(desk), RECOVER)
			helpers.assert_eq(desk.args["keyboard.resume_after_pause"].n, 0,
				"the recovery hands the keyboard shortcuts no candidate")
			helpers.assert_eq(facade.is_bindings_started(), false)
		end)
	end)

	local RECOVERIES = {
		{ without = { "bindings.resume_hotkeys_after_pause", "keyboard.resume_after_pause" },
			calls = "bindings.resume_after_pause,keyboard.start" },
		{ without = { "bindings.pause_hotkeys_only" }, fail = true,
			calls = "bindings.resume_hotkeys_after_pause,keyboard.resume_after_pause,keyboard.pause,bindings.pause" },
		{ without = { "bindings.pause_hotkeys_only", "bindings.pause", "keyboard.pause" }, fail = true,
			calls = "bindings.resume_hotkeys_after_pause,keyboard.resume_after_pause,keyboard.stop,bindings.stop" },
		{ without = {}, fail = true,
			calls = "bindings.resume_hotkeys_after_pause,keyboard.resume_after_pause,keyboard.pause,"
				.. "bindings.pause_hotkeys_only" },
	}
	for _, case in ipairs(RECOVERIES) do
		helpers.it("recovers with what the children offer: " .. case.calls, function()
			after_refused_rebind({ without = case.without }, function(facade, desk)
				if case.fail then desk.answers["keyboard.resume_after_pause"] = false end
				helpers.assert_eq(facade.rebind_for_layout(), not case.fail)
				helpers.assert_eq(Desk.take(desk), case.calls)
				desk.answers["bindings.has_pause_debt"] = false
				helpers.assert_eq(facade.has_bindings_pause_debt(), case.fail == true,
					"a refused recovery is still owed")
			end)
		end)
	end

	helpers.it("waits for the pause before recovering", function()
		after_refused_rebind(nil, function(facade, desk)
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.rebind_for_layout(), false)
			helpers.assert_eq(facade.start(), false)
			helpers.assert_eq(Desk.take(desk), "")
			helpers.assert_eq(facade.has_bindings_pause_debt(), true)
		end)
	end)
end)

helpers.describe("Shortcuts facade: recovery through a start or a resume", function()
	helpers.it("a start recovers the refused rebind", function()
		after_refused_rebind(nil, function(facade, desk)
			helpers.assert_eq(facade.start(), true)
			desk.answers["bindings.has_pause_debt"] = false
			helpers.assert_eq(facade.has_bindings_pause_debt(), false, "nothing is owed once recovered")
		end)
	end)

	helpers.it("a refused start keeps the recovery owed", function()
		after_refused_rebind(nil, function(facade, desk)
			desk.answers["keyboard.start"] = false
			helpers.assert_eq(facade.start(), false)
			helpers.assert_eq(facade.is_bindings_started(), true)
		end)
	end)

	helpers.it("a resume restores the keep-awake intent of the rebind", function()
		after_refused_rebind(nil, function(facade, desk)
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings("script"), true)
			helpers.assert_eq(Desk.take(desk),
				"actions.resume_after_cleanup,bindings.resume_rebind_after_pause,keyboard.resume_after_pause")
			helpers.assert_eq(facade.is_bindings_started(), false, "nothing is owed any more")
		end)
	end)

	local FALLBACKS = {
		{ without = { "bindings.resume_rebind_after_pause" }, call = "bindings.resume_after_pause" },
		{ without = { "bindings.resume_rebind_after_pause", "bindings.resume_after_pause" },
			call = "bindings.start" },
	}
	for _, case in ipairs(FALLBACKS) do
		helpers.it("a resume recovers through " .. case.call, function()
			after_refused_rebind({ without = case.without }, function(facade, desk)
				helpers.assert_eq(facade.resume_bindings("script"), true)
				helpers.assert_eq(Desk.take(desk),
					"actions.resume_after_cleanup," .. case.call .. ",keyboard.resume_after_pause")
			end)
		end)
	end

	helpers.it("a refused resume keeps the recovery owed", function()
		after_refused_rebind(nil, function(facade, desk)
			desk.answers["bindings.resume_rebind_after_pause"] = false
			helpers.assert_eq(facade.resume_bindings("script"), false)
			helpers.assert_nil(Desk.take(desk):find("keyboard.resume_after_pause", 1, true))
			helpers.assert_eq(facade.is_bindings_started(), true)
		end)
	end)

	helpers.it("a resume overtaken by a pause while recovering starts nothing more", function()
		after_refused_rebind(nil, function(facade, desk)
			desk.hooks["actions.resume_after_cleanup"] = function() facade.pause_bindings("script") end
			helpers.assert_eq(facade.resume_bindings("script"), false)
			helpers.assert_nil(Desk.take(desk):find("bindings.resume_rebind_after_pause", 1, true))
		end)
	end)
end)

helpers.describe("Shortcuts facade: what the layer owes", function()
	helpers.it("answers with the registry's own words", function()
		Desk.with_facade(nil, function(facade, desk)
			helpers.assert_eq(facade.has_bindings_pause_debt(), true)
			desk.answers["bindings.has_pause_debt"] = false
			helpers.assert_eq(facade.has_bindings_pause_debt(), false)
			desk.answers["bindings.has_pause_debt"] = "nil"
			helpers.assert_nil(facade.has_bindings_pause_debt())
			helpers.assert_eq(facade.is_bindings_started(), false)
			desk.bindings_started = true
			helpers.assert_eq(facade.is_bindings_started(), true)
		end)
	end)

	helpers.it("owes nothing when the registry cannot be asked", function()
		Desk.with_facade({ without = { "bindings.has_pause_debt" } }, function(facade)
			helpers.assert_eq(facade.has_bindings_pause_debt(), false)
		end)
	end)
end)

return true
