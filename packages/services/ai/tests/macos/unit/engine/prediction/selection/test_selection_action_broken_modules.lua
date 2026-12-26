--- tests/unit/ai/engine/prediction/selection/test_selection_action_broken_modules.lua

--- ==============================================================================
--- MODULE: Selection Actions over Broken Modules (macOS)
--- DESCRIPTION:
--- A module file that returns nothing leaves `true` behind. The tone step and
--- the translation then say in the log which collaborator is broken, under
--- their own module tag, instead of raising in the shortcut callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local Tone = require("ai.engine.prediction.tone")
local ToneFixture = require("tests.support.ai.agt_tone_fixture")
local Translations = require("tests.support.ai.agt_translation_fixture")

local ENGINE = "ai.engine.prediction.engine"
local TOOLTIP = "core.ui.ui.tooltip"

local ACTIONS = {
	{ name = "tone step", tag = "llm.tone_rewrite", with = ToneFixture.with, logged = ToneFixture.logged,
		start = function(Rewrite) return Rewrite.step(Tone.MORE_FAMILIAR, false) end,
		notice = function(world)
			for _, text in ipairs({ "salut", "yo" }) do
				world.tone.step(Tone.MORE_FAMILIAR, false)
				world.reads[#world.reads].on_selection(text)
				if text == "salut" then
					world.requests[1].on_raw("REWRITE: yo")
					world.replaces[1].on_checked(true)
				end
			end
		end },
	{ name = "translation", tag = "llm.selection_translation", with = Translations.with,
		logged = Translations.logged,
		start = function(Translation) return Translation.run("en") end,
		notice = function(world)
			world.translation.run("en")
			world.reads[1].on_empty()
		end },
}

for _, action in ipairs(ACTIONS) do
	helpers.describe("a " .. action.name .. " over a module that returned nothing", function()
		helpers.it("refuses to start and names the module", function()
			action.with(function(module, world)
				package.loaded[ENGINE] = true
				helpers.assert_eq(action.start(module), false)
				helpers.assert_eq(action.logged(world, "error", ENGINE).tag, action.tag)
			end)
		end)

		helpers.it("logs the notice it could not show", function()
			action.with(function(_, world)
				package.loaded[TOOLTIP] = true
				action.notice(world)
				helpers.assert_eq(action.logged(world, "warn", "was not shown").tag, action.tag)
			end)
		end)
	end)
end

helpers.describe("a translation of nothing", function()
	helpers.it("says in the log whether the copy was empty or blank", function()
		for reason, deliver in pairs({
			["nothing is selected"] = function(read) read.on_empty() end,
			["the selection holds no text"] = function(read) read.on_selection("  ") end,
		}) do
			Translations.with(function(Translation, world)
				Translation.run("en")
				deliver(world.reads[1])
				Translations.logged(world, "info", reason)
			end)
		end
	end)

	helpers.it("says which stage of a superseded translation was dropped", function()
		Translations.with(function(_, world)
			Translations.selected(world)
			Translations.selected(world)
			world.requests[1].on_raw("TRANSLATION: hello")
			world.requests[1].on_fail("timeout")
			local dropped = 0
			for _, line in ipairs(world.logs) do
				if line.text:find("Translation answer dropped", 1, true) then dropped = dropped + 1 end
			end
			helpers.assert_eq(dropped, 2)
		end)
	end)
end)
