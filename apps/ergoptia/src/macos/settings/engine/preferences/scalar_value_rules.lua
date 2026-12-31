--- settings/engine/preferences/scalar_value_rules.lua

--- ==============================================================================
--- MODULE: Preference Scalar Value Rules
--- DESCRIPTION:
--- The owners' rules preferences.lua applies to a persisted scalar whose value
--- set is closed beyond the manifest's Lua type. Built from the collaborators of
--- the preferences instance that asks, so both see the same ones.
--- ==============================================================================

local TypedSum = require("hotstrings.engine.matcher.typed_sum")

--- The rule of a setting that says what « = » does (hotstrings/engine/matcher/answers.lua).
--- @param what string What it answers, for the refusal.
--- @return function rule
local function answer_rule(what)
	return function(value)
		if TypedSum.is_mode(value) then return true end
		return false, what .. " is not offer, write or off"
	end
end

--- The rules written out one by one.
--- @param deps table As the factory below.
--- @return table rules
local function listed_rules(deps)
	local HotstringCore, ConfigKeys, Agent = deps.HotstringCore, deps.ConfigKeys, deps.Agent
	local Manifest, AppProfileOverrides, DelayRules = deps.Manifest, deps.AppProfileOverrides, deps.DelayRules
	--- Owners' rules for scalars whose value set is closed beyond the manifest's
	--- Lua type. The agent's modes are shared with every driver (llm.agent).
	local SCALAR_VALUE_RULES = {
		dynamichotstrings_user_code_enabled = function(value)
			if type(value) == "boolean" then return true end
			return false, "the programmable hotstring gate is not a boolean"
		end,
		dynamichotstrings_user_code_time_activation_seconds = function(value)
			if type(value) == "number" and value == value and value >= 0 and value < math.huge then return true end
			return false, "the activation interval is not a finite non-negative number"
		end,
		-- The engine's own rule: a finite non-negative number of seconds, 0 = never.
		idle_reset_seconds = function(value)
			if DelayRules.valid_idle_reset_seconds(value) then return true end
			return false, "the idle reset is not a finite non-negative number of seconds"
		end,
		-- The engine's own rule: a whole number from 1 (no cascade) to 10.
		cascade_max_arrows = function(value)
			if HotstringCore.valid_cascade_max_arrows(value) then return true end
			return false, "the cascade arrow count is not a whole number from 1 to 10"
		end,
		click_resets_word = function(value)
			if type(value) == "boolean" then return true end
			return false, "the click reset is not a boolean"
		end,
		magic_key_space_enabled = function(value)
			if type(value) == "boolean" then return true end
			return false, "the magic key space is not a boolean"
		end,
		typed_sums = answer_rule("the result of a typed sum"),
		quick_units = answer_rule("the answer about units"),
		quick_currencies = answer_rule("the answer about currencies"),
		backspace_restore_enabled = function(value)
			if type(value) == "boolean" then return true end
			return false, "the Backspace restore is not a boolean"
		end,
		-- The declared range, through the shared value check the menu entry also uses.
		backspace_restore_window_ms = function(value)
			local ValueCheck = require("settings.engine.value_check")
			local checked = ValueCheck.check_value(
				ValueCheck.declaration(ConfigKeys.KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS), value)
			if checked.ok then return true end
			return false, "the Backspace restore window is outside its declared range of milliseconds"
		end,
		arrow_resets_word = function(value)
			if type(value) == "boolean" then return true end
			return false, "the arrow reset is not a boolean"
		end,
		shortcut_resets_word = function(value)
			if type(value) == "boolean" then return true end
			return false, "the shortcut reset is not a boolean"
		end,
		tap_hold_resets_word = function(value)
			if type(value) == "boolean" then return true end
			return false, "the tap-hold reset is not a boolean"
		end,
		llm_agent_mode = function(value)
			if Agent.MODES[value] then return true end
			return false, "'" .. tostring(value) .. "' is no longer an agent mode"
		end,
		-- The manifest owns the values of this enum.
		llm_while_hotstring_tooltip = function(value)
			local entry = Manifest.find_entry_by_path(ConfigKeys.KEY.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP)
			for _, accepted in ipairs(type(entry) == "table" and entry.enum_values or {}) do
				if accepted == value then return true end
			end
			return false, "'" .. tostring(value) .. "' is not a choice for the AI prediction while a hotstring tooltip shows"
		end,
		llm_app_profile_overrides = function(value)
			local overrides, reason = AppProfileOverrides.decode(value)
			if overrides ~= nil then return true end
			return false, "the application profile overrides are unreadable (" .. tostring(reason) .. ")"
		end,
	}
	return SCALAR_VALUE_RULES
