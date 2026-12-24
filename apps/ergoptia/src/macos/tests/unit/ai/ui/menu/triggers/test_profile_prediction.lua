--- tests/unit/ai/ui/menu/triggers/test_profile_prediction.lua

--- ==============================================================================
--- MODULE: Profile Prediction Trigger
--- DESCRIPTION:
--- States the exact order of a one-shot prediction under another profile, the label
--- its notification carries, and which obligation the next press inherits when a
--- profile write is refused. The refusal matrix lives with the profile owner gate.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")
local with_orchestrator, only = Ports.with_orchestrator, Ports.only

helpers.describe("profile prediction trigger", function()
	helpers.it("swaps the profile, predicts and restores the previous one", function()
		with_orchestrator({state = {llm_active_profile = "advanced"}}, function(fixture)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), true)
			helpers.assert_eq(fixture.calls(), {
				"reset", "profile basic", "predict true Basic", "profile advanced",
			})
			helpers.assert_eq(fixture.logs(), {
				"debug: Triggering prediction with profile 'basic'",
				"debug: Active predictions cancelled before profile trigger.",
				"debug: Changing profile: advanced -> basic",
				"debug: Profile restored: advanced",
			})
		end)
	end)

	helpers.it("restores the basic profile when none was active", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), true)
			helpers.assert_eq(fixture.calls()[4], "profile basic")
		end)
	end)

	helpers.it("labels the prediction with the first matching profile's name", function()
		with_orchestrator({state = {llm_user_profiles = {
			true, {}, {id = "bare"},
			{id = "mine", label = "Mine"}, {id = "mine", label = "Second mine"},
			{id = "advanced", label = "User advanced"},
		}}}, function(fixture)
			for id, label in pairs({
				advanced = "Advanced", shared = "Built-in shared", mine = "Mine",
				bare = "bare", unlabelled = "unlabelled", stranger = "stranger",
			}) do
				helpers.assert_eq(fixture.owner.trigger_prediction_with_profile(id), true)
				helpers.assert_eq(fixture.calls()[3], "predict true " .. label)
			end
		end)
	end)

	helpers.it("falls back to the profile id without any profile list", function()
		with_orchestrator({state = {llm_user_profiles = 7}}, function(fixture)
			package.loaded["ai.engine"].BUILTIN_PROFILES = nil
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), true)
			helpers.assert_eq(fixture.calls()[3], "predict true advanced")
		end)
	end)

	helpers.it("refuses a missing profile id without touching a port", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile(""), false)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile(7), false)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.logs(), {
				"warn: trigger_prediction_with_profile: invalid profile_id: ",
				"warn: trigger_prediction_with_profile: invalid profile_id: 7",
			})
		end)
	end)

	helpers.it("refuses to swap the profile when no prediction can follow", function()
		for _, options in ipairs({{keymap = {}}, {omit = {"keymap"}}}) do
			with_orchestrator(options, function(fixture)
				helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), false)
				helpers.assert_eq(fixture.calls(), {})
				helpers.assert_eq(fixture.logs(), {
					"error: trigger_prediction_with_profile: keymap or trigger_prediction is unavailable.",
				})
			end)
		end
	end)
end)

helpers.describe("profile prediction trigger, part 2", function()
	helpers.it("predicts even when the reset is missing or raises", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("reset", "throw")
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), true)
			helpers.assert_eq(fixture.calls()[3], "predict true Basic")
		end)
		local predicted = 0
		with_orchestrator({keymap = {trigger_prediction = function() predicted = predicted + 1 end}}, function(fixture)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), true)
			helpers.assert_eq(predicted, 1)
			helpers.assert_eq(#fixture.logs(), 3, "no cancellation is claimed without a reset")
		end)
	end)

	helpers.it("admits one profile transaction at a time", function()
		with_orchestrator({}, function(fixture)
			local nested, snapshot, reset_snapshot = nil, "unread", "unread"
			fixture.plan("reset", function() reset_snapshot = fixture.owner.configuration_snapshot() end)
			fixture.plan("predict", function()
				nested = fixture.owner.trigger_prediction_with_profile("advanced")
				snapshot = fixture.owner.configuration_snapshot()
			end)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), true)
			helpers.assert_eq(nested, false)
			helpers.assert_nil(reset_snapshot)
			helpers.assert_nil(snapshot, "no configuration is captured under a transient profile")
			helpers.assert_eq(fixture.calls(), {"reset", "profile basic", "predict true Basic", "profile basic"})
			helpers.assert_eq(only(fixture.logs(), "warn"), {
				"warn: trigger_prediction_with_profile: a profile transaction is already active.",
			})
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), true)
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {}})
		end)
	end)

	helpers.it("rolls a refused activation back and forgets the debt", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("profile", false)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), false)
			helpers.assert_eq(fixture.calls(), {"reset", "profile advanced", "profile basic"})
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile activation did not commit for 'advanced': false.",
			})
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {}})
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), true)
			helpers.assert_eq(#fixture.calls(), 4, "a settled rollback leaves nothing to recover")
		end)
	end)

	helpers.it("recovers the owed profile before anything else", function()
		with_orchestrator({state = {llm_active_profile = "shared"}}, function(fixture)
			fixture.plan("profile", "nil", "throw", false)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), false)
			helpers.assert_nil(fixture.owner.configuration_snapshot(), "an owed profile blocks the snapshot")
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile activation did not commit for 'advanced': nil.",
				"error: Profile activation rollback did not commit for 'shared': profile exploded <traceback>",
			})
			fixture.calls()

			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), false)
			helpers.assert_eq(fixture.calls(), {"profile shared"})
			helpers.assert_eq(fixture.logs(), {"error: Profile recovery did not commit for 'shared': false."})

			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), true)
			helpers.assert_eq(fixture.calls(), {
				"profile shared", "reset", "profile basic", "predict true Basic", "profile shared",
			})
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), true)
			helpers.assert_eq(#fixture.calls(), 4)
		end)
	end)
end)

helpers.describe("profile prediction trigger, part 3", function()
	helpers.it("reports a raising prediction and an owed restoration separately", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("predict", "throw")
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), false)
			helpers.assert_eq(fixture.calls()[4], "profile basic")
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile prediction trigger raised: predict exploded <traceback>",
			})
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {}})

			fixture.plan("profile", true, false)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("advanced"), false)
			helpers.assert_eq(fixture.logs()[4], "error: Profile restoration did not commit for 'basic': false.")
			helpers.assert_nil(fixture.owner.configuration_snapshot())
		end)
	end)
end)
