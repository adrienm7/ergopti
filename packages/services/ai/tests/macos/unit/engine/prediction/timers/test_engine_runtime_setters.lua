--- tests/unit/ai/engine/prediction/timers/test_engine_runtime_setters.lua

--- ==============================================================================
--- MODULE: Prediction Engine Runtime Setters
--- DESCRIPTION:
--- The setters the AI menu calls while the driver runs: each one publishes
--- exactly the value it accepted, keeps the value in force when it refuses, and
--- hands the value to the boundary that uses it (the application filter, the
--- request, the tooltip). Drives the real engine on recorded boundaries.
---
--- FEATURES & RATIONALE:
--- 1. A read-back (get_llm_runtime_setting) is what a menu transaction restores
---    when a later step fails, so a wrong read-back corrupts the user's setting.
--- 2. The log line of an accepted setting is the only trace a bug report has of
---    the value in force, so it must name that value.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")
local AppProfileOverrides = require("ai.engine.policy.app_profile_overrides")
local ConfigKeys = require("settings._generated.keys")

local WHILE_TOOLTIP = ConfigKeys.COMMAND.LLM_WHILE_HOTSTRING_TOOLTIP
local ON_WORD_END = ConfigKeys.COMMAND.LLM_INSTANT_ON_WORD_END
local INLINE = ConfigKeys.COMMAND.LLM_INLINE_AUTOTYPE





-- ===================================
-- ===================================
-- ======= 1/ Boolean Switches =======
-- ===================================
-- ===================================

