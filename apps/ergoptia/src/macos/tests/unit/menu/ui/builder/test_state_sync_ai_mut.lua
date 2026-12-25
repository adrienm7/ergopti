--- tests/unit/menu/ui/builder/test_state_sync_ai_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync, AI
--- DESCRIPTION:
--- States how the menu state sync restores the AI identity, turns the AI off
--- when part of it is refused, and applies the options and their stored copies.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.state_sync_transcript_mut")
local World = require("tests.support.menu.state_sync_world_mut")

local IDENTITY = { "set_backend", "set_user_profiles", "set_active_profile", "set_llm_model_ollama", "set_llm_model_mlx" }
local CONTEXT = "keymap.set_llm_context_length"
local CONTEXT_READ = "keymap.get_llm_runtime_setting"

--- Gives the sync an AI owner and an identity to restore.
local function with_identity(f)
	f.deps.core_mods.llm = f.owner("llm", IDENTITY)
	f.state.llm_backend, f.state.llm_user_profiles, f.state.llm_active_profile = "mlx", "profiles", "active"
	f.state.llm_model_ollama, f.state.llm_model_mlx = "model-o", "model-m"
end





-- ============================
-- ============================
-- ======= 1/ Identity ========
-- ============================
-- ============================

helpers.describe("menu state sync: AI identity", function()
	helpers.it("restores the identity before the model and the switch", function()
		Fixture.with_state(function(f)
			with_identity(f)
			f.deps.core_mods.llm.set_llm_streaming = f.method("llm.set_llm_streaming")
			World.keymap(f, { "set_llm_enabled" })
			f.state.llm_streaming, f.state.llm_model, f.state.llm_enabled = "stream", "model", true
			local committed, report = f.sync()
			helpers.assert_eq(committed, true)
			helpers.assert_eq(report.demotions, {})
			helpers.assert_eq(f.lines(), { "llm.set_backend mlx", "llm.set_user_profiles profiles", "llm.set_active_profile active",
				"llm.set_llm_model_ollama model-o", "llm.set_llm_model_mlx model-m", "llm.set_llm_streaming stream",
				"keymap.set_llm_model model", "keymap.set_llm_enabled true" })
			helpers.assert_eq(f.state.llm_enabled, true)
		end)
	end)

	helpers.it("records a streaming switch that raises without refusing the identity", function()
		Fixture.with_state(function(f)
			with_identity(f)
			f.deps.core_mods.llm.set_llm_streaming = f.method("llm.set_llm_streaming")
			f.answers["llm.set_llm_streaming"] = { raises = "boom" }
			World.keymap(f, { "set_llm_enabled" })
			f.state.llm_enabled = true
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("ai", "llm.set_llm_streaming", "boom") })
			helpers.assert_eq(f.state.llm_enabled, true)
		end)
	end)

	helpers.it("stops at the first refused step and turns the AI off for the session", function()
		for index, method in ipairs(IDENTITY) do
			Fixture.with_state(function(f)
				with_identity(f)
				f.deps.core_mods.llm.set_llm_streaming = f.method("llm.set_llm_streaming")
				f.answers["llm." .. method] = false
				World.keymap(f, { "set_llm_enabled", "set_llm_debounce" })
				f.state.llm_enabled, f.state.llm_model = true, "model"
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.failures, { World.failure("ai", "llm." .. method, "false") })
				helpers.assert_eq(report.demotions, { { feature = "ai", key = "llm_enabled", persisted = true, demoted = false } })
				helpers.assert_eq(report.unsettled, {})
				helpers.assert_eq(f.state.llm_enabled, false)
				local lines = f.lines()
				helpers.assert_eq(#lines, index + 3)
				helpers.assert_eq({ lines[index + 1], lines[index + 2], lines[index + 3] }, {
					World.refused("ai", "llm." .. method, "false"), "keymap.set_llm_enabled false",
					World.demoted("ai", "OFF", "llm." .. method .. " was refused") })
			end)
		end
	end)

	helpers.it("reports an identity step the owner does not have", function()
		Fixture.with_state(function(f)
			f.deps.core_mods.llm = {}
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report.failures, { World.failure("ai", "llm.set_backend", "unavailable") })
			helpers.assert_eq(f.lines(), { World.refused("ai", "llm.set_backend", "unavailable") })
		end)
	end)

	helpers.it("turns the AI off when the engine refuses the model or the switch", function()
		for _, case in ipairs({ { step = "keymap.set_llm_model", calls = 1 }, { step = "keymap.set_llm_enabled", calls = 2 } }) do
			Fixture.with_state(function(f)
				World.keymap(f, { "set_llm_enabled" })
				f.answers[case.step] = function(value) return value == false end
				f.state.llm_enabled, f.state.llm_model = true, "model"
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.failures, { World.failure("ai", case.step, "false") })
				local lines = f.lines()
				helpers.assert_eq(#lines, case.calls + 3)
				helpers.assert_eq(lines[case.calls + 2], "keymap.set_llm_enabled false")
				helpers.assert_eq(lines[case.calls + 3], World.demoted("ai", "OFF", case.step .. " was refused"))
			end)
		end
	end)
