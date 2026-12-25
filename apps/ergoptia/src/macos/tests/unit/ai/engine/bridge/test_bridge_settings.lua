--- tests/unit/ai/engine/bridge/test_bridge_settings.lua

--- ==============================================================================
--- MODULE: Bridge Settings
--- DESCRIPTION:
--- The menu talks to the bridge alone: each AI setting must reach its one owner
--- with its value, and the owner's answer must come back so a refused change is
--- rolled back. The two settings the bridge owns are read back from it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

-- Bridge setter to its owner's function: the engine's bears the same name.
local ENGINE_SETTERS = {
	"set_preview_ai_enabled", "set_preview_ai_color", "set_llm_enabled", "set_llm_configuration_model",
	"set_llm_model", "set_llm_display_model_name", "set_llm_backend_name", "set_llm_context_length",
	"set_llm_temperature", "set_llm_num_predictions", "set_llm_pred_indent", "set_llm_show_info_bar",
	"set_llm_sequential_mode", "set_llm_auto_raise_temp", "set_llm_disabled_apps",
	"set_llm_app_profile_overrides", "set_llm_url_bar_filter_enabled", "set_llm_secure_field_filter_enabled",
	"set_llm_instant_on_word_end", "set_llm_inline_autotype", "set_llm_while_hotstring_tooltip",
	"set_llm_val_modifiers", "set_llm_nav_modifiers", "set_llm_min_words", "set_llm_max_words",
	"set_llm_debounce", "set_llm_min_request_interval", "set_llm_streaming", "set_llm_streaming_multi",
}
local AGENT_SETTERS = {
	set_llm_agent_system1 = "set_system1", set_llm_agent_system2 = "set_system2",
	set_llm_agent_mode = "set_mode", set_llm_agent_disabled_apps = "set_disabled_apps",
}

