--- tests/unit/ai/engine/prediction/settings/test_engine_load_defaults.lua

--- ==============================================================================
--- MODULE: What The Prediction Engine Starts With
--- DESCRIPTION:
--- The engine runs for a moment before the menu publishes the user's settings.
--- These cases pin what is in force during that window: the shared defaults, the
--- word limits already stored on this machine, the backend's current model, and a
--- refusal to load at all when the live-mode timing file cannot be used.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

helpers.describe("prediction engine: settings in force before the menu publishes any", function()
	helpers.it("takes every shared default", function()
		Runtime.with_engine({}, function(world)
			local engine, defaults = world.engine, world.defaults
			helpers.assert_eq(engine.get_llm_enabled(), true)
			for key, default_key in pairs({
				llm_temperature = "llm_temperature", llm_context_length = "llm_context_length",
				llm_num_predictions = "llm_num_predictions", llm_pred_indent = "llm_pred_indent",
				llm_val_modifiers = "llm_val_modifiers", llm_nav_modifiers = "llm_nav_modifiers",
				llm_show_info_bar = "llm_show_info_bar", llm_sequential_mode = "llm_sequential_mode",
				llm_debounce = "llm_debounce", llm_min_request_interval = "llm_min_request_interval",
				llm_auto_raise_temp = "llm_auto_raise_temp", llm_streaming = "llm_streaming",
				llm_streaming_multi = "llm_streaming_multi",
				llm_instant_on_word_end = "llm_instant_on_word_end",
				llm_inline_autotype = "llm_inline_autotype",
				llm_url_bar_filter_enabled = "llm_disable_url_bars",
				llm_secure_field_filter_enabled = "llm_disable_password_fields",
				llm_min_words = "llm_min_words", llm_max_words = "llm_max_words",
			}) do
				helpers.assert_eq(world.setting(key), defaults[default_key], key)
			end
		end)
	end)

	helpers.it("keeps every switch the shared defaults turn off, off", function()
		local off = {}
		local switches = {
			{ "llm_show_info_bar", "llm_show_info_bar" }, { "llm_sequential_mode", "llm_sequential_mode" },
			{ "llm_auto_raise_temp", "llm_auto_raise_temp" }, { "llm_streaming", "llm_streaming" },
			{ "llm_streaming_multi", "llm_streaming_multi" },
			{ "llm_instant_on_word_end", "llm_instant_on_word_end" },
			{ "llm_inline_autotype", "llm_inline_autotype" },
			{ "llm_disable_url_bars", "llm_url_bar_filter_enabled" },
			{ "llm_disable_password_fields", "llm_secure_field_filter_enabled" },
		}
		for _, switch in ipairs(switches) do off[switch[1]] = false end
		Runtime.with_engine({ defaults = off }, function(world)
			for _, switch in ipairs(switches) do
				helpers.assert_eq(world.setting(switch[2]), false, switch[2])
			end
		end)
	end)
end)

helpers.describe("prediction engine: the state it starts in", function()
	helpers.it("starts with the AI off when the shared default says so", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			helpers.assert_eq(world.engine.get_llm_enabled(), false)
		end)
	end)

	helpers.it("names the backend's current model until the menu names another", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.setting("llm_model"), "seed-model")
			helpers.assert_eq(world.setting("llm_display_model_name"), "seed-model")
			helpers.assert_nil(world.setting("llm_backend_name"))
			helpers.assert_eq(world.setting("llm_disabled_apps"), {})
			helpers.assert_eq(world.setting("llm_app_profile_overrides"), "")
		end)
	end)

	helpers.it("has nothing on screen, pending, live or selected", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.engine.is_visible(), false)
			helpers.assert_eq(world.engine.has_pending_work(), false)
			helpers.assert_eq(world.engine.is_chain_pending(), false)
			helpers.assert_eq(world.engine.get_predictions(), {})
			helpers.assert_nil(world.engine.get_live_prompt())
			helpers.assert_nil(world.engine.ai_activity())
		end)
	end)

	helpers.it("runs before any guard is installed, and owes no daemon restart", function()
		Runtime.with_engine({ guard = false }, function(world)
			world.show_answer("bonjour")
			helpers.assert_eq(world.engine.is_visible(), true)
			helpers.assert_eq(#world.starts, 0)
		end)
	end)

	helpers.it("waits for hotstrings as the manifest says until the menu chooses", function()
		Runtime.with_engine({}, function(world)
			local keys = require("settings._generated.keys")
			local entry = require("menu.engine.manifest_reader")
				.find_entry_by_path(keys.KEY.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP)
			helpers.assert_type(entry.default, "string")
			helpers.assert_eq(world.setting(keys.COMMAND.LLM_WHILE_HOTSTRING_TOOLTIP), entry.default)
		end)
	end)
end)

helpers.describe("prediction engine: the preview and the stored word limits", function()
	helpers.it("previews AI text until the user hides it", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_not_nil(world.engine.open_answer_surface("Fixture"))
			helpers.assert_eq(world.args["show loading"][2], true)
			helpers.assert_eq(world.engine.set_preview_ai_enabled(false), true)
			helpers.assert_not_nil(world.engine.open_answer_surface("Fixture"))
			helpers.assert_eq(world.args["show loading"][2], false)
		end)
	end)

	helpers.it("prefers the word limits stored on this machine, text or number", function()
		Runtime.with_engine({ before_load = function()
			local storage = require("core.fs.adapters.storage")
			helpers.assert_eq(storage.set("llm_min_words", "8"), true)
			helpers.assert_eq(storage.set("llm_max_words", 41), true)
		end }, function(world)
			helpers.assert_eq(world.setting("llm_min_words"), 8)
			helpers.assert_eq(world.setting("llm_max_words"), 41)
		end)
	end)

	helpers.it("falls back to the shared word limits when the stored ones are unreadable", function()
		Runtime.with_engine({ before_load = function()
			local storage = require("core.fs.adapters.storage")
			storage.set("llm_min_words", "few")
			storage.set("llm_max_words", "many")
		end }, function(world)
			helpers.assert_eq(world.setting("llm_min_words"), 3)
			helpers.assert_eq(world.setting("llm_max_words"), 17)
		end)
	end)
