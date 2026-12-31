--- shortcuts/ui/menu/utils.lua

--- ==============================================================================
--- MODULE: Menu Shortcut Utils
--- DESCRIPTION:
--- Provides shared helpers to parse, normalize, display, and prompt keyboard
--- shortcuts from menu modules.
--- ============================================================================== 

local M = {}
local hs     = hs
local dialog = require("core.ui.engine.dialog_util")
local i18n   = require("core.i18n.engine.i18n")
local Logger = require("core.logger.engine.logger")
local SendInput = require("platform.input.send_input")
local NativePresentation = require("menu.engine.native_presentation")
local TextUtils = require("core.text.engine.utils_core")
local PrepareNativePresentation, NativePresentationTitle = NativePresentation.prepare, NativePresentation.title

local LOG = "menu.shortcut_utils"





-- ====================================
-- ====================================
-- ======= 1/ Constants & State =======
-- ====================================
-- ====================================

local VALID_MODS = {
	cmd = true,
	alt = true,
	ctrl = true,
	shift = true,
}

local MOD_BEFORE = require("menu.engine.row_order").comparator("menu_chord_modifiers")

local function sort_modifiers(mods)
	table.sort(mods, MOD_BEFORE)
end





-- =======================================
-- =======================================
-- ======= 2/ Parsing & Formatting =======
-- =======================================
-- =======================================

--- Normalizes a shortcut definition into a validated table.
--- @param mods table|nil Modifier keys.
--- @param key string|nil Trigger key.
--- @param default_mods table|nil Default modifiers if none are provided.
--- @return table|nil Normalized shortcut table or nil when invalid.
function M.normalize_shortcut(mods, key, default_mods)
	if type(key) ~= "string" then return nil end
	local clean_key = TextUtils.trim(key)
	if clean_key == "" then return nil end

	local seen = {}
	local out_mods = {}
	for _, m in ipairs(type(mods) == "table" and mods or {}) do
		local mod = TextUtils.trim(tostring(m):lower())
		if mod == "option" then mod = "alt" end
		if mod == "control" then mod = "ctrl" end
		if VALID_MODS[mod] and not seen[mod] then
			seen[mod] = true
			table.insert(out_mods, mod)
		end
	end

	if #out_mods == 0 and type(default_mods) == "table" then
		for _, dm in ipairs(default_mods) do
			local m = tostring(dm):lower()
			if VALID_MODS[m] and not seen[m] then
				seen[m] = true
				table.insert(out_mods, m)
			end
		end
	end

	if #out_mods == 0 then return nil end
	sort_modifiers(out_mods)
	return { mods = out_mods, key = clean_key:lower() }
end

