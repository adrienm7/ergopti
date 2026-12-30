--- tests/unit/shortcuts/engine/lifecycle/test_facade_claims.lua

--- ==============================================================================
--- MODULE: Shortcuts Facade Pause Claims
--- DESCRIPTION:
--- What a pause holds and what its resume gives back: the Shortcuts switch and
--- the script pause each own a claim, the layer starts again only when no claim
--- is left, and a feature switched during a script pause is honored after it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.lifecycle.facade_desk")

local PARK = "actions.force_cleanup,bindings.pause,keyboard.pause"
local RESUME = "actions.resume_after_cleanup,bindings.resume_after_pause,keyboard.resume_after_pause"
local UNDO = "keyboard.pause,bindings.pause,actions.force_cleanup"

--- The set_feature values the sequences were told, as text.
local function switches(desk)
	local seen = {}
	desk.hooks["sequences.set_feature"] = function(on) seen[#seen + 1] = tostring(on) end
	return seen
end

helpers.describe("Shortcuts facade: pausing", function()
	helpers.it("parks the layer and the actions but neither the wheel nor script control", function()
		Desk.with_facade(nil, function(facade, desk)
			helpers.assert_eq(facade.pause_bindings("script"), true)
			helpers.assert_eq(Desk.take(desk), PARK)
		end)
	end)

	helpers.it("stops the children that cannot pause", function()
		Desk.with_facade({ without = { "bindings.pause", "keyboard.pause" } }, function(facade, desk)
			helpers.assert_eq(facade.pause_bindings("script"), true)
			helpers.assert_eq(Desk.take(desk), "actions.force_cleanup,bindings.stop,keyboard.stop")
		end)
	end)

	for _, parent in ipairs({ "none", "", "feature_toggle" }) do
		helpers.it("counts the parent '" .. parent .. "' as the Shortcuts switch", function()
			Desk.with_facade(nil, function(facade, desk)
				local seen = switches(desk)
				facade.pause_bindings(parent ~= "none" and parent or nil)
				helpers.assert_eq(table.concat(seen, ","), "false")
				helpers.assert_eq(facade.release_bindings_pause_claim("feature_toggle"), true)
				helpers.assert_eq(table.concat(seen, ","), "false,true")
			end)
		end)
	end

	helpers.it("does not turn the sequences' switch for a pause", function()
		Desk.with_facade(nil, function(facade, desk)
			local seen = switches(desk)
			facade.pause_bindings("script")
			facade.release_bindings_pause_claim("script")
			helpers.assert_eq(#seen, 0)
		end)
	end)

	helpers.it("releases a claim nobody holds without telling anyone", function()
		Desk.with_facade(nil, function(facade, desk)
			local seen = switches(desk)
			helpers.assert_eq(facade.release_bindings_pause_claim(nil), true)
			helpers.assert_eq(#seen, 0)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("does not spoil a start when a claim nobody holds is released inside it", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.hooks["bindings.start"] = function() facade.release_bindings_pause_claim("script") end
			helpers.assert_eq(facade.start(), true)
		end)
	end)
end)

helpers.describe("Shortcuts facade: resuming", function()
	helpers.it("resumes the layer once the only claim is released", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings("script"), true)
			helpers.assert_eq(Desk.take(desk), RESUME)
			helpers.assert_eq(desk.args["bindings.resume_after_pause"][1], false)
		end)
	end)

	helpers.it("passes a candidate and its claims to the configurable shortcuts", function()
		Desk.with_facade(nil, function(facade, desk)
			local candidate, claims = { shortcuts = {} }, { "claim" }
			helpers.assert_eq(facade.resume_bindings(nil, candidate, claims), true)
			helpers.assert_eq(desk.args["bindings.resume_after_pause"][1], true)
			helpers.assert_true(rawequal(desk.args["keyboard.resume_after_pause"][1], candidate))
			helpers.assert_true(rawequal(desk.args["keyboard.resume_after_pause"][2], claims))
		end)
	end)

	helpers.it("starts the children that cannot resume", function()
		Desk.with_facade({ without = { "bindings.resume_after_pause", "keyboard.resume_after_pause",
			"bindings.pause", "keyboard.pause" } }, function(facade, desk)
			helpers.assert_eq(facade.resume_bindings("script"), true)
			helpers.assert_eq(Desk.take(desk), "actions.resume_after_cleanup,bindings.start,keyboard.start")
			desk.answers["keyboard.start"] = false
			helpers.assert_eq(facade.resume_bindings("script"), false)
			helpers.assert_eq(Desk.take(desk), "actions.resume_after_cleanup,bindings.start,keyboard.start,"
				.. "keyboard.stop,bindings.stop,actions.force_cleanup")
		end)
	end)

	helpers.it("parks again while another claim holds, and reports the settlement", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			facade.pause_bindings("other")
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings("other"), true)
			helpers.assert_eq(Desk.take(desk), PARK)
			desk.answers["keyboard.pause"] = false
			helpers.assert_eq(facade.resume_bindings("other"), false)
		end)
	end)

	helpers.it("stops, under another claim, the children that cannot pause", function()
		Desk.with_facade({ without = { "bindings.pause", "keyboard.pause" } }, function(facade, desk)
			facade.pause_bindings("script")
			Desk.take(desk)
			facade.resume_bindings("other")
			helpers.assert_eq(Desk.take(desk), "actions.force_cleanup,bindings.stop,keyboard.stop")
		end)
	end)