end

--- @param deps table HotstringCore, DelayRules, ConfigKeys, Agent, Manifest, AppProfileOverrides,
---   CapsWordPolicy and PauseSwitchPolicy.
--- @return table rules Flat state key -> function(value) -> fits, detail.
return function(deps)
	local ConfigKeys, CapsWordPolicy, PauseSwitchPolicy = deps.ConfigKeys, deps.CapsWordPolicy, deps.PauseSwitchPolicy
	local SCALAR_VALUE_RULES = listed_rules(deps)
	-- The CapsWord delay and delimiters follow the shared policy's rules.
	SCALAR_VALUE_RULES.caps_word_idle_timeout_seconds = function(value)
		if CapsWordPolicy.validate_idle_timeout(value) then return true end
		return false, "the CapsWord delay is not a number of seconds in the declared range (0 = never)"
	end
	-- The ChatGPT link: a web address its shared declaration admits, or "" (unset,
	-- the bindings then open the manifest default).
	SCALAR_VALUE_RULES.chatgpt_url = function(value)
		if value == "" then return true end
		local ValueCheck = require("settings.engine.value_check")
		local checked = ValueCheck.check_value(ValueCheck.declaration(ConfigKeys.KEY.SHORTCUTS_CHATGPT_URL), value)
		if checked.ok then return true end
		return false, string.format("the value is refused by its shared declaration (%s)", checked.reason)
	end
	-- The pause and resume layouts are layout ids or "" (no change), by the
	-- shared policy; a legacy `false` from the boolean declaration is outdated.
	-- The LLM and dictionary values a hand edit or another driver can store: their shared value
	-- schema declarations, the rule the three drivers apply at load. The context
	-- length keeps its own owner, which demotes a stored value past the buffer's
	-- limit with an explicit confirmation (menu/ui/builder/state.lua).
	for state_key, schema_key in pairs({
		llm_temperature = ConfigKeys.KEY.LLM_GENERATION_TEMPERATURE,
		llm_min_words = ConfigKeys.KEY.LLM_GENERATION_MIN_WORDS,
		llm_max_words = ConfigKeys.KEY.LLM_GENERATION_MAX_WORDS,
		llm_num_predictions = ConfigKeys.KEY.LLM_PROFILES_NUM_PREDICTIONS,
		dictionary_learn_times = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_TIMES,
	}) do
		assert(SCALAR_VALUE_RULES[state_key] == nil, "a declared value has one load rule")
		SCALAR_VALUE_RULES[state_key] = function(value)
			local ValueCheck = require("settings.engine.value_check")
			local checked = ValueCheck.check_value(ValueCheck.declaration(schema_key), value)
			if checked.ok then return true end
			return false, string.format("the value is refused by its shared declaration (%s, %s..%s)",
				checked.reason, tostring(checked.min), tostring(checked.max))
		end
	end
	SCALAR_VALUE_RULES.layout_on_pause = PauseSwitchPolicy.valid_target
	SCALAR_VALUE_RULES.layout_on_resume = PauseSwitchPolicy.valid_target
	SCALAR_VALUE_RULES.caps_word_terminators = function(value)
		local valid, reason = CapsWordPolicy.validate_terminators(value)
		if valid then return true end
		return false, "the CapsWord delimiters are not distinct catalogue keys (" .. tostring(reason) .. ")"
	end

	return SCALAR_VALUE_RULES
end
