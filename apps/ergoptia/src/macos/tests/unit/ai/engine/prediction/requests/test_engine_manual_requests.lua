--- tests/unit/ai/engine/prediction/requests/test_engine_manual_requests.lua

--- ==============================================================================
--- MODULE: Manual And Prompt Request Admission
--- DESCRIPTION:
--- What the llm_generate_prediction and llm_prompt_prediction actions send, and
--- what every refusal answers: the reason's own notice, nothing at the backend.
--- Both share one admission, so each refusal is checked through both.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local eq = helpers.assert_eq

local CONTINUE = { id = "continue", label = "Continue", system_single = "Continue the text." }
local REWRITE = { id = "polish", label = "Polish", system_single = "Answer with REWRITE: and the sentence." }
local MANUAL = "llm.manual_prediction."
local UNKNOWN = "llm.prompt_prediction.unknown_prompt"

--- World options with one continuation and one rewrite profile.
--- @param extra table|nil
--- @return table
local function options(extra)
	local result = { profiles = { continue = CONTINUE, polish = REWRITE }, active_profile = CONTINUE }
	for key, value in pairs(extra or {}) do result[key] = value end
	return result
end

local REQUESTS = {
	manual = function(world) return world.engine.request_manual_prediction() end,
	prompt = function(world) return world.engine.request_prompt_prediction("continue|2") end,
}