--- Parses a raw input string to a normalized shortcut definition.
--- @param raw string Raw value from text prompt.
--- @param default_mods table|nil Default modifiers if none are provided.
--- @return table|nil Parsed shortcut.
function M.parse_shortcut_input(raw, default_mods)
	if type(raw) ~= "string" then return nil end
	local normalized = TextUtils.trim(raw):lower()
	if normalized == "" then return nil end

	local parts = {}
	for part in (normalized .. "+"):gmatch("(.-)%+") do
		part = TextUtils.trim(part)
		if part == "" then return nil end
		table.insert(parts, part)
	end
	if #parts < 1 then return nil end

	local key = parts[#parts]
	local mods = {}
	for i = 1, #parts - 1 do
		local mod = parts[i]
		if mod ~= "option" and mod ~= "control" and not VALID_MODS[mod] then return nil end
		table.insert(mods, mod)
	end
	return M.normalize_shortcut(mods, key, default_mods)
end

--- Copies a dense modifier list before formatting untrusted saved shortcuts.
--- @param mods any Persisted modifier array, or nil.
--- @return table|nil copy Nil when the saved array is malformed.
local function formatting_modifiers(mods)
	if mods == nil then return {} end
	if type(mods) ~= "table" then return nil end
	local count, length, copy = 0, #mods, {}
	for index, value in pairs(mods) do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > length
			or type(value) ~= "string" then return nil end
		count = count + 1
		copy[index] = value
	end
	if count ~= length then return nil end
	return copy
end

--- Converts a shortcut table to a config-friendly string.
--- @param sc table|nil Shortcut definition.
--- @return string String representation for input fields.
function M.shortcut_to_config_string(sc)
	if type(sc) ~= "table" then return "" end
	local values = formatting_modifiers(sc.mods)
	if not values then return "" end
	local mods = table.concat(values, "+")
	local key = type(sc.key) == "string" and sc.key or ""
	if mods ~= "" and key ~= "" then return mods .. "+" .. key end
	if key ~= "" then return key end
	return ""
end

--- Converts a shortcut table to a readable label for menu entries.
--- @param sc table|nil Shortcut definition.
--- @param none_label string|nil Label when shortcut is disabled.
--- @return string Display label.
function M.shortcut_to_label(sc, none_label)
	-- `common.none`, not a French word written here: this is a menu label, and the
	-- other two drivers already read that key for the same row (Windows in
	-- menu_settings.ahk, Linux in menu/ui/builder/builder.lua). A literal is a translation of
	-- exactly one of the twenty-one languages the menu is drawn in.
	if type(sc) ~= "table" then return none_label or i18n.get("common.none") end
	local ordered_mods = formatting_modifiers(sc.mods)
	if not ordered_mods or type(sc.key) ~= "string" then return none_label or i18n.get("common.none") end
	sort_modifiers(ordered_mods)

	local mods_cap = {}
	for _, m in ipairs(ordered_mods) do
		table.insert(mods_cap, m:sub(1, 1):upper() .. m:sub(2))
	end

	local mods_str = table.concat(mods_cap, " + ")
	local key_str = string.upper(sc.key or "")
	if key_str == "" then return none_label or i18n.get("common.none") end
	return (mods_str ~= "" and (mods_str .. " + ") or "") .. key_str
end





-- ==================================
-- ==================================
-- ======= 3/ Prompt Helpers ========
-- ==================================
-- ==================================

--- Invokes a shortcut mutation and reports only literal committed success.
--- @param callback function Shortcut transaction callback.
--- @param ... any Callback arguments.
--- @return boolean committed
local function apply_prompt_update(callback, ...)
	local ok, result = xpcall(callback, debug.traceback, ...)
	if not ok then
		Logger.error(LOG, "Shortcut prompt update raised: %s.", tostring(result))
		return false
	end
	if result ~= true then
		Logger.error(LOG, "Shortcut prompt update did not commit: %s.", tostring(result))
		return false
	end
	return true
end

--- Returns presentation refusal for the exact runtime-intercepted native route.
--- Syntax and storage acceptance remain owned by the existing parameter parser.
--- @param value any Existing or proposed private parameter scalar.
--- @return string|nil reason Existing translated native-runner availability reason.
function M.program_assignment_reason(value)
	local checked, reserved = pcall(function()
		local parsed = require("settings.engine.program_parameter").parse(value, "posix")
		if not parsed then return false end
		local Native = require("shortcuts.adapters.apple_shortcuts_native")
		return Native.is_chosen_program(parsed.executable, parsed.arguments)
	end)
	if not checked or reserved ~= false then
		return i18n.get("platform_reason.program_runner_unavailable")
	end
	return nil
end

--- Delegates a program edit to the session's existing writer-fenced owner.
--- @param gestures table Gestures facade.
--- @param binding string Canonical binding identifier.
--- @param action string Action identifier.
--- @param value string Validated parameter scalar.
--- @param mutation table Assignment read, apply and restore ports.
--- @param transaction function Session program transaction entry point.
--- @return boolean committed
function M.commit_action_parameter(gestures, binding, action, value, mutation, transaction)
	local reason = action == "run_program" and M.program_assignment_reason(value) or nil
	if reason then
		pcall(dialog.block_alert, i18n.get("dialog.gestures.param_error_title"),
			reason, i18n.get("button.ok"), nil, "warning")
		return false
	end
	if type(transaction) ~= "function" then
		Logger.error(LOG, "Private program edit refused because its transaction owner is unavailable.")
		return false
	end
	local called, committed = pcall(transaction, binding, action, value, mutation)
	if not called or committed ~= true then
		Logger.error(LOG, "Private program edit was not acknowledged.")
		return false
	end
	return true
end

--- Opens a standard shortcut prompt and returns parsed output via callback.
--- @param opts table Prompt options.
--- @return boolean True only when the update callback committed.
function M.prompt_shortcut(opts)
	if type(opts) ~= "table" or type(opts.on_apply) ~= "function" then return false end

	local receipt, title
	if opts.native_presentation_id ~= nil then
		if opts.title ~= nil then return false end
		receipt = PrepareNativePresentation(opts.native_presentation_id, "dialog")
		title = receipt and NativePresentationTitle(receipt) or nil
		if title == nil then return false end
	else
		title = type(opts.title) == "string" and opts.title or i18n.get("shortcuts.shortcut_label")
	end
	local message = type(opts.message) == "string"
		and opts.message
		or i18n.get("shortcuts.shortcut_format_hint")

	local current = M.shortcut_to_config_string(opts.current_shortcut)
	local prompt = dialog.text_prompt
	local cancel_label = i18n.get("common.cancel")
	local ok_label = i18n.get("button.ok")
	if receipt ~= nil then
		title = NativePresentationTitle(receipt)
		if title == nil then return false end
	end
	local ok_prompt, button, raw = pcall(prompt, title, message, current, ok_label, cancel_label)
	if not ok_prompt or button ~= ok_label or type(raw) ~= "string" then return false end

	local cleaned = TextUtils.trim(raw)
	if cleaned == "" then
		return apply_prompt_update(opts.on_apply, nil, nil)
	end

	local parsed = M.parse_shortcut_input(cleaned, opts.default_mods)
	if parsed then
		return apply_prompt_update(opts.on_apply, parsed.mods, parsed.key)
	end

	pcall(dialog.block_alert, i18n.get("shortcut_utils.format_invalid"), i18n.get("shortcut_utils.format_hint"), i18n.get("button.ok"))
	return false
end





-- ==============================================
-- ==============================================
-- ======= 5/ Parameterized Action Prompt =======
-- ==============================================
-- ==============================================

--- Builds the "Configure <action>" dialog title from its translated template.
---
--- The substitution is done on plain indices rather than with gsub: an action
--- label may contain a `%`, which gsub reads as a capture reference in the
--- REPLACEMENT string and would raise "invalid use of '%'".
--- @param label string The human-readable action label.
--- @return string The localised title.
function M.action_parameter_title(label)
	local template = i18n.get("dialog.gestures.param_title")
	local at = template:find("{1}", 1, true)
	if not at then return template .. " " .. tostring(label) end
	return template:sub(1, at - 1) .. tostring(label) .. template:sub(at + 3)
end

--- Asks for a screen action's vision parameter as the action picker page does:
--- the backend picked from a list, then the optional model typed with the
--- backend's default shown. A typed entry used to print every backend on its own
--- line, about forty with the API catalogue.
--- @param gestures table The gestures facade (llm_vision_choices).
--- @param title string The prompt's title.
--- @param prior string The value shown first.
--- @return string|nil value Nil when the user cancelled.
function M.ask_vision_parameter(gestures, title, prior)
	local Vision = require("ai.engine.prediction.vision")
	local choices = gestures.llm_vision_choices()
	local parsed = type(prior) == "string" and Vision.parse(prior) or nil
	local labels, ordered = {}, {}
	-- The stored backend first: dialog_util.choose preselects its first choice.
	for _, choice in ipairs(choices) do
		if parsed and choice.value == parsed.backend then table.insert(ordered, 1, choice) else ordered[#ordered + 1] = choice end
	end
	for index, choice in ipairs(ordered) do labels[index] = choice.label end
	local save_btn, cancel_btn = i18n.get("button.save"), i18n.get("button.cancel")
	local picked = dialog.choose(title, i18n.get("dialog.action_picker.vision_provider_label"), labels,
		cancel_btn, save_btn)
	if picked == nil then return nil end
	local chosen = ordered[picked]
	local default_model = chosen.defaultModel or ""
	local hint = default_model ~= ""
		and i18n.get("dialog.action_picker.vision_model_default"):gsub("{1}", function() return default_model end)
		or i18n.get("dialog.action_picker.vision_model_required")
	local initial = parsed and parsed.backend == chosen.value and parsed.model or ""
	local prompt_ok, button, typed = pcall(dialog.text_prompt, title,
		i18n.get("dialog.action_picker.vision_model_label") .. "\n" .. hint, initial, save_btn, cancel_btn)
	if not prompt_ok or button ~= save_btn then return nil end
	return Vision.compose_parameter(chosen.value, typed, default_model)
end

--- Asks the user to choose one option of a closed set, the stored one first
--- (dialog.choose preselects its first choice).
--- @param title string The prompt's title.
--- @param question_key string Locale key of the question.
--- @param options table Array of { value, key } (key: the option's locale key).
--- @param prior string|nil The stored value.
--- @return string|nil value Nil when the user cancelled.
local function choose_option(title, question_key, options, prior)
	local ordered, labels = {}, {}
	for _, option in ipairs(options) do
		if option.value == prior then table.insert(ordered, 1, option) else ordered[#ordered + 1] = option end
	end
	for index, option in ipairs(ordered) do labels[index] = i18n.get(option.key) end
	local picked = dialog.choose(title, i18n.get(question_key), labels, i18n.get("button.cancel"), i18n.get("button.save"))
	return picked and ordered[picked].value or nil
end

-- The output choices of run_command and run_apple_shortcut.
local OUTPUT_OPTIONS = {
	{ value = "none", key = "dialog.gestures.param_output_none" },
	{ value = "type", key = "dialog.gestures.param_output_type" },
	{ value = "copy", key = "dialog.gestures.param_output_copy" },
}

--- Asks for a run_command value: the command typed, then how it runs and, for
--- a hidden run, what its output does. An invalid command is returned as typed
--- so the caller's validator refuses it with the parameter's own error.
--- @param gestures table The gestures facade (parameter_prompt).
--- @param action string The action being configured.
--- @param title string The prompt's title.
--- @param prior string The stored value.
--- @return string|nil value Nil when the user cancelled.
function M.ask_command_parameter(gestures, action, title, prior)
	local UserActionParameter = require("shortcuts.engine.actions.user_action_parameter")
	local stored = UserActionParameter.parse("command", prior) or {}
	local save_btn = i18n.get("button.save")
	local prompt_ok, button, typed = pcall(dialog.text_prompt, title, gestures.parameter_prompt(action),
		stored.command or "", save_btn, i18n.get("button.cancel"))
	if not prompt_ok or button ~= save_btn or type(typed) ~= "string" then return nil end
	local mode = choose_option(title, "dialog.gestures.param_command_mode", {
		{ value = "hidden", key = "dialog.gestures.param_command_mode_hidden" },
		{ value = "terminal", key = "dialog.gestures.param_command_mode_terminal" },
	}, stored.mode)
	if not mode then return nil end
	local output = "none"
	if mode == "hidden" then
		output = choose_option(title, "dialog.gestures.param_output", OUTPUT_OPTIONS, stored.output)
		if not output then return nil end
	end
	local fields = { command = typed, mode = mode, output = output }
	return UserActionParameter.encode("command", fields) or UserActionParameter.spell("command", fields)
end

--- Asks for a run_apple_shortcut value: one shortcut of the library, then
--- whether it receives the selection and what its output does.
--- @param gestures table The gestures facade (parameter_prompt).
--- @param action string The action being configured.
--- @param title string The prompt's title.
--- @param prior string The stored value.
--- @return string|nil value Nil when the user cancelled or nothing can be listed.
function M.ask_apple_shortcut_parameter(gestures, action, title, prior)
	local UserActionParameter = require("shortcuts.engine.actions.user_action_parameter")
	local stored = UserActionParameter.parse("apple_shortcut", prior) or {}
	local rows, reason = require("shortcuts.adapters.apple_shortcuts_cli").list_blocking()
	if not rows or #rows == 0 then
		Logger.warn(LOG, "The Shortcuts library could not be listed for an editor: %s.", tostring(reason or "empty"))
		pcall(dialog.block_alert, i18n.get("dialog.gestures.param_error_title"),
			i18n.get(rows and "dialog.gestures.param_shortcuts_empty" or "user_actions.shortcuts_unavailable"),
			i18n.get("button.ok"), nil, "warning")
		return nil
	end
	local ordered, labels = {}, {}
	for _, row in ipairs(rows) do
		if row.id == stored.id then table.insert(ordered, 1, row) else ordered[#ordered + 1] = row end
	end
	for index, row in ipairs(ordered) do labels[index] = row.name end
	local picked = dialog.choose(title, gestures.parameter_prompt(action), labels,
		i18n.get("button.cancel"), i18n.get("button.save"))
	if not picked then return nil end
	local input = choose_option(title, "dialog.gestures.param_shortcut_input", {
		{ value = "none", key = "dialog.gestures.param_output_none" },
		{ value = "selection", key = "dialog.gestures.param_shortcut_input_selection" },
	}, stored.input)
	if not input then return nil end
	local output = choose_option(title, "dialog.gestures.param_output", OUTPUT_OPTIONS, stored.output)
	if not output then return nil end
	local fields = { id = ordered[picked].id, name = ordered[picked].name, input = input, output = output }
	return UserActionParameter.encode("apple_shortcut", fields) or UserActionParameter.spell("apple_shortcut", fields)
end

--- Asks the user to choose one listed value by its label, the stored one first
--- (dialog.choose preselects its first choice).
--- @param title string The prompt's title.
--- @param question string The question, already in the user's language.
--- @param choices table Array of { value, label }.
--- @param prior string|nil The stored value.
--- @return string|nil value Nil when the user canceled.
local function choose_by_label(title, question, choices, prior)
	local ordered, labels = {}, {}
	for _, choice in ipairs(choices) do
		if choice.value == prior then table.insert(ordered, 1, choice) else ordered[#ordered + 1] = choice end
	end
	for index, choice in ipairs(ordered) do labels[index] = choice.label end
	local picked = dialog.choose(title, question, labels, i18n.get("button.cancel"), i18n.get("button.save"))
	return picked and ordered[picked].value or nil
end

--- Asks for a run_workflow value: one of the user's workflows, by name.
--- @param gestures table The gestures facade (parameter_prompt).
--- @param action string The action being configured.
--- @param title string The prompt's title.
--- @param prior string|nil The stored workflow id.
--- @param workflows table|nil The workflow owner (tests).
--- @return string|nil value The workflow id; nil when cancelled or none exists.
function M.ask_workflow_parameter(gestures, action, title, prior, workflows)
	workflows = workflows or require("shortcuts.engine.workflows")
	local choices = workflows.choices()
	if choices == nil then return nil end
	if #choices == 0 then
		Logger.info(LOG, "No workflow to assign: the user has none yet.")
		pcall(dialog.block_alert, i18n.get("dialog.gestures.param_error_title"), i18n.get("workflows.none_defined"),
			i18n.get("button.ok"), nil, "informational")
		return nil
	end
	return choose_by_label(title, gestures.parameter_prompt(action), choices, prior)
end

--- Asks for an emulated_layout_choose value: a layout of the menu, by name.
--- @param gestures table The gestures facade (parameter_prompt).
--- @param action string The action being configured.
--- @param title string The prompt's title.
--- @param prior string|nil The stored layout id.
--- @return string|nil value The layout id; nil when canceled.
local function ask_emulated_layout_parameter(gestures, action, title, prior)
	return choose_by_label(title, gestures.parameter_prompt(action),
		require("layouts.engine.emulation.switch").choices(), prior)
end

--- Asks for a menu_command parameter: a row of the published tray, listed by
--- its menu path in tray order, then for a check, toggle or feature row
--- whether to turn it on, off or toggle it (menu/engine/item_ref.lua).
--- @param gestures table The gestures facade.
--- @param action string The action being configured.
--- @param title string The prompt's title.
--- @param prior string|nil The stored reference.
--- @return string|nil value The reference; nil when cancelled.
function M.ask_menu_item_parameter(gestures, action, title, prior)
	local Ref = require("menu.engine.item_ref")
	local rows = require("gestures.engine.actions").menu_item_rows()
	if #rows == 0 then
		Logger.warn(LOG, "No menu row to assign: the tray menu is not built.")
		return nil
	end
	local base = type(prior) == "string" and (prior:gsub(":%a+$", "")) or nil
	local ordered, labels = {}, {}
	for _, row in ipairs(rows) do
		if row.value == base then table.insert(ordered, 1, row) else ordered[#ordered + 1] = row end
	end
	for index, row in ipairs(ordered) do labels[index] = row.label end
	local picked = dialog.choose(title, gestures.parameter_prompt(action), labels,
		i18n.get("button.cancel"), i18n.get("button.save"))
	if not picked then return nil end
	local row = ordered[picked]
	if not Ref.SWITCH_TYPES[row.type] then return row.value end
	local modes, mode_labels = { "on", "off", "toggle" }, {}
	for index, mode in ipairs(modes) do mode_labels[index] = i18n.get("menu_command.mode." .. mode) end
	local template = i18n.get("dialog.gestures.param_menu_mode")
	local at = template:find("{1}", 1, true)
	local question = at and template:sub(1, at - 1) .. row.label .. template:sub(at + 3) or template
	local mode = dialog.choose(title, question, mode_labels, i18n.get("button.cancel"), i18n.get("button.save"))
	if not mode then return nil end
	return row.value .. ":" .. modes[mode]
end

--- Asks for one parameter value the way its kind is chosen: an application is
--- picked in the /Applications chooser, a vision backend in a list, every other
--- kind is typed.
--- run_command, open_path, run_apple_shortcut and run_workflow have their own editors.
--- @param gestures table The gestures facade.
--- @param action string The action being configured.
--- @param spec string Its parameter kind.
--- @param title string The prompt's title.
--- @param prior string The value shown first.
--- @return string|nil value Nil when the user cancelled.
function M.ask_parameter_value(gestures, action, spec, title, prior)
	if spec == "llm_vision" then return M.ask_vision_parameter(gestures, title, prior) end
	local prompt = gestures.parameter_prompt(action)
	if spec == "app" then
		return dialog.choose_application(prompt, title)
	end
	if spec == "path" then
		local stored = require("shortcuts.engine.actions.user_action_parameter").parse("path", prior)
		return dialog.choose_path(prompt, title, stored and stored.path or nil)
	end
	if spec == "command" then return M.ask_command_parameter(gestures, action, title, prior) end
	if spec == "apple_shortcut" then return M.ask_apple_shortcut_parameter(gestures, action, title, prior) end
	if spec == "workflow" then return M.ask_workflow_parameter(gestures, action, title, prior) end
	if spec == "menu_item" then return M.ask_menu_item_parameter(gestures, action, title, prior) end
	if spec == "emulated_layout" then return ask_emulated_layout_parameter(gestures, action, title, prior) end
	local save_btn = i18n.get("button.save")
	local prompt_ok, button, typed = pcall(dialog.text_prompt,
		title, prompt, prior, save_btn, i18n.get("button.cancel"))
	if not prompt_ok or button ~= save_btn then return nil end
	if spec == "llm_language" and (type(typed) ~= "string" or typed:match("^%s*$")) then return nil end
	local reason = action == "run_program" and spec == "program"
		and M.program_assignment_reason(typed) or nil
	if reason then
		pcall(dialog.block_alert, i18n.get("dialog.gestures.param_error_title"),
			reason, i18n.get("button.ok"), nil, "warning")
		return nil
	end
	return typed
end

--- Prompts for an action's required parameter and stores it against `binding`.
---
--- Some actions (open_url, search_web) carry no useful behaviour without a value:
--- their handlers read get_action_parameter(binding, action) and silently do
--- nothing when it is empty. Any menu that can assign such an action must collect
--- the value first, or it hands the user a binding that looks configured and does
--- nothing when pressed.
---
--- Parameters are keyed by (binding, action), so `binding` can be a gesture slot
--- or a script-control key name — the storage does not care which.
---
--- @param gestures table The gestures actions module (parameter storage owner).
--- @param binding string The binding the parameter belongs to.
--- @param action string The action being configured.
--- @param spec string The parameter spec ("search_url" or a plain link).
--- @param picked string|nil A value the action picker's own editor collected: it
---   is stored without a prompt when it validates, and prefills the prompt when
---   it does not.
--- @param mutation table|nil Program assignment ports for the session transaction.
--- @param transaction function|nil Session program transaction entry point.
--- @return boolean True when a valid value was stored and the optional transaction committed.
local function prompt_action_parameter(gestures, binding, action, spec, picked, mutation, transaction)
	if type(gestures) ~= "table" or type(spec) ~= "string" then return false end

	local label  = (type(gestures.get_action_label) == "function" and gestures.get_action_label(action)) or action
	local prior  = (type(gestures.get_action_parameter) == "function" and gestures.get_action_parameter(binding, action)) or ""

	-- Loop until the value validates or the user cancels: accepting an invalid one
	-- would store a parameter the action's own validator later rejects, which is
	-- the silent no-op this prompt exists to prevent. The prompt and its refusal
	-- text belong to the parameter kind; the gestures module owns them.
	local title    = M.action_parameter_title(label)
	local value    = type(picked) == "string" and picked or nil

	while true do
		if value == nil then
			value = M.ask_parameter_value(gestures, action, spec, title, prior)
			if value == nil then return false end
		end
		if type(gestures.validate_action_parameter) == "function"
			and gestures.validate_action_parameter(action, value) then
			if spec == "program" or mutation ~= nil or transaction ~= nil then
				return M.commit_action_parameter(gestures, binding, action, value, mutation, transaction)
			end
			return apply_prompt_update(gestures.set_action_parameter,
				binding, action, value)
		end
		pcall(dialog.block_alert, i18n.get("dialog.gestures.param_error_title"),
			gestures.parameter_error(action), i18n.get("button.ok"), nil, "warning")
		prior = value or prior
		value = nil
	end
end

--- Prompts and contains private program provider failures without logging values.
--- @param gestures table Gestures facade.
--- @param binding string Canonical binding identifier.
--- @param action string Action identifier.
--- @param spec string Parameter kind.
--- @param picked string|nil Picker editor value.
--- @param mutation table|nil Program assignment ports.
--- @param transaction function|nil Session program transaction entry point.
--- @return boolean committed
function M.prompt_action_parameter(gestures, binding, action, spec, picked, mutation, transaction)
	if spec ~= "program" then return prompt_action_parameter(gestures, binding, action, spec, picked, mutation, transaction) end
	local called, committed = pcall(prompt_action_parameter, gestures, binding, action, spec, picked, mutation, transaction)
	if not called then
		Logger.error(LOG, "Private program parameter prompt was refused by its provider.")
		return false
	end
	return committed == true
end

--- Greys the picker rows whose catalogue requirement is proven absent: an
--- action that needs the AI ("ai:on" in common/shortcuts/data/actions/actions.toml,
--- the agent's manual actions) stays visible and greyed, with the AI-off hint
--- (dialog.action_picker.requires_ai) as its reason, while the AI is switched
--- off. Read at each open, so switching the AI on offers them again without a
--- reload.
--- @param items table Picker items, marked in place.
local function mark_ai_requirements(items)
	if not require("shortcuts.engine.ai_actions").off() then return end
	local ok, Catalogue = pcall(require, "_generated.action_catalogue")
	if not ok or type(Catalogue) ~= "table" or type(Catalogue.actions) ~= "table" then return end
	for _, item in ipairs(items) do
		local meta = item.type == "action" and Catalogue.actions[item.id] or nil
		for _, token in ipairs(meta and meta.requires or {}) do
			if token == "ai:on" then
				item.disabled = true
				item.hint = i18n.get("dialog.action_picker.requires_ai")
			end
		end
	end
end

-- What picker_parameter_fields reads from the gestures facade.
local PICKER_EDITOR_FACADE = {
	"get_action_parameter_spec", "get_action_parameter", "parameter_prompt", "parameter_error", "send_vocabulary",
	"llm_prompt_choices", "llm_prompt_default_count", "llm_vision_choices",
}

--- Readies picker items for the picker's own parameter editor: each action with
--- a parameter is marked with its kind and the value `binding` holds for it, so
--- the page can reopen the current one ("edit the current action"). The page
--- edits a text, a key, a shortcut, a prompt choice, a vision backend and a
--- program itself; for any other kind it confirms without a value and the native
--- prompt asks for it. The returned fields give the page the send-input
--- vocabulary, the prompt profiles, the AI menu's prediction count, the vision
--- backends and the same prompts and refusals as the native prompt.
--- @param gestures table The gestures facade.
--- @param items table Picker items, marked in place.
--- @param binding string|nil The binding the pick is for; nil marks no value.
--- @return table { send_vocabulary, parameter_strings, prompt_choices, default_count,
---   vision_choices, edit_current_label }, the options ActionPicker.open reads; empty, with an error
---   logged, when the facade lacks what the editor needs, and every value is then
---   asked by the native prompt.
function M.picker_parameter_fields(gestures, items, binding)
	mark_ai_requirements(items)
	for _, name in ipairs(PICKER_EDITOR_FACADE) do
		if type(gestures) ~= "table" or type(gestures[name]) ~= "function" then
			Logger.error(LOG, "The gestures facade has no %s — the picker cannot edit a value.", name)
			return {}
		end
	end
	local prompts, errors = {}, {}
	for _, item in ipairs(items) do
		local kind = item.type == "action" and gestures.get_action_parameter_spec(item.id) or nil
		if kind then
			if kind == "program" then
				local ready_ok, ready = pcall(function()
					return require("gestures.engine.actions_aux_owner").program_available() == true
						and type(gestures.program_admission_available) == "function"
						and gestures.program_admission_available() == true
						and type(gestures.program_binding_supported) == "function"
						and gestures.program_binding_supported(binding) == true
				end)
				if not ready_ok or ready ~= true then
					item.disabled = true
					item.hint = i18n.get("platform_reason.program_runner_unavailable")
				end
			end
			item.parameter = kind
			item.parameterValue = binding and gestures.get_action_parameter(binding, item.id) or ""
			if kind == "program" and item.id == "run_program" then
				item.hint = M.program_assignment_reason(item.parameterValue) or item.hint
			end
			if SendInput.KINDS[kind] or kind == "llm_prompt" or kind == "llm_vision" or kind == "program" then
				prompts[kind] = gestures.parameter_prompt(item.id)
				errors[kind] = gestures.parameter_error(item.id)
			end
		end
	end
	return {
		send_vocabulary = gestures.send_vocabulary(),
		prompt_choices = gestures.llm_prompt_choices(),
		default_count = gestures.llm_prompt_default_count(),
		vision_choices = gestures.llm_vision_choices(),
		edit_current_label = i18n.get("dialog.action_picker.edit_current"),
		parameter_strings = {
			save = i18n.get("button.save"),
			back = i18n.get("dialog.action_picker.back"),
			captureKey = i18n.get("dialog.action_picker.capture_key"),
			captureShortcut = i18n.get("dialog.action_picker.capture_shortcut"),
			promptLabel = i18n.get("dialog.action_picker.prompt_label"),
			countLabel = i18n.get("dialog.action_picker.count_label"),
			-- Raw: the page substitutes {1} with the count it shows
			countDefault = i18n.get("dialog.action_picker.count_default"),
			visionProviderLabel = i18n.get("dialog.action_picker.vision_provider_label"),
			visionModelLabel = i18n.get("dialog.action_picker.vision_model_label"),
			-- Raw: the page substitutes {1} with the backend's default model
			visionModelDefault = i18n.get("dialog.action_picker.vision_model_default"),
			visionModelRequired = i18n.get("dialog.action_picker.vision_model_required"),
			programExecutableLabel = i18n.get("dialog.action_picker.program_executable"),
			programArgumentsLabel = i18n.get("dialog.action_picker.program_arguments"),
			programAddLabel = i18n.get("dialog.action_picker.program_add_argument"),
			programRemoveLabel = i18n.get("dialog.action_picker.program_remove_argument"),
			prompts = prompts,
			errors = errors,
		},
	}
end

return M