helpers.describe("prediction engine: boolean switches", function()
	-- The two trigger switches are on for exactly true; the two privacy filters
	-- are off for exactly false, so a missing value leaves the user protected.
	for _, case in ipairs({
		{ setter = "set_llm_instant_on_word_end", key = ON_WORD_END, label = "Instant on word end", fail_open = false },
		{ setter = "set_llm_inline_autotype", key = INLINE, label = "Inline auto-type", fail_open = false },
		{ setter = "set_llm_url_bar_filter_enabled", key = "llm_url_bar_filter_enabled", label = "URL bar filter", fail_open = true },
		{ setter = "set_llm_secure_field_filter_enabled", key = "llm_secure_field_filter_enabled", label = "Secure field filter", fail_open = true },
	}) do
		helpers.it(case.setter .. " publishes and logs the state it applied", function()
			World.run({}, function(world)
				world.engine[case.setter](true)
				helpers.assert_eq(world.setting(case.key), true)
				world.assert_logged("debug", case.label .. ": on.")
				world.logs = {}
				world.engine[case.setter](false)
				helpers.assert_eq(world.setting(case.key), false)
				world.assert_logged("debug", case.label .. ": off.")
			end)
		end)

		helpers.it(case.setter .. " reads a missing or non-boolean value as "
			.. (case.fail_open and "on" or "off"), function()
			World.run({}, function(world)
				world.engine[case.setter](not case.fail_open)
				world.engine[case.setter](nil)
				helpers.assert_eq(world.setting(case.key), case.fail_open)
				world.engine[case.setter](not case.fail_open)
				world.engine[case.setter]("yes")
				helpers.assert_eq(world.setting(case.key), case.fail_open)
			end)
		end)
	end

	helpers.it("hands the applications and both privacy filters to the application filter", function()
		World.run({}, function(world)
			local apps = { { name = "Terminal" }, { name = "Notes" } }
			world.engine.set_llm_disabled_apps(apps)
			world.engine.set_llm_url_bar_filter_enabled(true)
			world.engine.set_llm_secure_field_filter_enabled(false)
			world.engine.perform_check(true)
			local call = world.blocked_calls[1]
			helpers.assert_true(rawequal(call.apps, apps))
			helpers.assert_eq({ call.url_bars, call.secure_fields }, { true, false })
			world.engine.set_llm_url_bar_filter_enabled(false)
			world.engine.set_llm_secure_field_filter_enabled(true)
			world.engine.perform_check(true)
			call = world.blocked_calls[2]
			helpers.assert_eq({ call.url_bars, call.secure_fields }, { false, true })
		end)
	end)

	helpers.it("counts the excluded applications, none for a value that is no list", function()
		World.run({}, function(world)
			world.engine.set_llm_disabled_apps({ "a", "b" })
			world.assert_logged("debug", "Excluded apps: 2 configured.")
			world.engine.set_llm_disabled_apps("Terminal")
			world.assert_logged("debug", "Excluded apps: 0 configured.")
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 2/ While A Hotstring Tooltip Shows ====
-- ===============================================
-- ===============================================

helpers.describe("prediction engine: the choice while a hotstring tooltip shows", function()
	helpers.it("answers the manifest's default until the menu publishes a choice", function()
		local entry = require("menu.engine.manifest_reader").find_entry_by_path(
			ConfigKeys.KEY.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP)
		helpers.assert_type(entry.default, "string", "the manifest must declare the default")
		World.run({}, function(world)
			helpers.assert_eq(world.setting(WHILE_TOOLTIP), entry.default)
			helpers.assert_eq(world.engine.shows_with_hotstring_rows(), entry.default == "both")
		end)
	end)

	helpers.it("applies each declared value to the engine and to the tooltip stack", function()
		World.run({}, function(world)
			helpers.assert_eq(world.engine.set_llm_while_hotstring_tooltip("both"), true)
			helpers.assert_eq(world.setting(WHILE_TOOLTIP), "both")
			helpers.assert_eq(world.engine.shows_with_hotstring_rows(), true)
			world.assert_logged("debug", "AI prediction while a hotstring tooltip shows: both.")
			helpers.assert_eq(world.engine.set_llm_while_hotstring_tooltip("wait"), true)
			helpers.assert_eq(world.setting(WHILE_TOOLTIP), "wait")
			helpers.assert_eq(world.engine.shows_with_hotstring_rows(), false)
			helpers.assert_eq(world.shared_stacks, { true, false },
				"the tooltip stacks its rows for \"both\" only")
		end)
	end)

	helpers.it("refuses a value the manifest does not declare and keeps the previous one", function()
		World.run({}, function(world)
			world.engine.set_llm_while_hotstring_tooltip("both")
			for _, refused in ipairs({ "always", false }) do
				helpers.assert_eq(world.engine.set_llm_while_hotstring_tooltip(refused), false)
				world.assert_logged("error",
					"Refused AI prediction choice while a hotstring tooltip shows: " .. tostring(refused) .. ".")
			end
			helpers.assert_eq(world.setting(WHILE_TOOLTIP), "both")
			helpers.assert_eq(world.shared_stacks, { true }, "a refused choice never reaches the tooltip")
		end)
	end)

	helpers.it("accepts a choice on a tooltip that has no shared stack", function()
		World.run({}, function(world)
			world.tooltip.set_shared_hotstring_stack = nil
			helpers.assert_eq(world.engine.set_llm_while_hotstring_tooltip("both"), true)
			helpers.assert_eq(world.setting(WHILE_TOOLTIP), "both")
		end)
	end)

	for _, case in ipairs({
		{ name = "raises", find = function() error("MANIFEST_READER_THROW") end },
		-- The raised object looks like an entry: it is still a failure, never a choice.
		{ name = "raises a table", find = function() error({ default = "both", enum_values = { "both" } }) end },
		{ name = "declares no entry", find = function() return nil end },
		{ name = "declares no value", find = function() return {} end },
	}) do
		helpers.it("refuses every choice when the manifest reader " .. case.name, function()
			World.run({ manifest_reader = { find_entry_by_path = case.find } }, function(world)
				helpers.assert_eq(world.engine.set_llm_while_hotstring_tooltip("both"), false)
				helpers.assert_eq(world.setting(WHILE_TOOLTIP), nil, "no default is made up")
				helpers.assert_eq(world.engine.shows_with_hotstring_rows(), false)
			end)
		end)
	end
end)





-- =======================================================
-- =======================================================
-- ======= 3/ Per-Application Profile Overrides ==========
-- =======================================================
-- =======================================================

helpers.describe("prediction engine: per-application profile overrides", function()
	local MAPPED = { id = "mapped", label = "Mapped" }

	--- Encodes the stored text of one map.
	--- @param map table
	--- @return string
	local function stored(map) return assert(AppProfileOverrides.encode(map)) end

	helpers.it("runs the mapped profile once the stored text is applied", function()
		World.run({ profiles = { mapped = MAPPED } }, function(world)
			local text = stored({ slack = "mapped", notes = "other" })
			world.focused_app = "slack"
			helpers.assert_eq(world.engine.set_llm_app_profile_overrides(text), true)
			helpers.assert_eq(world.setting("llm_app_profile_overrides"), text)
			world.assert_logged("debug", "Application profile overrides: 2 configured.")
			world.engine.perform_check(true)
			helpers.assert_eq(world.fetches[1].profile, MAPPED)
		end)
	end)

	helpers.it("keeps the map and the text in force when a new text is unreadable", function()
		World.run({ profiles = { mapped = MAPPED } }, function(world)
			local text = stored({ slack = "mapped" })
			world.focused_app = "slack"
			world.engine.set_llm_app_profile_overrides(text)
			helpers.assert_eq(world.engine.set_llm_app_profile_overrides("v2:unknown"), false)
			world.assert_logged("error",
				"Application profile overrides refused: the stored value is not a v1 envelope.")
			helpers.assert_eq(world.setting("llm_app_profile_overrides"), text)
			world.engine.perform_check(true)
			helpers.assert_eq(world.fetches[1].profile, MAPPED)
		end)
	end)

	helpers.it("clears the map for an absent value, which reads back as the empty text", function()
		World.run({ profiles = { mapped = MAPPED } }, function(world)
			world.focused_app = "slack"
			helpers.assert_eq(world.setting("llm_app_profile_overrides"), "", "nothing is mapped at start")
			world.engine.set_llm_app_profile_overrides(stored({ slack = "mapped" }))
			helpers.assert_eq(world.engine.set_llm_app_profile_overrides(nil), true)
			helpers.assert_eq(world.setting("llm_app_profile_overrides"), "")
			world.engine.perform_check(true)
			helpers.assert_eq(world.fetches[1].profile, nil, "the menu's profile applies again")
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 4/ Modifiers ==========
-- ===============================
-- ===============================

helpers.describe("prediction engine: modifier setters", function()
	helpers.it("gives the bridge one modifier name as a list", function()
		World.run({}, function(world)
			helpers.assert_eq(world.engine.normalize_mods("cmd"), { "cmd" })
		end)
	end)

	for _, case in ipairs({
		{ setter = "set_llm_val_modifiers", key = "llm_val_modifiers", read = "get_validation_mods", label = "Validation modifiers" },
		{ setter = "set_llm_nav_modifiers", key = "llm_nav_modifiers", read = "get_navigation_mods", label = "Navigation modifiers" },
	}) do
		helpers.it(case.setter .. " accepts one name, a list, and nothing", function()
			World.run({}, function(world)
				for _, form in ipairs({
					{ value = "cmd", expected = { "cmd" }, text = "cmd" },
					{ value = { "cmd", "shift" }, expected = { "cmd", "shift" }, text = "cmd, shift" },
					{ value = nil, expected = {}, text = "" },
				}) do
					world.engine[case.setter](form.value)
					helpers.assert_eq(world.setting(case.key), form.expected)
					helpers.assert_eq(world.engine[case.read](), form.expected)
					world.assert_logged("debug", case.label .. ": [" .. form.text .. "].")
				end
			end)
		end)
	end
end)





-- ===================================
-- ===================================
-- ======= 5/ Numeric Settings =======
-- ===================================
-- ===================================

helpers.describe("prediction engine: numeric setters", function()
	helpers.it("set_llm_min_words admits 1 to 20 words and keeps the value otherwise", function()
		World.run({}, function(world)
			for _, words in ipairs({ 20, 1, 4 }) do
				helpers.assert_eq(world.engine.set_llm_min_words(words), true)
				helpers.assert_eq(world.setting("llm_min_words"), words)
				world.assert_logged("debug", "Min words: " .. words .. ".")
			end
			for _, case in ipairs({
				{ value = 0, reason = "below_minimum" },
				{ value = 21, reason = "above_maximum" },
				{ value = "5", reason = "wrong_type" },
			}) do
				helpers.assert_eq(world.engine.set_llm_min_words(case.value), false)
				world.assert_logged("error",
					"Min words '" .. case.value .. "' refused (" .. case.reason .. ").")
				helpers.assert_eq(world.setting("llm_min_words"), 4)
			end
		end)
	end)

	helpers.it("set_llm_max_words admits 0 (unlimited) to 10000 words and keeps the value otherwise", function()
		World.run({}, function(world)
			for _, words in ipairs({ 10000, 0, 12 }) do
				helpers.assert_eq(world.engine.set_llm_max_words(words), true)
				helpers.assert_eq(world.setting("llm_max_words"), words)
				world.assert_logged("debug", "Max words: " .. words .. " (0 = unlimited).")
			end
			for _, case in ipairs({
				{ value = -1, reason = "below_minimum" },
				{ value = 10001, reason = "above_maximum" },
				{ value = "5", reason = "wrong_type" },
			}) do
				helpers.assert_eq(world.engine.set_llm_max_words(case.value), false)
				world.assert_logged("error",
					"Max words '" .. case.value .. "' refused (" .. case.reason .. ").")
				helpers.assert_eq(world.setting("llm_max_words"), 12)
			end
		end)
	end)

	helpers.it("set_llm_min_request_interval records the interval it applied and the one it refused", function()
		World.run({}, function(world)
			helpers.assert_eq(world.engine.set_llm_min_request_interval(0.25), true)
			world.assert_logged("debug", "Request interval updated: 0.250s.")
			helpers.assert_eq(world.engine.set_llm_min_request_interval(-0.5), false)
			world.assert_logged("error",
				"Request interval refused: -0.5 is not a finite non-negative number of seconds.")
			for _, refused in ipairs({ "x", 0 / 0, math.huge }) do
				helpers.assert_eq(world.engine.set_llm_min_request_interval(refused), false)
			end
			helpers.assert_eq(world.setting("llm_min_request_interval"), 0.25)
			helpers.assert_eq(world.engine.set_llm_min_request_interval(0), true, "0 is no floor, not a refusal")
			helpers.assert_eq(world.setting("llm_min_request_interval"), 0)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 6/ Runtime Read-Back ========
-- =====================================
-- =====================================

helpers.describe("prediction engine: runtime read-back", function()
	helpers.it("answers every owned setting with the value last applied, not its default", function()
		World.run({}, function(world)
			local engine = world.engine
			for _, case in ipairs({
				{ "llm_model", "set_llm_model", "other-model" },
				{ "llm_display_model_name", "set_llm_display_model_name", "Other Model" },
				{ "llm_backend_name", "set_llm_backend_name", "Custom" },
				{ "llm_debounce", "set_llm_debounce", 0.75 },
				{ "llm_min_request_interval", "set_llm_min_request_interval", 1.5 },
				{ "llm_max_words", "set_llm_max_words", 9 },
				{ "llm_min_words", "set_llm_min_words", 3 },
				{ "llm_temperature", "set_llm_temperature", 0.6 },
				{ "llm_context_length", "set_llm_context_length", 900 },
				{ "llm_num_predictions", "set_llm_num_predictions", 5 },
				{ "llm_show_info_bar", "set_llm_show_info_bar", false },
				{ "llm_sequential_mode", "set_llm_sequential_mode", true },
				{ "llm_auto_raise_temp", "set_llm_auto_raise_temp", true },
				{ "llm_streaming", "set_llm_streaming", false },
				{ "llm_streaming_multi", "set_llm_streaming_multi", true },
				{ "llm_pred_indent", "set_llm_pred_indent", 2 },
				{ "llm_nav_modifiers", "set_llm_nav_modifiers", { "cmd" } },
				{ "llm_val_modifiers", "set_llm_val_modifiers", { "shift" } },
				{ ON_WORD_END, "set_llm_instant_on_word_end", true },
				{ INLINE, "set_llm_inline_autotype", true },
				{ "llm_url_bar_filter_enabled", "set_llm_url_bar_filter_enabled", true },
				{ "llm_secure_field_filter_enabled", "set_llm_secure_field_filter_enabled", true },
				{ "llm_disabled_apps", "set_llm_disabled_apps", { "Notes" } },
			}) do
				local key, setter, value = case[1], case[2], case[3]
				helpers.assert_true(not helpers.deep_equal(world.setting(key), value),
					key .. " must differ from its default, or this proves nothing")
				engine[setter](value)
				helpers.assert_eq(world.setting(key), value, key)
			end
		end)
	end)

	helpers.it("tells an unknown key from a setting whose value is false", function()
		World.run({}, function(world)
			world.engine.set_llm_show_info_bar(false)
			helpers.assert_eq(table.pack(world.engine.get_llm_runtime_setting("llm_show_info_bar")),
				{ true, false, n = 2 })
			helpers.assert_eq(table.pack(world.engine.get_llm_runtime_setting("llm_unknown")),
				{ false, nil, n = 2 })
		end)
	end)
end)





-- ========================================
-- ========================================
-- ======= 7/ Before Initialization =======
-- ========================================
-- ========================================

helpers.describe("prediction engine: a call before its state exists", function()
	helpers.it("is refused with the function called and what is missing", function()
		World.run({ uninitialized = true }, function(world)
			world.engine.perform_check(true)
			world.assert_logged("error",
				"'perform_check' called before M.init() — shared state not initialized.")
			helpers.assert_eq(#world.fetches, 0)
			helpers.assert_eq(world.engine.arm_chain(), false)
			world.assert_logged("error", "'arm_chain' called before M.init() — shared state not initialized.")
			helpers.assert_eq(#world.timers, 0)
		end)
	end)
end)
