--- tap_hold/ui/delay_prompts.lua

--- ==============================================================================
--- MODULE: Tap-Hold Delay Prompts (Linux)
--- DESCRIPTION:
--- Asks for the tap-hold delays the tray lets a person type: a key's own delay,
--- the global one, and how long a one-shot modifier waits. Each answer goes
--- through the shared value check, then through the tap-hold writer under the
--- edit guard taken when the prompt opened.
--- ==============================================================================

local M = {}

local Dialogs = require("menu.ui.builder.dialogs")
local Logger = require("core.logger.engine.shim")
local ValueCheck = require("settings.engine.value_check")

local prompt_text_async, show_error, plain_markup = Dialogs.prompt_text_async, Dialogs.show_error, Dialogs.plain_markup

local LOG = "tap_hold.ui.delay_prompts"

--- Reads typed text through the shared value check. A refusal is logged and
--- shown with the localized text naming the accepted range, and nothing is
--- written.
--- A blank answer resets the setting to `default` (maintainer decision PCK-13);
--- an override passes ValueCheck.INHERIT and gets it back for a blank answer.
--- @param key string Declaration of the shared value schema.
--- @param text string What the person typed.
--- @param default any The setting's default, in the stored unit, or ValueCheck.INHERIT.
--- @return any|nil value The value in the stored unit, nil when refused.
local function read_typed(key, text, default)
	local result = ValueCheck.parse_entry(ValueCheck.declaration(key), text, default)
	if result.ok and result.inherit then return ValueCheck.INHERIT end
	if result.ok then return result.value end
	Logger.warn(LOG, "Typed value '%s' for %s refused (%s).", tostring(text), key, result.reason)
	show_error(plain_markup(ValueCheck.refusal_text(key, result, i18n_safe)), i18n_safe("dialog.value_check.title"))
	return nil
end

--- The prompts of one build of the tap-hold submenu.
--- @param edit_guard function(setter name) -> guard, setter of the tap-hold writer; nil when no edit may start.
--- @param changed function(committed) Refreshes the menu, or says that the save failed.
--- @return table prompts { key, global, one_shot }
function M.new(edit_guard, changed)
	local prompts = {}

	--- Commits a typed delay once its asynchronous prompt answers: the guard is
	--- asked again, since the configuration may have moved while the dialog was
	--- open, and the menu follows the outcome.
	--- @param guard function The edit guard captured when the prompt opened.
	--- @param write function Calls the setter with the guard; returns its receipt.
	--- @return boolean committed
	local function commit_typed(guard, write)
		if guard() ~= true then changed(false); return false end
		local call_ok, persisted = pcall(write)
		local committed = call_ok and persisted == true
		changed(committed)
		return committed
	end

	--- Asks for a key's own delay, in milliseconds. A blank answer removes it,
	--- so the global delay the hint names applies again (maintainer decision
	--- of 2026-11-22, PCK-13 for overrides); the setter takes nil for that.
	--- The prompt is asynchronous: the daemon keeps reading the keyboard, so the
	--- emulation and the hotstrings type in it like in any window.
	--- @return boolean opened
	function prompts.key(key_id, current_ms, global_ms)
		local guard, setter = edit_guard("set_threshold")
		if not guard then changed(false); return false end
		return prompt_text_async(i18n_safe("menu.tapholds.key_tap_delay_dialog_title"),
			string.format(i18n_safe("menu.tapholds.key_tap_delay_dialog_prompt"), global_ms),
			tostring(current_ms), function(value)
				if value == nil then return nil end
				local seconds = read_typed(ValueCheck.KEY.TAP_HOLD_KEYS_ANY_TIME_ACTIVATION_SECONDS, value, ValueCheck.INHERIT)
				if seconds == nil then return false end
				if rawequal(seconds, ValueCheck.INHERIT) then seconds = nil end
				return commit_typed(guard, function() return setter(key_id, seconds, guard) end)
			end) == true
	end

	--- Asks for the GLOBAL delay, in milliseconds: the delay of every key that has
	--- none of its own. A key with a delay of its own keeps it.
	function prompts.global(current_ms)
		local guard, setter = edit_guard("set_global_threshold")
		if not guard then changed(false); return false end
		local default_ms = math.floor(require("tap_hold.engine.loader").GLOBAL_DEFAULT_SECONDS * 1000 + 0.5)
		return prompt_text_async(i18n_safe("menu.tapholds.tap_hold_dialog_title"),
			string.format(i18n_safe("menu.tapholds.tap_hold_dialog_prompt"), default_ms),
			tostring(current_ms), function(value)
				if value == nil then return nil end
				local seconds = read_typed(ValueCheck.KEY.TAP_HOLD_TIME_ACTIVATION_SECONDS, value,
					require("tap_hold.engine.loader").GLOBAL_DEFAULT_SECONDS)
				if seconds == nil then return false end
				return commit_typed(guard, function() return setter(seconds, guard) end)
			end) == true
	end

	--- Asks how long a one-shot modifier waits for its key, in milliseconds
	--- (macOS's sticky delay row): 0 (no time limit) or a positive whole
	--- number, live once written. A negative or fractional answer is refused.
	function prompts.one_shot(current_ms)
		local guard, setter = edit_guard("set_one_shot_timeout_ms")
		if not guard then changed(false); return false end
		return prompt_text_async(i18n_safe("menu.tapholds.sticky_dialog_title"),
			i18n_safe("menu.tapholds.sticky_dialog_prompt"), tostring(current_ms), function(value)
				if value == nil then return nil end
				-- The shared value check names the accepted range in its refusal.
				local ms = read_typed(ValueCheck.KEY.TAP_HOLDS_STICKY_TIMEOUT_MS, value,
					require("menu.engine.manifest_reader").default_for(require("settings._generated.keys").KEY.TAP_HOLDS_STICKY_TIMEOUT_MS))
				if ms == nil then return false end
				return commit_typed(guard, function() return setter(ms, guard) end)
			end) == true
	end

	return prompts
end

return M
