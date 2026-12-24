--- tests/unit/ai/engine/prediction/requests/test_engine_live_prompt.lua

--- ==============================================================================
--- MODULE: Live Mode Transitions
--- DESCRIPTION:
--- Turning live mode on and off: what refuses it, what it stores, the notice the
--- user reads and the predictions of the previous mode it clears. The request
--- pipeline of live mode itself is covered end to end elsewhere.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local eq = helpers.assert_eq

local PROFILES = {
	basic = { id = "basic", label = "Basic", system_single = "Continue." },
	counted = { id = "counted", label = "{n} answer{s}", system_single = "Continue." },
	unnamed = { id = "unnamed", system_single = "Continue." },
}
local OPTIONS = { profiles = PROFILES, active_profile = PROFILES.basic }
local ON, OFF = "llm.live.on", "llm.live.off"
local UNKNOWN = "llm.prompt_prediction.unknown_prompt"

--- Makes the locale's "on" notice name its prompt, as the real one does.
local function named_notice()
	local i18n = package.loaded["core.i18n.engine.i18n"]
	local format = i18n.format
	i18n.format = function(key, ...) return format(key == ON and "on: {1}" or key, ...) end
end

--- Shows one answer, a visible prediction of the previous mode.
--- @param world table
local function show_prediction(world)
	local session = world.engine.open_answer_surface("Answers")
	eq(world.engine.show_answers(session, { "one" }, 1), true)
	world.calls, world.logs = {}, {}
end

