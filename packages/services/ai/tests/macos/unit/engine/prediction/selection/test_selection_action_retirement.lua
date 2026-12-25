--- tests/unit/ai/engine/prediction/selection/test_selection_action_retirement.lua

--- ==============================================================================
--- MODULE: Retired Selection Actions (macOS)
--- DESCRIPTION:
--- A tone step and a translation read the selection, ask the model and paste
--- much later. Whatever happened in between, only the newest action may go on:
--- one the user retired, or one overtaken while it was starting, stays silent.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Tone = require("ai.engine.prediction.tone")
local ToneFixture = require("tests.support.ai.agt_tone_fixture")
local Translations = require("tests.support.ai.agt_translation_fixture")

--- Overtakes an action while it is starting.
--- @param world table Port world.
--- @param start function Starts one action.
--- @param port table Table holding the function the start goes through.
--- @param name string That function.
--- @param refusal any What the overtaken start receives.
local function overtake(world, start, port, name, refusal)
	local original = port[name]
	port[name] = function(...)
		port[name] = original
		world.nested = start()
		return refusal
	end
	return start()
end

helpers.describe("retired tone steps", function()
	helpers.it("stay retired once the next step starts", function()
		ToneFixture.with(function(Rewrite, world)
			Rewrite.step(Tone.MORE_FORMAL, false)
			Rewrite.reset()
			Rewrite.step(Tone.MORE_FORMAL, false)
			world.reads[1].on_selection("merci")
			helpers.assert_eq(#world.requests, 0)
			world.reads[2].on_selection("merci")
			helpers.assert_eq(#world.requests, 1)
		end)
	end)

	helpers.it("ask nothing and report no failure once another request took over", function()
		ToneFixture.with(function(Rewrite, world)
			Rewrite.step(Tone.MORE_FORMAL, false)
			world.revision = 5
			world.reads[1].on_selection("merci")
			helpers.assert_eq(#world.requests, 0)
			ToneFixture.logged(world, "info", "Tone step dropped")
			world.revision = 4
			world.reads[1].on_selection("merci")
			world.revision = 5
			world.requests[1].on_fail()
			helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
		end)
	end)

	helpers.it("are forgotten with the memory of the last rewrite", function()
		ToneFixture.with(function(Rewrite, world)
			Rewrite.step(Tone.MORE_FORMAL, false)
			world.reads[1].on_selection("merci")
			world.requests[1].on_raw("REWRITE: Merci bien.")
			world.replaces[1].on_checked(true)
			helpers.assert_eq(Rewrite.get_memory().output, "Merci bien.")
			Rewrite.reset()
			helpers.assert_nil(Rewrite.get_memory())
		end)
	end)

	helpers.it("leave the step that overtook them while they started", function()
		for _, refuse in ipairs({
			function(world, step)
				return overtake(world, step, package.loaded["hotstrings.engine.expander.utils"],
					"capture_text_destination", nil)
			end,
			function(world, step) return overtake(world, step, world.text, "read_copied_selection", false) end,
		}) do
			ToneFixture.with(function(Rewrite, world)
				helpers.assert_eq(refuse(world, function() return Rewrite.step(Tone.MORE_FORMAL, false) end), false)
				helpers.assert_eq(world.nested, true)
				helpers.assert_eq(world.reads[1].check.current(), true)
			end)
		end
	end)
end)

helpers.describe("retired translations", function()
	helpers.it("stay retired once the AI is switched off and the next one starts", function()
		Translations.with(function(Translation, world)
			Translation.run("en")
			world.off = true
			world.listeners.selection_translation()
			Translation.run("en")
			world.reads[1].on_selection("bonjour")
			helpers.assert_eq(#world.requests, 0)
			world.reads[2].on_selection("bonjour")
			helpers.assert_eq(#world.requests, 1)
		end)
	end)

	helpers.it("open no answer surface once another request took over", function()
		Translations.with(function(Translation, world)
			local opened = 0
			world.on_open = function() opened = opened + 1 end
			Translation.run("en")
			world.revision = 5
			world.reads[1].on_selection("bonjour")
			helpers.assert_eq({ opened, #world.closed }, { 0, 0 })
		end)
	end)

	helpers.it("leave the translation that overtook them while they started", function()
		for _, refuse in ipairs({
			function(world, run)
				return overtake(world, run, package.loaded["hotstrings.engine.expander.utils"],
					"capture_text_destination", nil)
			end,
			function(world, run) return overtake(world, run, world.text, "read_copied_selection", false) end,
		}) do
			Translations.with(function(Translation, world)
				helpers.assert_eq(refuse(world, function() return Translation.run("en") end), false)
				helpers.assert_eq(world.nested, true)
				helpers.assert_eq(world.reads[1].check.current(), true)
			end)
		end
	end)
end)