end)

helpers.describe("menu state sync: AI identity", function()
	helpers.it("demotes nothing when the AI was already off", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_llm_enabled" })
			f.answers["keymap.set_llm_model"] = false
			f.state.llm_enabled = false
			local _, report = f.sync()
			helpers.assert_eq({ report.demotions, report.unsettled }, { {}, {} })
		end)
	end)

	helpers.it("demotes the AI of an engine that has no switch to turn off", function()
		Fixture.with_state(function(f)
			World.keymap(f, {})
			f.answers["keymap.set_llm_model"] = false
			f.state.llm_enabled, f.state.llm_model = true, "model"
			local _, report = f.sync()
			helpers.assert_eq(#report.demotions, 1)
			helpers.assert_eq(report.unsettled, {})
			helpers.assert_eq(f.state.llm_enabled, false)
			f.answers["keymap.set_llm_model"] = nil
			f.state.llm_enabled = true
			helpers.assert_eq(f.sync(), true, "nothing to switch is no refusal")
		end)
	end)

	helpers.it("reports an AI that does not confirm it is off", function()
		for _, case in ipairs({ { answer = false, detail = "false" }, { answer = 1, detail = "1" },
			{ answer = { raises = "stuck" }, detail = "stuck" }, { answer = function() error(true, 0) end, detail = "true" } }) do
			Fixture.with_state(function(f)
				World.keymap(f, { "set_llm_enabled" })
				f.answers["keymap.set_llm_model"], f.answers["keymap.set_llm_enabled"] = false, case.answer
				f.state.llm_enabled, f.state.llm_model = true, "model"
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				local step = "AI disable after keymap.set_llm_model was refused"
				helpers.assert_eq(report.unsettled, { { feature = "ai", step = step, detail = case.detail } })
				helpers.assert_eq(report.demotions, {})
				helpers.assert_eq(f.state.llm_enabled, true)
				helpers.assert_eq(f.lines()[4], World.unknown("ai", step, case.detail))
			end)
		end
	end)

	helpers.it("prefers the menu's own switch, when it is one", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_llm_enabled" })
			f.deps.apply_llm_enabled = f.method("apply_llm_enabled")
			f.state.llm_enabled = true
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "apply_llm_enabled true" })
			f.deps.apply_llm_enabled = "text"
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keymap.set_llm_enabled true" })
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Options ========
-- ===========================
-- ===========================

local OPTIONS = {
	{ "set_preview_ai_enabled", "preview_ai_enabled" },
	{ "set_llm_after_hotstring", "llm_after_hotstring" },
	{ "set_llm_while_hotstring_tooltip", "llm_while_hotstring_tooltip" },
	{ "set_llm_auto_raise_temp", "llm_auto_raise_temp" },
	{ "set_llm_debounce", "llm_debounce" },
	{ "set_llm_min_request_interval", "llm_min_request_interval" },
	{ "set_llm_backend_name", "llm_backend" },
	{ "set_llm_display_model_name", "llm_model" },
	{ "set_llm_context_length", "llm_context_length" },
	{ "set_llm_reset_on_nav", "llm_reset_on_nav" },
	{ "set_llm_temperature", "llm_temperature" },
	{ "set_llm_max_words", "llm_max_words" },
	{ "set_llm_min_words", "llm_min_words" },
	{ "set_llm_num_predictions", "llm_num_predictions" },
	{ "set_llm_sequential_mode", "llm_sequential_mode" },
	{ "set_llm_streaming", "llm_streaming" },
	{ "set_llm_streaming_multi", "llm_streaming_multi" },
	{ "set_llm_arrow_nav_enabled", "llm_arrow_nav_enabled" },
	{ "set_llm_nav_modifiers", "llm_nav_modifiers" },
	{ "set_llm_show_info_bar", "llm_show_info_bar" },
	{ "set_llm_val_modifiers", "llm_val_modifiers" },
	{ "set_llm_pred_indent", "llm_pred_indent" },
	{ "set_llm_disabled_apps", "llm_disabled_apps" },
	{ "set_llm_app_profile_overrides", "llm_app_profile_overrides" },
	{ "set_llm_url_bar_filter_enabled", "llm_url_bar_filter_enabled" },
	{ "set_llm_secure_field_filter_enabled", "llm_secure_field_filter_enabled" },
	{ "set_llm_instant_on_word_end", "llm_instant_on_word_end" },
	{ "set_llm_inline_autotype", "llm_inline_autotype" },
	{ "set_llm_agent_system1", "llm_agent_system1" },
	{ "set_llm_agent_system2", "llm_agent_system2" },
	{ "set_llm_agent_mode", "llm_agent_mode" },
	{ "set_llm_agent_disabled_apps", "llm_agent_disabled_apps" },
}
local STORED = { "llm_debounce", "llm_max_words", "llm_min_words", "llm_temperature", "llm_context_length",
	"llm_pred_indent", "llm_nav_modifiers", "llm_val_modifiers" }