helpers.describe("live mode on", function()
	World.it("stores the binding's prompt and announces it with the count it runs", OPTIONS, function(world)
		named_notice()
		eq(world.engine.start_live_prompt("counted|2"), true)
		eq(world.engine.get_live_prompt(), { profile_id = "counted", num_predictions = 2 })
		local shown = world.calls_of("tooltip.show")
		eq(#shown, 1)
		eq({ table.unpack(shown[1], 1, 3) }, { "on: 2 answers", true, true })
		eq(world.logged("info", "Live mode on with 'counted' (2 prediction(s), debounce 80ms)."), 1)
	end)

	World.it("follows the menu's count when the binding has none", OPTIONS, function(world)
		named_notice()
		world.engine.set_llm_num_predictions(4)
		eq(world.engine.start_live_prompt("counted"), true)
		eq(world.engine.get_live_prompt(), { profile_id = "counted" })
		eq(world.notices(), { "on: 4 answers" })
	end)

	World.it("reports the shared debounce in whole milliseconds", {
		profiles = PROFILES, live_debounce_ms = 2345,
	}, function(world)
		eq(world.engine.start_live_prompt("basic|1"), true)
		eq(world.logged("info", "(1 prediction(s), debounce 2345ms)."), 1)
	end)

	World.it("names an unlabelled prompt by its id", OPTIONS, function(world)
		named_notice()
		world.engine.start_live_prompt("unnamed")
		eq(world.notices(), { "on: unnamed" })
	end)

	World.it("keeps the translation language of the binding", OPTIONS, function(world)
		named_notice()
		eq(world.engine.start_live_prompt("translate|1|Esperanto"), true)
		eq(world.engine.get_live_prompt(),
			{ profile_id = "translate", num_predictions = 1, translation_target = "Esperanto" })
		eq(world.notices(), { "on: Esperanto" })
	end)

	World.it("announces the interface language for a binding that follows it", OPTIONS, function(world)
		named_notice()
		local translation = require("ai.engine.prediction.selection_translation")
		eq(world.engine.start_live_prompt("translate|1|" .. translation.config().ui_value), true)
		eq(world.notices(), { "on: " .. translation.locale_names().locales.fr.name })
	end)

	World.it("starts before anything is typed", { profiles = PROFILES, buffer = "" }, function(world)
		eq(world.engine.start_live_prompt("basic"), true)
	end)
end)

helpers.describe("live mode transition effects", function()
	World.it("clears the predictions of the previous mode", OPTIONS, function(world)
		show_prediction(world)
		eq(world.engine.start_live_prompt("basic"), true)
		eq(world.engine.is_visible(), false)
		eq(world.count("tooltip.hide_forced_silent"), 1)
	end)

	World.it("stays off when those predictions cannot be cleared", OPTIONS, function(world)
		show_prediction(world)
		world.core.cancel_streaming = function() return false end
		eq(world.engine.start_live_prompt("basic"), false)
		eq(world.engine.get_live_prompt(), nil)
		eq(world.logged("error", "Live mode not started"), 1)
		eq(#world.notices(), 0)
	end)

	World.it("gives out a copy of its prompt", OPTIONS, function(world)
		world.engine.start_live_prompt("basic")
		world.engine.get_live_prompt().profile_id = "changed"
		eq(world.engine.get_live_prompt().profile_id, "basic")
	end)

	for label, show in pairs({
		["was refused"] = function() return false end,
		["raised"] = function() error("canvas lost") end,
	}) do
		World.it("stays on and warns when its notice " .. label, OPTIONS, function(world)
			world.tooltip.show = show
			eq(world.engine.start_live_prompt("basic"), true)
			eq(world.logged("warn", "Live mode notice was not shown"), 1)
		end)
	end

	World.it("does not warn about a shown notice", OPTIONS, function(world)
		world.engine.start_live_prompt("basic")
		world.engine.stop_live_prompt("test", false)
		eq(world.level_count("warn"), 0)
	end)
end)

helpers.describe("live mode refusals", function()
	--- Asserts one refusal that left live mode off.
	--- @param world table
	--- @param value any
	--- @param notices table
	local function assert_refused(world, value, notices)
		eq(world.engine.start_live_prompt(value), false)
		eq(world.engine.get_live_prompt(), nil)
		eq(world.notices(), notices)
	end

	World.it("refuses an invalid binding before asking whether the AI can answer",
		{ profiles = PROFILES, defaults = { llm_enabled = false } }, function(world)
			assert_refused(world, "basic|0", { UNKNOWN })
			eq(world.logged("warn", "invalid prompt parameter 'basic|0'"), 1)
		end)

	World.it("refuses with the shared notice while the AI cannot answer", OPTIONS, function(world)
		world.core.is_backend_ready = function() return false end
		assert_refused(world, "basic", { "llm.manual_prediction.backend_not_ready" })
		eq(world.logged("info", "Live mode refused (backend_not_ready)."), 1)
	end)

	World.it("refuses a deleted prompt", OPTIONS, function(world)
		assert_refused(world, "deleted", { UNKNOWN })
		eq(world.logged("warn", "the prompt 'deleted' no longer exists"), 1)
	end)

	World.it("names the refusal whose notice was not shown", OPTIONS, function(world)
		world.tooltip.show = function() return false end
		for index, value in ipairs({ "basic|0", "deleted" }) do
			eq(world.engine.start_live_prompt(value), false)
			eq(world.logged("warn", "'unknown_prompt' was not shown"), index)
		end
	end)

	World.it("reports a raising lookup without a notice", OPTIONS, function(world)
		world.core.find_profile = function() error("profiles unreadable") end
		assert_refused(world, "basic", {})
		eq(world.logged("error", "Live prompt lookup raised"), 1)
	end)

	World.it("keeps the running prompt when its replacement is refused", OPTIONS, function(world)
		world.engine.start_live_prompt("basic")
		eq(world.engine.start_live_prompt("deleted"), false)
		eq(world.engine.get_live_prompt().profile_id, "basic")
	end)

	World.it("refuses before the engine is initialised", { profiles = PROFILES, skip_init = true }, function(world)
		assert_refused(world, "basic", {})
		eq(world.logged("error", "'start_live_prompt' called before M.init()"), 1)
	end)
end)

helpers.describe("live mode off", function()
	World.it("announces it and clears the live tooltip", OPTIONS, function(world)
		world.engine.start_live_prompt("basic")
		show_prediction(world)
		eq(world.engine.stop_live_prompt("user", false), true)
		eq(world.engine.get_live_prompt(), nil)
		eq(world.engine.is_visible(), false)
		local shown = world.calls_of("tooltip.show")
		eq(#shown, 1)
		eq({ table.unpack(shown[1], 1, 3) }, { OFF, true, true })
		eq(world.logged("info", "Live mode off (user; prompt was 'basic')."), 1)
		eq(world.level_count("error"), 0)
	end)

	World.it("announces itself unless the caller asks for silence", OPTIONS, function(world)
		world.engine.start_live_prompt("basic")
		world.calls = {}
		eq(world.engine.stop_live_prompt("user"), true)
		eq(world.notices(), { OFF })
	end)

	World.it("stops silently and leaves the pipeline to its caller", OPTIONS, function(world)
		world.engine.start_live_prompt("basic")
		show_prediction(world)
		eq(world.engine.stop_live_prompt("pause", true), true)
		eq(world.engine.get_live_prompt(), nil)
		eq(#world.calls, 0)
		eq(world.engine.is_visible(), true)
	end)

	World.it("still turns off when the live tooltip cannot be cleared", OPTIONS, function(world)
		world.engine.start_live_prompt("basic")
		world.calls = {}
		world.core.cancel_streaming = function() return false end
		eq(world.engine.stop_live_prompt("user", false), true)
		eq(world.logged("error", "its visible predictions could not be cleared"), 1)
		eq(world.notices(), { OFF })
	end)

	World.it("answers false when it was off", OPTIONS, function(world)
		eq(world.engine.stop_live_prompt("user", false), false)
		eq(#world.calls, 0)
	end)
end)

helpers.describe("live mode toggle", function()
	World.it("turns on, then off whatever the second binding names", OPTIONS, function(world)
		eq(world.engine.toggle_live_prompt("basic|2"), true)
		eq(world.engine.get_live_prompt().num_predictions, 2)
		world.calls = {}
		eq(world.engine.toggle_live_prompt("counted"), true)
		eq(world.engine.get_live_prompt(), nil)
		eq(world.notices(), { OFF })
		eq(world.logged("info", "Live mode off (toggled off;"), 1)
	end)

	World.it("reports the refusal of a binding that cannot start", OPTIONS, function(world)
		eq(world.engine.toggle_live_prompt("deleted"), false)
		eq(world.engine.get_live_prompt(), nil)
	end)
end)