end)

helpers.describe("Shortcuts facade: resuming under another claim", function()
	helpers.it("refuses the Shortcuts switch behind a pause and keeps its claim for the resume", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("feature_toggle")
			facade.pause_bindings("script")
			helpers.assert_eq(facade.resume_bindings("feature_toggle"), false)
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings("script"), true)
			helpers.assert_eq(Desk.take(desk), PARK, "the switch still claims the layer")
		end)
	end)

	helpers.it("keeps the claim it owned when the resume is refused", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			desk.answers["keyboard.resume_after_pause"] = false
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings("script"), false)
			helpers.assert_eq(Desk.take(desk), RESUME .. "," .. UNDO)
			helpers.assert_eq(facade.start(), false, "the claim is back")
		end)
	end)

	helpers.it("invents no claim when a resume nobody paused is refused", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.answers["keyboard.resume_after_pause"] = false
			helpers.assert_eq(facade.resume_bindings("script"), false)
			helpers.assert_eq(facade.start(), true)
		end)
	end)
end)

helpers.describe("Shortcuts facade: the switch turned during a script pause", function()
	helpers.it("refuses a posture that is not a boolean, or with no pause, and says why", function()
		Desk.with_facade(nil, function(facade, desk)
			helpers.assert_eq(facade.set_feature_intent_under_pause("on"), false)
			helpers.assert_true(Desk.logged(desk, "the posture must be a boolean"))
			helpers.assert_eq(facade.set_feature_intent_under_pause(true), false)
			helpers.assert_true(Desk.logged(desk, "no pause fences the layer"))
			facade.pause_bindings("feature_toggle")
			Desk.take(desk)
			helpers.assert_eq(facade.set_feature_intent_under_pause(true), false,
				"the switch's own claim is no pause")
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("starts the layer at the resume when it was switched on during the pause", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("feature_toggle")
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.set_feature_intent_under_pause(true), true)
			helpers.assert_eq(Desk.take(desk), "sequences.set_feature", "nothing binds under the pause")
			helpers.assert_eq(facade.resume_bindings_after_pause("script"), true)
			helpers.assert_eq(Desk.take(desk), RESUME)
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings_after_pause("script"), true)
			helpers.assert_eq(Desk.take(desk), "", "the intent is used once")
		end)
	end)

	helpers.it("leaves the layer off when it was switched off again during the pause", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			facade.set_feature_intent_under_pause(true)
			Desk.take(desk)
			helpers.assert_eq(facade.set_feature_intent_under_pause(false), true)
			helpers.assert_eq(Desk.take(desk), "sequences.set_feature," .. PARK)
			helpers.assert_eq(facade.resume_bindings_after_pause("script"), true)
			helpers.assert_eq(Desk.take(desk), "")
			helpers.assert_eq(facade.start(), false, "the switch's claim stays")
		end)
	end)

	helpers.it("leaves the layer off when the switch's claim came back since", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			facade.set_feature_intent_under_pause(true)
			facade.pause_bindings("feature_toggle")
			Desk.take(desk)
			helpers.assert_eq(facade.resume_bindings_after_pause("script"), true)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)
end)

return true