helpers.describe("menu state sync: AI options", function()
	helpers.it("sends each option its own state value, then stores the mirrored ones", function()
		Fixture.with_state(function(f)
			local methods, expected = {}, { "keymap.set_llm_model state llm_model" }
			for index, option in ipairs(OPTIONS) do
				methods[index] = option[1]
				f.state[option[2]] = "state " .. option[2]
				expected[#expected + 1] = "keymap." .. option[1] .. " state " .. option[2]
			end
			for _, key in ipairs(STORED) do expected[#expected + 1] = "Storage.set " .. key .. " state " .. key end
			World.keymap(f, methods)
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), expected)
		end)
	end)

	helpers.it("shows the brand name of a known backend", function()
		for backend, shown in pairs({ mlx = "Brand mlx", ollama = "Brand ollama", api = "Brand api", other = "other" }) do
			Fixture.with_state(function(f)
				World.keymap(f, { "set_llm_backend_name" })
				f.state.llm_backend = backend
				f.sync()
				helpers.assert_eq(f.lines(), { "keymap.set_llm_backend_name " .. shown })
			end)
		end
	end)

	helpers.it("records an option or a stored copy that raises", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_llm_debounce" })
			f.answers["keymap.set_llm_debounce"], f.answers["Storage.set"] = { raises = "boom" }, { raises = "disk" }
			f.state.llm_debounce = 2
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("ai", "keymap.set_llm_debounce", "boom"),
				World.failure("ai", "Storage.set llm_debounce", "disk") })
		end)
	end)

	helpers.it("stores a false value and skips an absent one", function()
		Fixture.with_state(function(f)
			f.state.llm_pred_indent = false
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "Storage.set llm_pred_indent false" })
		end)
	end)

	helpers.it("sends no option once the identity is refused but keeps the stored copies", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_llm_debounce", "set_llm_context_length" })
			f.answers["keymap.set_llm_model"] = false
			f.state.llm_debounce, f.state.llm_context_length = 2, 900
			f.sync()
			helpers.assert_eq(f.lines(), { World.refused("ai", "keymap.set_llm_model", "false"),
				"Storage.set llm_debounce 2", "Storage.set llm_context_length 900" })
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Context Length ========
-- ==================================
-- ==================================

helpers.describe("menu state sync: AI context length", function()
	helpers.it("requires no confirmation for an absent length", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_llm_context_length", "get_llm_runtime_setting" })
			f.answers[CONTEXT] = false
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keymap.set_llm_context_length nil" })
		end)
	end)

	helpers.it("stores the saved length of an engine that takes none", function()
		Fixture.with_state(function(f)
			World.keymap(f, {})
			f.state.llm_context_length = 900
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "Storage.set llm_context_length 900" })
		end)
	end)

	helpers.it("shows and stores the live length when the saved one is refused", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_llm_context_length", "get_llm_runtime_setting" })
			f.answers[CONTEXT] = false
			f.answers[CONTEXT_READ] = function() return true, 500 end
			f.state.llm_context_length = 9000
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report, { failures = { World.failure("ai", CONTEXT, "false") }, unsettled = {}, repairs = {},
				demotions = { { feature = "ai", key = "llm_context_length", persisted = 9000, demoted = 500 } } })
			helpers.assert_eq(f.state.llm_context_length, 500)
			helpers.assert_eq(f.lines(), { "keymap.set_llm_context_length 9000", World.refused("ai", CONTEXT, "false"),
				"keymap.get_llm_runtime_setting llm_context_length",
				"error menu_state: Saved AI context length 9000 was refused; this session uses 500, while config.toml stays unchanged.",
				"Storage.set llm_context_length 500" })
		end)
	end)

	helpers.it("stores no length while the live one is unproved", function()
		for _, case in ipairs({
			{ read = function() return true, 7 end, detail = "7" },
			{ read = function() return true, "500" end, detail = "500" },
			{ read = function() return 1, 500 end, detail = "500" },
			{ read = function() return false, nil end, detail = "false" },
			{ read = function() error("no runtime", 0) end, detail = "no runtime" },
		}) do
			Fixture.with_state(function(f)
				World.keymap(f, { "set_llm_context_length", "get_llm_runtime_setting" })
				f.answers[CONTEXT], f.answers[CONTEXT_READ] = false, case.read
				f.state.llm_context_length, f.state.llm_debounce = 9000, 2
				local committed, report = f.sync()
				local step = "keymap.get_llm_runtime_setting llm_context_length"
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.unsettled, { { feature = "ai", step = step, detail = case.detail } })
				helpers.assert_eq(report.demotions, {})
				helpers.assert_eq(f.state.llm_context_length, 9000)
				local lines = f.lines()
				helpers.assert_eq({ lines[4], lines[5], #lines },
					{ World.unknown("ai", step, case.detail), "Storage.set llm_debounce 2", 5 })
			end)
		end
	end)
end)