end)

--- Loads the engine with a chosen content of live.json.
--- @param content string|nil What the file reads as.
--- @return boolean loaded
--- @return string reason
--- @return string|nil path The file the engine asked for.
local function load_with(content)
	local asked
	local ok, reason = pcall(Runtime.with_engine, { before_load = function()
		local files = require("core.fs.adapters.file_system")
		package.loaded["core.fs.adapters.file_system"] = setmetatable({
			read = function(path) asked = path; return content end,
		}, { __index = files })
	end }, function() end)
	return ok, tostring(reason), asked
end

helpers.describe("prediction engine: the shared live-mode timing file", function()
	helpers.it("loads with a usable file", function()
		local ok, reason, asked = load_with('{"debounce_ms":80,"min_words":0}')
		helpers.assert_true(ok, reason)
		helpers.assert_contains(asked, "ai/data/live.json")
	end)

	helpers.it("sets the live typing delay, whatever the menu's delay is", function()
		Runtime.with_engine({}, function(world)
			world.core.find_profile = function(id) return { id = id, label = "Live" } end
			world.engine.set_llm_instant_on_word_end(false)
			helpers.assert_eq(world.engine.start_live_prompt("polish"), true)
			helpers.assert_eq(world.engine.start_timer_word_end(), true)
			local file = io.open(helpers.shared("ai/data/live.json"))
			local debounce_ms = tonumber(file:read("a"):match('"debounce_ms": (%d+)'))
			file:close()
			helpers.assert_eq(world.timers[#world.timers].delay, debounce_ms / 1000)
		end)
	end)

	helpers.it("announces live mode with its own two notices", function()
		Runtime.with_engine({}, function(world)
			local shown = {}
			world.tooltip.show = function(text) shown[#shown + 1] = text; return true end
			world.core.find_profile = function(id) return { id = id, label = "Live" } end
			world.engine.start_live_prompt("polish")
			world.engine.stop_live_prompt("test", false)
			helpers.assert_eq(shown, { "llm.live.on", "llm.live.off" })
		end)
	end)

	for _, case in ipairs({
		{ name = "is missing", content = nil, reason = "missing or not JSON" },
		{ name = "is not JSON", content = "{", reason = "missing or not JSON" },
		{ name = "has no debounce", content = '{"min_words":0}',
			reason = "debounce_ms is not a non-negative integer" },
	}) do
		helpers.it("refuses to load when the file " .. case.name .. ", naming it and the reason", function()
			local ok, reason, asked = load_with(case.content)
			helpers.assert_eq(ok, false, "made-up timings must never be used")
			helpers.assert_contains(reason, "prediction_engine: " .. asked .. " is unusable: ")
			helpers.assert_contains(reason, case.reason)
		end)
	end
end)

helpers.describe("prediction engine: a mashed answer shortcut", function()
	helpers.it("supersedes the previous request once, naming the shortcut", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_not_nil(world.engine.open_answer_surface("Translation"))
			helpers.assert_eq(world.count("cancel streaming"), 0)
			helpers.assert_eq(world.logged("info", "requested again"), 0)
			helpers.assert_not_nil(world.engine.open_answer_surface("Translation"))
			helpers.assert_eq(world.count("cancel streaming"), 1)
			helpers.assert_eq(world.logs[1].module, "llm.prediction_engine", "the log names its module")
			helpers.assert_eq(world.logged("info",
				"Translation requested again: the request in flight is superseded."), 1)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("does not mistake the first tone step for a mashed one", function()
		Runtime.with_engine({}, function(world)
			world.core.find_profile = function(id) return { id = id, label = "Tone" } end
			local sent = 0
			world.core.fetch_raw_completion = function() sent = sent + 1 end
			helpers.assert_eq(world.engine.request_selection_rewrite("tone", "merci", function() end), true)
			helpers.assert_eq(sent, 1)
			helpers.assert_eq(world.count("cancel streaming"), 0)
		end)
	end)

	helpers.it("still opens the new surface when the old request cannot be canceled", function()
		Runtime.with_engine({}, function(world)
			world.engine.open_answer_surface("Translation")
			world.answers["cancel streaming"] = function() error("socket gone") end
			helpers.assert_not_nil(world.engine.open_answer_surface("Translation"))
			helpers.assert_eq(world.logged("error", "The superseded request could not be canceled"), 1)
			helpers.assert_eq(world.logged("error", "socket gone"), 1)
		end)
	end)

	helpers.it("still opens, canceling nothing, for a shortcut the plan cannot identify", function()
		Runtime.with_engine({}, function(world)
			world.engine.open_answer_surface("Translation")
			helpers.assert_not_nil(world.engine.open_answer_surface(""))
			helpers.assert_eq(world.count("cancel streaming"), 0)
			helpers.assert_eq(world.logged("error", "Explicit request decision refused: "), 1)
			helpers.assert_eq(world.logged("error", "needs a shortcut key"), 1)
		end)
	end)
end)