--- Gives a port double every setter it lacks, all recording into one list.
--- @param port table Port double.
--- @param prefix string Owner name written in the record.
--- @param names table Setter names.
--- @param received table Receives { owner setter, value } per call.
local function record_setters(port, prefix, names, received)
	for _, name in ipairs(names) do
		port[name] = function(...)
			received[#received + 1] = { prefix .. "." .. name, select("#", ...), (...) }
			return "answer of " .. name
		end
	end
end

helpers.describe("AI bridge: settings reach their one owner", function()
	for _, name in ipairs(ENGINE_SETTERS) do
		helpers.it(name .. " hands its value to the engine and returns the answer", function()
			Fixture.with_world(function(world)
				local received = {}
				record_setters(world.engine, "engine", ENGINE_SETTERS, received)
				helpers.assert_eq(world.bridge[name](17), "answer of " .. name)
				helpers.assert_eq(received, { { "engine." .. name, 1, 17 } })
			end)
		end)
	end

	for name, owned in pairs(AGENT_SETTERS) do
		helpers.it(name .. " hands its value to the agent and returns the answer", function()
			Fixture.with_world(function(world)
				local received, names = {}, {}
				for _, setter in pairs(AGENT_SETTERS) do names[#names + 1] = setter end
				record_setters(world.agent, "agent", names, received)
				helpers.assert_eq(world.bridge[name]("value"), "answer of " .. owned)
				helpers.assert_eq(received, { { "agent." .. owned, 1, "value" } })
			end)
		end)
	end

	helpers.it("reports the engine's own switch", function()
		Fixture.with_world(function(world)
			world.on["engine.get_llm_enabled"] = function() return true end
			helpers.assert_eq(world.bridge.get_llm_enabled(), true)
			world.on["engine.get_llm_enabled"] = function() return false end
			helpers.assert_eq(world.bridge.get_llm_enabled(), false)
		end)
	end)

	helpers.it("widens the kept context with an accepted length only", function()
		Fixture.with_world(function(world)
			world.engine.set_llm_context_length = function() return false end
			helpers.assert_eq(world.bridge.set_llm_context_length(3500), false)
			helpers.assert_nil(world.state.llm_context_requested_capacity, "a refused length changes nothing")
			world.engine.set_llm_context_length = function() return true end
			helpers.assert_eq(world.bridge.set_llm_context_length(3500), true)
			helpers.assert_eq(world.state.llm_context_requested_capacity, 3500)
		end)
	end)

	helpers.it("accepts a context length before the keymap state exists", function()
		Fixture.with_world(function(world)
			world.engine.set_llm_context_length = function() return true end
			helpers.assert_eq(world.bridge.set_llm_context_length(3500), true)
		end, { init = false })
	end)
end)

helpers.describe("AI bridge: settings it owns", function()
	helpers.it("start on the AI module's defaults", function()
		Fixture.with_world(function(world)
			local defaults = require("ai.engine").DEFAULT_STATE
			helpers.assert_eq({ world.bridge.get_llm_runtime_setting("llm_after_hotstring") },
				{ true, defaults.llm_after_hotstring })
			helpers.assert_eq({ world.bridge.get_llm_runtime_setting("llm_reset_on_nav") },
				{ true, defaults.llm_reset_on_nav })
			helpers.assert_eq(type(defaults.llm_after_hotstring), "boolean")
			helpers.assert_eq(type(defaults.llm_reset_on_nav), "boolean")
		end)
	end)

	for _, setting in ipairs({
		{ setter = "set_llm_after_hotstring", key = "llm_after_hotstring",
			on = "LLM chain after hotstring: on.", off = "LLM chain after hotstring: off." },
		{ setter = "set_llm_reset_on_nav", key = "llm_reset_on_nav",
			on = "LLM context reset on nav: yes.", off = "LLM context reset on nav: no." },
	}) do
		helpers.it(setting.setter .. " is read back as set", function()
			Fixture.with_world(function(world)
				for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
					world.clear()
					world.bridge[setting.setter](case[1])
					helpers.assert_eq({ world.bridge.get_llm_runtime_setting(setting.key) }, { true, case[2] })
					world.assert_logged("debug", case[2] and setting.on or setting.off)
					helpers.assert_eq(world.count("engine.get_llm_runtime_setting"), 0)
				end
			end)
		end)
	end

	helpers.it("are asked of the engine, then of the agent, when not its own", function()
		Fixture.with_world(function(world)
			local asked = {}
			world.agent.get_runtime_setting = function(key)
				asked[#asked + 1] = key
				if key == "llm_agent_mode" then return true, "auto" end
				return false, nil
			end
			world.on["engine.get_llm_runtime_setting"] = function(key)
				if key == "llm_streaming" then return true, false end
				return false, nil
			end
			helpers.assert_eq({ world.bridge.get_llm_runtime_setting("llm_streaming") }, { true, false })
			helpers.assert_eq(asked, {}, "the engine's answer is final, even when the value is false")
			helpers.assert_eq({ world.bridge.get_llm_runtime_setting("llm_agent_mode") }, { true, "auto" })
			helpers.assert_eq({ world.bridge.get_llm_runtime_setting("unknown") }, { false })
			helpers.assert_eq(asked, { "llm_agent_mode", "unknown" })
			helpers.assert_eq(world.calls_of("engine.get_llm_runtime_setting")[2], { n = 1, "llm_agent_mode" })
		end)
	end)

	helpers.it("are simply unset when the AI module publishes no default state", function()
		-- A partial AI module must not crash the keymap that loads the bridge.
		Fixture.with_world(function(world)
			local get = world.bridge.get_llm_runtime_setting
			helpers.assert_eq(table.pack(get("llm_after_hotstring")), { n = 2, true })
			helpers.assert_eq(table.pack(get("llm_reset_on_nav")), { n = 2, true })
		end, { core = { check_modifiers = function() return true end } })
	end)
end)