--- Asserts both requests are refused with one notice and nothing dispatched.
--- @param world table
--- @param reason string Reason of the shared table.
local function assert_refused(world, reason)
	for _, name in ipairs({ "manual", "prompt" }) do
		world.calls = {}
		eq(REQUESTS[name](world), false, name .. " must report that nothing started")
		local shown = world.calls_of("tooltip.show")
		eq(#shown, 1, name .. " shows one notice")
		eq(shown[1][1], MANUAL .. reason, name .. " names the reason")
		eq(shown[1][2], true, "the notice is an AI notice")
		eq(shown[1][3], true, "the notice is shown whatever the previews' switch says")
		eq(world.count("core.fetch_llm_prediction"), 0, name .. " reaches no backend")
	end
	eq(world.logged("info", "Manual prediction refused (" .. reason .. ")."), 1)
	eq(world.logged("info", "Prompt prediction refused (" .. reason .. ")."), 1)
end

--- Asserts both requests are sent without a notice.
--- @param world table
local function assert_sent(world)
	for _, name in ipairs({ "manual", "prompt" }) do
		world.calls = {}
		eq(REQUESTS[name](world), true, name .. " starts")
		eq(world.count("core.fetch_llm_prediction"), 1, name .. " reaches the backend once")
		eq(#world.notices(), 0, name .. " needs no notice")
	end
end

helpers.describe("manual request admission", function()
	World.it("refuses while the script is paused, before any other reason", options({ buffer = "" }), function(world)
		package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
		world.engine.set_preview_ai_enabled(false)
		assert_refused(world, "paused")
	end)

	World.it("runs when the script control reports no pause", options(), function(world)
		package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return false end }
		assert_sent(world)
	end)

	World.it("runs when the script control has no pause probe", options(), function(world)
		package.loaded["shortcuts.engine.script_control"] = {}
		assert_sent(world)
	end)

	World.it("reports the hidden preview before the unready backend and the empty text", options({ buffer = "" }),
		function(world)
			world.core.is_backend_ready = function() return false end
			world.engine.set_preview_ai_enabled(false)
			assert_refused(world, "disabled")
		end)

	World.it("reports the switched off AI", options({ defaults = { llm_enabled = false } }), function(world)
		assert_refused(world, "disabled")
	end)

	World.it("reports the unready backend before the empty text", options({ buffer = "" }), function(world)
		world.core.is_backend_ready = function() return false end
		assert_refused(world, "backend_not_ready")
	end)

	for label, model in pairs({
		["raises"] = function() error("no model store") end,
		["answers no text"] = function() return 42 end,
		["answers an empty name"] = function() return "" end,
	}) do
		World.it("treats a model lookup that " .. label .. " as an unready backend", options(), function(world)
			world.core.get_current_model = model
			assert_refused(world, "backend_not_ready")
		end)
	end

	World.it("needs no readiness probe from the core", options(), function(world)
		world.core.is_backend_ready = nil
		assert_sent(world)
	end)

	World.it("completes the AI's own typed buffer when the bridge keeps one", options(), function(world)
		world.state.llm_buffer = "the private buffer"
		assert_sent(world)
		eq(world.calls_of("core.fetch_llm_prediction")[1][1], "the private buffer")
		world.state.llm_buffer = ""
		assert_refused(world, "empty_context")
	end)

	World.it("refuses an absent buffer as nothing typed", options(), function(world)
		world.state.buffer = nil
		assert_refused(world, "empty_context")
	end)
end)

helpers.describe("manual request refusal notices", function()
	for label, show in pairs({
		["was refused"] = function() return false end,
		["raised"] = function() error("canvas lost") end,
	}) do
		World.it("warns when the refusal notice " .. label, options({ buffer = "" }), function(world)
			world.tooltip.show = show
			eq(world.engine.request_manual_prediction(), false)
			eq(world.level_count("warn"), 1)
			eq(world.logged("warn", "'empty_context' was not shown"), 1)
		end)
	end

	World.it("does not warn about a notice that was shown", options({ buffer = "" }), function(world)
		eq(world.engine.request_manual_prediction(), false)
		eq(world.level_count("warn"), 0)
		eq(world.logged("info", "Manual prediction refused (empty_context)."), 1)
	end)

	World.it("refuses every request before the engine is initialised", options({ skip_init = true }), function(world)
		eq(REQUESTS.manual(world), false)
		eq(REQUESTS.prompt(world), false)
		eq(world.logged("error", "'request_manual_prediction' called before M.init()"), 1)
		eq(world.logged("error", "'request_prompt_prediction' called before M.init()"), 1)
		eq(#world.calls, 0, "nothing is shown or sent")
	end)
end)

helpers.describe("manual request dispatch", function()
	World.it("forces the active profile past the unchanged-text guard", options(), function(world)
		eq(world.engine.request_manual_prediction(), true)
		eq(world.engine.request_manual_prediction(), true)
		local sent = world.calls_of("core.fetch_llm_prediction")
		eq(#sent, 2, "the same text is asked again")
		eq(sent[1][10], true, "the backend sees an explicit request")
		eq(sent[1][13], nil, "the active profile needs no override")
		eq(world.logged("info", "Manual prediction requested (11 context byte(s))."), 2)
	end)

	World.it("reports a raising active profile lookup without a notice", options(), function(world)
		world.core.get_active_profile = function() error("profiles unreadable") end
		eq(world.engine.request_manual_prediction(), false)
		eq(world.logged("error", "Active profile lookup raised"), 1)
		eq(world.count("tooltip.show"), 0)
		eq(world.count("core.fetch_llm_prediction"), 0)
	end)
end)

helpers.describe("rewrite request admission", function()
	--- Asserts both paths refuse the buffer as nothing to rewrite.
	--- @param world table
	local function assert_no_sentence(world)
		for _, run in ipairs({
			function() return world.engine.request_manual_prediction() end,
			function() return world.engine.request_prompt_prediction("polish") end,
		}) do
			world.calls = {}
			eq(run(), false)
			eq(world.notices(), { MANUAL .. "empty_context" })
			eq(world.count("core.fetch_llm_prediction"), 0)
		end
	end

	World.it("refuses a rewrite when only spacing was typed", options({ active_profile = REWRITE, buffer = "  \n " }),
		function(world)
			assert_no_sentence(world)
			eq(world.level_count("error"), 0, "an empty sentence is no failure")
			eq(world.logged("info", "Prompt prediction refused (empty_context)."), 1)
		end)

	World.it("refuses a rewrite of unreadable text and reports it",
		options({ active_profile = REWRITE, buffer = "caf\xC3" }), function(world)
			assert_no_sentence(world)
			eq(world.logged("error", "The typed context has no readable sentence"), 2)
		end)

	World.it("sends a rewrite of the current sentence", options({ active_profile = REWRITE, buffer = "Done. ok pr jd" }),
		function(world)
			eq(world.engine.request_manual_prediction(), true)
			eq(world.engine.request_prompt_prediction("polish"), true)
			local sent = world.calls_of("core.fetch_llm_prediction")
			eq(#sent, 2)
			eq(sent[1][2], "ok pr jd")
			eq(sent[2][2], "ok pr jd")
		end)

	World.it("continues spacing with a continuation profile", options({ buffer = "  " }), function(world)
		eq(world.engine.request_manual_prediction(), true, "only a rewrite needs a sentence")
	end)
end)

helpers.describe("prompt request dispatch", function()
	World.it("runs the named profile with the binding's count for that request only", options(), function(world)
		eq(world.engine.request_prompt_prediction("polish|2"), true)
		local sent = world.calls_of("core.fetch_llm_prediction")
		eq(#sent, 1)
		eq(sent[1][6], 2)
		eq(sent[1][10], true)
		helpers.assert_true(rawequal(sent[1][13], REWRITE), "the profile runs as an override")
		eq(world.logged("info", "requested with 'polish' (2 prediction(s), 11 context byte(s))."), 1)
		eq(select(2, world.engine.get_llm_runtime_setting("llm_num_predictions")), 3, "the menu's count is untouched")
	end)

	World.it("uses the menu's count when the binding has none", options(), function(world)
		eq(world.engine.request_prompt_prediction("continue"), true)
		eq(world.calls_of("core.fetch_llm_prediction")[1][6], 3)
	end)

	for label, value in pairs({ ["an invalid count"] = "continue|0", ["no text"] = false }) do
		World.it("refuses " .. label .. " as an unknown prompt, before the other reasons", options({ buffer = "" }),
			function(world)
				eq(world.engine.request_prompt_prediction(value), false)
				eq(world.notices(), { UNKNOWN })
				eq(world.level_count("warn"), 1)
				eq(world.count("core.fetch_llm_prediction"), 0)
			end)
	end

	World.it("refuses a deleted profile without running another", options(), function(world)
		eq(world.engine.request_prompt_prediction("deleted"), false)
		eq(world.notices(), { UNKNOWN })
		eq(world.logged("warn", "the prompt 'deleted' no longer exists"), 1)
		eq(world.count("core.fetch_llm_prediction"), 0)
	end)

	World.it("names the refusal whose notice was not shown", options(), function(world)
		world.tooltip.show = function() return false end
		for index, value in ipairs({ "continue|0", "deleted" }) do
			eq(world.engine.request_prompt_prediction(value), false)
			eq(world.logged("warn", "'unknown_prompt' was not shown"), index)
		end
	end)

	World.it("reports a raising profile lookup without a notice", options(), function(world)
		world.core.find_profile = function() error("profiles unreadable") end
		eq(world.engine.request_prompt_prediction("continue"), false)
		eq(world.logged("error", "Prompt profile lookup raised"), 1)
		eq(world.count("tooltip.show"), 0)
		eq(world.count("core.fetch_llm_prediction"), 0)
	end)

	World.it("builds the translation profile of the binding's language", options(), function(world)
		eq(world.engine.request_prompt_prediction("translate|2|Esperanto"), true)
		local profile = world.calls_of("core.fetch_llm_prediction")[1][13]
		eq(profile.id, "translate")
		eq(profile.label, "Esperanto")
		helpers.assert_true(profile.system_single:find("Esperanto", 1, true) ~= nil, "the prompt names the language")
	end)

	World.it("follows the interface language when the binding says so", options(), function(world)
		local translation = require("ai.engine.prediction.selection_translation")
		local names = translation.locale_names().locales
		eq(world.engine.request_prompt_prediction("translate|1|" .. translation.config().ui_value), true)
		eq(world.calls_of("core.fetch_llm_prediction")[1][13].label, names.fr.name)
	end)
end)
