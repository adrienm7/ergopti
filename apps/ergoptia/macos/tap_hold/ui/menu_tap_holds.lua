--- tap_hold/ui/menu_tap_holds.lua

--- ==============================================================================
--- MODULE: Tap-Holds Menu
--- DESCRIPTION:
--- Provides the "Tap-Holds" submenu in the Hammerspoon menu bar: the same row,
--- name and manifest declaration Windows uses for its tap-holds. The remap
--- engine behind it (Karabiner-Elements) is an implementation detail the user
--- never sees, so no label here names it.
---
--- FEATURES & RATIONALE:
--- 1. Tap/Hold section: each key shows "Label : tap / hold" inline, under the
---    header of its hand. Which keys, in which order and under which hand is
---    the shared key catalogue's ([tap_hold.catalog]). Items are grayed out
---    while the remap engine is not initialised. A key's tap and hold rows
---    open the shared action picker (search, categories, current choice),
---    the window gestures and keyboard shortcuts use, never a submenu.
--- 2. Key combinations: the modifier chords, grouped by key, are the
---    « Combinaisons de touches » group of the Shortcuts submenu, built here
---    (M.build_key_combinations) because this engine runs them. Their own
---    first-row switch is the persisted [category_enabled] key_combinations,
---    the master of every pair, as on Windows and Linux; [mod_combos] enabled
---    covers only the chords and has no row. Each pair's three slots open the
---    same shared action picker.
--- 3. Delay pickers: configure tap/hold and sticky modifier timeouts globally.
--- 4. Changes are saved immediately and applied by an exact regeneration.
--- 5. Restore recommended / clear run the remap engine's tap_holds scope: a
---    verified backup, then the exact terminal. Only the clear asks first,
---    with a default-No question; the restore applies at once.
--- ==============================================================================

local M = {}

local Logger      = require("core.logger.engine.logger")
local LabelValue  = require("core.i18n.engine.label_value")
local ManifestMenu = require("menu.engine.manifest_menu")
local Paths       = require("core.fs.engine.paths")
local KeyCatalog  = require("tap_hold.engine.key_catalog")
local Defaults    = require("keyboard.engine.runtime.defaults")
local CombinationLabels = require("tap_hold.engine.combination_labels")
local LoneTap     = require("tap_hold.engine.lone_tap")
local Manifest    = require("menu.engine.manifest_reader")
local LOG         = "menu.tap_holds"

local i18n        = require("core.i18n.engine.i18n")
local text_utils  = require("core.text.engine.utils")
local WindowTitles = require("core.ui.engine.window_titles")
local ConfigKeys = require("settings.engine.keys")

local ValueCheck = require("settings.engine.value_check")
local TitleStatus = require("menu.ui.title_status")
local TapHoldsStatus = require("tap_hold.ui.tap_holds_status")
local Timings = require("core.timing.engine.timings")

-- The title's status dot outlives the build that painted it: the runtime turns
-- ready or fails later, so the shared watch repaints it (menu/ui/title_status.lua).
-- It keeps watching a title without a dot: the runtime can fail after a build
-- that drew none, and that failure is red even with the switch off.
local _status_watch = TitleStatus.new_watch("Tap-Holds", Timings.sec("tap_hold", "title_status_watch_ms"),
	{ keep_without_dot = true })

-- The shared value schema declarations of the delays this menu asks for.
local GLOBAL_DELAY_KEY = ValueCheck.KEY.TAP_HOLD_TIME_ACTIVATION_SECONDS
local KEY_DELAY_KEY = ValueCheck.KEY.TAP_HOLD_KEYS_ANY_TIME_ACTIVATION_SECONDS

--- Reads typed text through the shared value check. A refusal is logged and
--- shown with the localized text naming the accepted range; nothing is written.
--- A blank answer resets the setting to `default` (maintainer decision PCK-13);
--- an override passes ValueCheck.INHERIT and gets it back for a blank answer.
--- @param key string Declaration of the shared value schema.
--- @param text any What the person typed.
--- @param default any The setting's default, in the stored unit, or ValueCheck.INHERIT.
--- @return any|nil value The value in the stored unit, nil when refused.
local function read_typed(key, text, default)
	local result = ValueCheck.parse_entry(ValueCheck.declaration(key), text, default)
	if result.ok and result.inherit then return ValueCheck.INHERIT end
	if result.ok then return result.value end
	Logger.warn(LOG, "Typed value '%s' for %s refused (%s).", tostring(text), key, result.reason)
	require("core.ui.engine.dialog_util").block_alert(i18n.get("dialog.value_check.title"),
		ValueCheck.refusal_text(key, result, i18n.get), i18n.get("button.ok"))
	return nil
end

--- Milliseconds of a delay the schema stores in seconds, typed in whole ms.
--- @param seconds number
--- @return integer
local function whole_ms(seconds)
	return math.floor(seconds * 1000 + 0.5)
end




--- Builds the AppleScript for a numeric-input dialog.
---
--- Every interpolated label is i18n text from a 21-locale corpus, so it goes
--- through applescript_escape rather than Lua's %q. %q escapes for a LUA literal
--- and agrees with AppleScript only by coincidence — it diverges on control
--- characters and emits \ddd decimal escapes AppleScript cannot read. The four
--- call sites below used to carry four copies of this format string.
--- @param prompt string Dialog body text.
--- @param default_ms number Pre-filled numeric answer.
--- @param title string Window title.
--- @param btn_cancel string Cancel button label.
--- @param btn_ok string OK button label, also the default button.
--- @return string The AppleScript source.
local function delay_dialog_script(prompt, default_ms, title, btn_cancel, btn_ok)
	-- TOML numeric values may be fractional even though every setter persists an
	-- integer. Normalize at the format boundary so a hand-edited value cannot
	-- make Lua's %d conversion abort the menu callback before the dialog opens.
	local integral_default_ms = math.floor(default_ms)
	return text_utils.applescript_format(
		"display dialog \"%s\" default answer \"%d\" with title \"%s\" "
			.. "buttons {\"%s\", \"%s\"} default button \"%s\"",
		prompt, integral_default_ms, WindowTitles.compose(title), btn_cancel, btn_ok, btn_ok)
end

-- Label displayed when both tap and hold are "none"
local NONE_DISPLAY = "—"




-- =====================================
-- =====================================
-- ======= 1/ Helper Utilities =========
-- =====================================
-- =====================================

--- Requests an exact-lease regeneration without letting a menu callback throw.
--- @param karabiner table Remap facade.
--- @param source string User action label for diagnostics.
--- @return boolean accepted
local function request_regeneration(karabiner, source)
	local ok, requested_or_err = xpcall(function()
		return karabiner.regenerate()
	end, debug.traceback)
	if not ok or requested_or_err ~= true then
		Logger.error(LOG, "%s exact lease start request failed: %s.",
			tostring(source), tostring(requested_or_err))
		return false
	end
	return true
end

--- Commits one synchronous facade mutation before requesting regeneration.
--- A thrown, false, or nil setter result stops at the persistence boundary, so
--- a bulk-transaction gate cannot be bypassed by a stale menu closure.
--- @param karabiner table Remap facade.
--- @param source string User action label for diagnostics.
--- @param mutate function Synchronous mutation returning literal true on commit.
--- @param update_menu function|nil Menu refresh callback.
--- @return boolean accepted
local function commit_menu_setting(karabiner, source, mutate, update_menu)
	local call_ok, committed_or_err = xpcall(mutate, debug.traceback)
	if not call_ok or committed_or_err ~= true then
		Logger.error(LOG, "%s setting mutation failed: %s.",
			tostring(source), tostring(committed_or_err))
		return false
	end
	local accepted = request_regeneration(karabiner, source)
	if update_menu then
		local refresh_ok, refresh_err = pcall(update_menu)
		if not refresh_ok then
			Logger.error(LOG, "%s menu refresh failed: %s.",
				tostring(source), tostring(refresh_err))
		end
	end
	return accepted
end

-- The saved-edit notice for each guardian status Login Items can fix. The
-- guardian registers once per launch, so allowing an unregistered helper
-- changes nothing until ErgoptiPlus is reopened; only an approval applies at
-- once.
local SAVED_UNTIL_GUARDIAN_KEYS = {
	requires_approval = "menu.tapholds.saved_until_guardian",
	unavailable       = "menu.tapholds.saved_until_guardian_restart",
}
-- Every other wait (a failed or timed-out probe, a helper that could not be
-- launched) says nothing of the user's settings: sending them to a Login
-- Items pane where everything may already be allowed would mislead.
local SAVED_UNTIL_HELPER_KEY = "menu.tapholds.saved_until_helper"

--- Tells the user a Login Items pane did not open, as the guardian's own
--- notice does: one localized notice. A launch the system refused is already
--- logged as an error by the runner, and every error line raises a developer
--- notification of its own, so this side records the detail as a warning.
--- @param opened boolean Whether the pane opened.
--- @param detail any Opener failure detail.
local function report_login_items_opened(opened, detail)
	if opened == true then return end
	Logger.warn(LOG, "Login Items settings could not be opened: %s.", tostring(detail))
	local ok, sent_or_err = pcall(require("core.ui.engine.notifications").notify,
		i18n.get("karabiner.guardian_settings_open_failed"), nil, "error")
	if not ok or sent_or_err ~= true then
		Logger.error(LOG, "Login Items failure notice was not delivered: %s.", tostring(sent_or_err))
	end
end

--- Tells the user a bulk edit is saved but waits for the remap guardian: the
--- menu shows the new settings, yet nothing applies them until the guardian
--- is ready, and the notice says what makes it ready. When Login Items can,
--- the click opens that pane.
--- @param karabiner table Remap facade.
--- @param method_name string Facade method name, for the log.
--- @param reason string `persisted-guardian-<status>` terminal detail.
local function announce_saved_until_guardian(karabiner, method_name, reason)
	Logger.info(LOG, "Karabiner bulk command '%s' saved; its rules deploy once the guardian is ready (%s).",
		method_name, tostring(reason))
	local key = SAVED_UNTIL_GUARDIAN_KEYS[reason:match("^persisted%-guardian%-(.+)$")]
	local on_click = nil
	if key == nil then
		key = SAVED_UNTIL_HELPER_KEY
	elseif type(karabiner.open_login_items) == "function" then
		on_click = function()
			return karabiner.open_login_items(report_login_items_opened) == true
		end
	end
	local ok, sent_or_err = pcall(require("core.ui.engine.notifications").notify,
		i18n.get(key), nil, "info", on_click)
	if not ok or sent_or_err ~= true then
		Logger.error(LOG, "Saved-until-guardian notice was not delivered: %s.", tostring(sent_or_err))
	end
end

--- Runs one manifest bulk command and publishes success only after both exact
--- request acceptance and the transaction's terminal callback are true.
--- @param karabiner table Remap facade.
--- @param method_name string Facade method name.
--- @param start_message string START log message.
--- @param success_message string SUCCESS log format.
--- @param success_uses_count boolean Whether the format consumes change_count.
--- @param update_menu function|nil Menu refresh callback.
--- @param operation_arg string|nil Optional identifier passed before callback.
--- @return boolean accepted
local function run_bulk_menu_command(
	karabiner,
	method_name,
	start_message,
	success_message,
	success_uses_count,
	update_menu,
	operation_arg
)
	local operation = karabiner and karabiner[method_name]
	Logger.start(LOG, start_message)
	if type(operation) ~= "function" then
		Logger.error(LOG, "Karabiner bulk command '%s' is unavailable.", method_name)
		return false
	end

	local callback_seen = false
	local dispatching = true
	local pending_ok = false
	local pending_reason = nil
	local pending_count = 0
	local function finish(ok, reason, change_count)
		if callback_seen then
			Logger.warn(LOG, "Duplicate Karabiner bulk command '%s' callback ignored.", method_name)
			return
		end
		callback_seen = true
		if dispatching then
			pending_ok = ok == true
			pending_reason = reason
			pending_count = tonumber(change_count) or 0
			return
		end
		if ok == true then
			if success_uses_count then
				Logger.success(LOG, success_message, tonumber(change_count) or 0)
			else
				Logger.success(LOG, success_message)
			end
			if type(reason) == "string" and reason:find("^persisted%-guardian%-") then
				announce_saved_until_guardian(karabiner, method_name, reason)
			end
		else
			Logger.error(LOG, "Karabiner bulk command '%s' failed: %s.",
				method_name, tostring(reason))
		end
		if update_menu then
			local refresh_ok, refresh_err = pcall(update_menu)
			if not refresh_ok then
				Logger.error(LOG, "Karabiner menu refresh after '%s' failed: %s.",
					method_name, tostring(refresh_err))
			end
		end
	end

	local call_ok, accepted_or_err = xpcall(function()
		if operation_arg ~= nil then
			return operation(operation_arg, finish)
		end
		return operation(finish)
	end, debug.traceback)
	dispatching = false
	if not call_ok or accepted_or_err ~= true then
		-- A refusal names its cause (bulk-settings-busy, script-paused...)
		-- through the terminal it already fired; only a request that fired
		-- none falls back to the generic detail.
		local refusal = call_ok and callback_seen and pending_ok ~= true
			and pending_reason ~= nil and pending_reason or nil
		callback_seen = false
		finish(false, refusal or (call_ok and "request-refused" or accepted_or_err), 0)
		return false
	end
	if callback_seen then
		callback_seen = false
		finish(pending_ok, pending_reason, pending_count)
	end
	return true
end

-- Makes each scope backup path unique within the session.
local _scope_generation = 0

--- Applies one remap scope mode through the native transaction, at once for
--- both modes: the backup it writes first is the way back, so a clear asks no
--- question either (the maintainer's rule of 2026-09-30).
--- Each scope belongs to its native remap owner and leaves other groups alone.
--- @param karabiner table Remap facade.
--- @param mode string "recommended" or "clear".
--- @param update_menu function|nil Menu refresh callback.
--- @param scope string|nil "tap_holds" by default, or "key_combinations".
--- @return boolean accepted
local function run_scope(karabiner, mode, update_menu, scope)
	scope = scope or ConfigKeys.KEY.TAP_HOLDS
	_scope_generation = _scope_generation + 1
	local backup_path = require("settings.engine.paths").get("TapHoldConfigPath") .. "." .. scope .. "-"
		.. tostring(hs.timer.absoluteTime()) .. "-" .. _scope_generation .. ".bak"
	return run_bulk_menu_command(
		karabiner,
		"apply_scope",
		"Applying the " .. scope .. " scope (" .. mode .. ")…",
		scope .. " scope " .. mode .. " applied.",
		false,
		update_menu,
		{ scope = scope, mode = mode, backup_path = backup_path }
	)
end

--- Builds an index of action id → action definition for fast lookup.
--- @param karabiner table The karabiner module.
--- @return table Map of id → action def.
local function build_action_index(karabiner)
	local index = {}
	for _, action in ipairs(karabiner.AVAILABLE_ACTIONS) do
		index[action.id] = action
	end
	return index
end

--- Returns the short_label (or label fallback) for an action id.
--- @param action_index table id → action def map.
--- @param action_id string The action id to look up.
--- @return string Short human-readable label.
local function short_action_label(action_index, action_id)
	local def = action_index[action_id]
	if not def then return "? " .. tostring(action_id) end
	return def.short_label or def.label
end

--- The label of an action a key's tap runs, for a window that names it.
--- @param karabiner table The keyboard module.
--- @param action_id string
--- @return string
function M.action_label(karabiner, action_id)
	return short_action_label(build_action_index(karabiner), action_id)
end

--- Formats a timeout value in ms as a human-readable string.
--- @param ms number Milliseconds.
--- @return string e.g. "500 ms" or "1 s" or "1,5 s".
local function fmt_delay(ms)
	if not ms then return "?" end
	if ms < 1000 then
		return tostring(ms) .. " ms"
	elseif ms % 1000 == 0 then
		return tostring(ms // 1000) .. " s"
	else
		return (string.format("%.1f s", ms / 1000):gsub("%.", ","))
	end
end




-- =========================================
-- =========================================
-- ======= 2/ Action Pickers ================
-- =========================================
-- =========================================

-- The id of the remap catalogue's "no action" entry. The shared picker draws
-- its own row for it, so the catalogue's entry is not listed twice.
local NONE_ACTION_ID = "none"

--- Whether one catalogue action may fill a slot.
---   "tap"   — excludes actions with tappable == false (modifiers, combos, layer-hold).
---   "hold"  — only actions with holdable == true (modifiers, combos, layer-hold).
---   "combo" — every action but those no chord runs on any OS (the one-shot
---             Shift, maintainer decision of 2026-11-06), as Windows and Linux.
--- @param action table Catalogue entry.
--- @param slot string "tap", "hold" or "combo".
--- @return boolean
local function slot_accepts(action, slot)
	if slot == "hold" then return action.holdable == true end
	if slot == "tap" then return action.tappable ~= false end
	return require("tap_hold.engine.key_combinations").CHORD_REFUSED_EVERYWHERE[action.id] ~= true
end

--- Builds the shared picker's items for one slot: the remap catalogue in its
--- order, one heading per category, and the set of ids the slot accepts.
--- @param karabiner table Remap facade.
--- @param slot string "tap", "hold" or "combo".
--- @return table items, table admitted id → true, "none" included.
local function slot_picker_items(karabiner, slot)
	local items, admitted = {}, { [NONE_ACTION_ID] = true }
	local category = nil
	for _, action in ipairs(karabiner.AVAILABLE_ACTIONS or {}) do
		if action.id ~= NONE_ACTION_ID and slot_accepts(action, slot) then
			if action.category ~= category then
				category = action.category
				if type(category) == "string" and category ~= "" then
					items[#items + 1] = { type = "heading", level = 1, text = category }
				end
			end
			items[#items + 1] = { type = "action", id = action.id, label = action.label }
			admitted[action.id] = true
		end
	end
	return items, admitted
end

--- Opens the shared action picker, the window gestures and keyboard shortcuts
--- use, for one remap slot: a key's tap or hold, or one of a key pair's three
--- slots. A pick goes through the slot's own setter, then the exact
--- regeneration and the menu refresh; an id the slot does not offer, or a
--- refused setter, keeps the picker open.
--- @param karabiner table Remap facade.
--- @param target table { slot = "tap"|"hold"|"combo", id = remap key or pair id,
---   presentation_id, suffix = translated title suffix, getter, setter = facade
---   method names, field = the tap-dance slot both take after the id, or nil }.
--- @param update_menu function|nil Menu refresh callback.
--- @return boolean opened
local function open_slot_picker(karabiner, target, update_menu)
	local read_ok, current = pcall(karabiner[target.getter], target.id, target.field)
	if not read_ok or type(current) ~= "string" then current = NONE_ACTION_ID end
	local items, admitted = slot_picker_items(karabiner, target.slot)
	Logger.debug(LOG, "Opening the %s action picker for '%s' (current='%s').",
		target.setter, target.id, current)
	local opened = require("shortcuts.ui.action_picker").open({
		presentation_id     = target.presentation_id,
		presentation_suffix = target.suffix,
		current             = current,
		items               = items,
	}, function(action_id)
		if type(action_id) ~= "string" or not admitted[action_id] then
			Logger.error(LOG, "The %s slot of '%s' does not offer the picked action '%s'.",
				target.slot, target.id, tostring(action_id))
			return false
		end
		return commit_menu_setting(karabiner, "Action picker (" .. target.setter .. ")", function()
			if target.field then return karabiner[target.setter](target.id, target.field, action_id) end
			return karabiner[target.setter](target.id, action_id)
		end, update_menu)
	end)
	if opened ~= true then
		Logger.error(LOG, "The %s action picker of '%s' did not open.", target.setter, target.id)
		return false
	end
	return true
end




-- =========================================
-- =========================================
-- ======= 3/ Tap/Hold Key Submenus =========
-- =========================================
-- =========================================

-- The macOS column of the shared key catalogue ([tap_hold.catalog] in
-- _shared/tap_hold/data/defaults.toml): which keys this submenu lists, in which
-- order, under which hand and with which label. Read once, on first use.
--
-- It replaces a reader of a `tap_hold_keys_catalog` menu-manifest key that
-- never existed, so its built-in fallback always won — and that fallback said
-- `action = true` where `fn = true` was meant, which listed Fn under the right
-- hand.
local _key_catalog = nil

--- Returns this driver's keys from the shared tap-hold key catalogue.
--- Raises when the catalogue is unreadable or malformed: the list providers
--- calling it are isolated by the renderer, which logs the failure.
--- @return table Array of { id, key, hand, label_key } in tray order.
local function key_catalog()
	if _key_catalog == nil then
		_key_catalog = KeyCatalog.load(Paths.shared("tap_hold/data/defaults.toml"), "hs")
	end
	return _key_catalog
end

--- The tap-dance rows of a key: one per number of taps, then one per number of
--- taps before a hold, as many as the shared maximum allows.
--- @param karabiner table The karabiner module.
--- @param action_index table id → action def map.
--- @param update_menu function|nil Menu refresh callback.
--- @param key_id string Key id of tap_hold_keys.json.
--- @param key_label string Translated key name.
--- @return table rows
local function dance_slot_rows(karabiner, action_index, update_menu, key_id, key_label)
	local fields = Defaults.tap_dance_fields
	local rows = {}
	local function add(command, field, is_hold, taps)
		local ok, current = pcall(karabiner.get_dance_slot, key_id, field)
		if not ok then current = NONE_ACTION_ID end
		local row = ManifestMenu.command_row("tap_hold_dance_slot_rows", command, {
			[command] = function()
				return open_slot_picker(karabiner, { slot = is_hold and "hold" or "tap", id = key_id, field = field,
					presentation_id = is_hold and "tap_hold_hold_action" or "tap_hold_action",
					suffix = key_label, getter = "get_dance_slot", setter = "set_dance_slot" }, update_menu)
			end,
		}, {
			["tap_hold_dance_taps"] = function() return tostring(taps) end,
			["tap_hold_dance_slot_caption"] = function()
				return current == NONE_ACTION_ID and NONE_DISPLAY or short_action_label(action_index, current)
			end,
		})
		-- A caption one locale breaks costs its row, never the key's tap and hold.
		if row then
			rows[#rows + 1] = row
		else
			Logger.error(LOG, "The tap-dance row '%s' of '%s' cannot be drawn.", field, key_id)
		end
	end
	for count = 2, fields.max_count do add(ConfigKeys.COMMAND.TAP_HOLD_DANCE_TAP, fields.taps[count], false, count) end
	for count = 2, fields.max_count do add(ConfigKeys.COMMAND.TAP_HOLD_DANCE_HOLD, fields.holds[count], true, count - 1) end
	return rows
end

--- Builds a single tap / hold menu item for one key definition.
--- @param karabiner   table    The karabiner module.
--- @param action_index table   id → action def map.
--- @param update_menu function Callback to refresh the menu bar.
--- @param enabled     boolean  Whether the integration is active.
--- @param key_def     table    Entry from TAP_HOLD_KEYS.
--- @param key_label   string   Translated key name, from the shared catalogue.
--- @return table hs.menubar menu item.
local function build_one_tap_hold_item(karabiner, action_index, update_menu, enabled, key_def, key_label)
	local kid = key_def.id

	local ok_tap,  current_tap  = pcall(karabiner.get_tap_action,  kid)
	local ok_hold, current_hold = pcall(karabiner.get_hold_action, kid)

	if not ok_tap  then current_tap  = "none" end
	if not ok_hold then current_hold = "none" end

	local tap_slbl  = short_action_label(action_index, current_tap)
	local hold_slbl = short_action_label(action_index, current_hold)
	local is_active = (current_tap ~= "none" or current_hold ~= "none")
	for _, field in ipairs(Defaults.tap_dance_fields.all) do
		local ok_slot, slot = pcall(karabiner.get_dance_slot, kid, field)
		if ok_slot and type(slot) == "string" and slot ~= "none" then is_active = true end
	end

	-- Per-key tap/hold threshold: the key's own override when it has one, otherwise
	-- the global delay (no key ships a delay of its own), so no literal is
	-- duplicated here and a change of the global never moves an overridden key.
	local global_ms = karabiner.get_tap_hold_timeout() or karabiner.DEFAULT_TAP_HOLD_TIMEOUT_MS
	local ok_to, per_key_ms = pcall(karabiner.get_tap_timeout, kid)
	if not ok_to then per_key_ms = nil end
	local effective_ms = per_key_ms or global_ms

	-- Show "—" when nothing is configured on this key
	local combo_label = (current_tap == "none" and current_hold == "none")
		and NONE_DISPLAY
		or  (tap_slbl .. "  /  " .. hold_slbl)

	local key_submenu = ManifestMenu.template_rows("tap_hold_key_rows", {
		[ConfigKeys.COMMAND.TAP_HOLD_KEY_TAP] = function()
			return open_slot_picker(karabiner, { slot = "tap", id = kid, presentation_id = "tap_hold_action",
				suffix = key_label, getter = "get_tap_action", setter = "set_tap_action" }, update_menu)
		end,
		[ConfigKeys.COMMAND.TAP_HOLD_KEY_HOLD_ACTION] = function()
			return open_slot_picker(karabiner, { slot = "hold", id = kid, presentation_id = "tap_hold_hold_action",
				suffix = key_label, getter = "get_hold_action", setter = "set_hold_action" }, update_menu)
		end,
		-- The delay row opens the native dialog itself; persistence keeps its owner.
		[ConfigKeys.COMMAND.TAP_HOLD_KEY_DELAY] = function()
			hs.focus()
			local prompt = string.format(
				i18n.get("menu.tapholds.key_tap_delay_dialog_prompt"), global_ms)
			local title_d    = i18n.get("menu.tapholds.key_tap_delay_dialog_title")
			local btn_ok     = i18n.get("button.ok")
			local btn_cancel = i18n.get("button.cancel")
			local script = delay_dialog_script(prompt, effective_ms, title_d, btn_cancel, btn_ok)
			local call_ok, ok, result = pcall(hs.osascript.applescript, script)
			if not call_ok or ok ~= true or type(result) ~= "table"
				or type(result["text returned"]) ~= "string" then return false end
			-- A blank answer removes the key's own delay, so the global delay the
			-- hint names applies again (maintainer decision of 2026-11-22).
			local seconds = read_typed(KEY_DELAY_KEY, result["text returned"], ValueCheck.INHERIT)
			if seconds == nil then return false end
			if rawequal(seconds, ValueCheck.INHERIT) then
				return commit_menu_setting(karabiner, "Per-key timeout reset", function()
					return karabiner.set_tap_timeout(kid, nil)
				end, update_menu)
			end
			return commit_menu_setting(karabiner, "Per-key tap/hold timeout", function()
				return karabiner.set_tap_timeout(kid, whole_ms(seconds))
			end, update_menu)
		end,
		[ConfigKeys.COMMAND.TAP_HOLD_KEY_DELAY_USE_GLOBAL] = function()
			return commit_menu_setting(karabiner, "Per-key timeout reset", function()
				return karabiner.set_tap_timeout(kid, nil)
			end, update_menu)
		end,
		[ConfigKeys.COMMAND.TAP_HOLD_KEY_NO_ACTION] = function()
			return run_bulk_menu_command(
				karabiner,
				"clear_tap_hold_binding",
				"Clearing one tap/hold binding…",
				"Tap/hold binding cleared.",
				false,
				update_menu,
				kid
			)
		end,
	}, {
		["tap_hold_key_configured"] = function() return is_active end,
		["tap_hold_key_tap_caption"] = function() return tap_slbl end,
		["tap_hold_key_hold_caption"] = function() return hold_slbl end,
		-- « global (200 ms) » while the key follows the global delay, else its own.
		["tap_hold_key_delay_caption"] = function()
			if per_key_ms ~= nil then return fmt_delay(per_key_ms) end
			return string.format(i18n.get("menu.tapholds.key_tap_delay_inherited"), fmt_delay(global_ms))
		end,
		["tap_hold_key_global_delay_caption"] = function() return fmt_delay(global_ms) end,
		["tap_hold_key_delay_is_global"] = function() return per_key_ms == nil end,
		["tap_hold_key_delay_has_override"] = function() return per_key_ms ~= nil end,
		-- Karabiner reads every key it remaps as one key.
		["tap_hold_key_takes_dance"] = function() return true end,
		["tap_hold_key_lacks_dance"] = function() return false end,
		["tap_hold_key_dance_is_risky"] = function() return Defaults.tap_dance_risky_keys[kid] == true end,
	}, {
		["tap_hold_key_dance_slots"] = function()
			return dance_slot_rows(karabiner, action_index, update_menu, kid, key_label)
		end,
	})
	if not key_submenu then return nil end

	return {
		label    = string.format("%s  :  %s", key_label, combo_label),
		checked  = is_active or nil,
		disabled = not enabled or nil,
		items     = enabled and key_submenu or nil,
	}
end

--- Builds the tap / hold rows of one hand, in catalogue order.
---
--- The manifest owns the two hand headers and the separator between the hands;
--- this returns only the key rows beneath one header. A key the remap engine
--- knows and the shared catalogue does not list gets no row, and
--- build_picker_trees reports it.
--- Items are grayed out when the integration is disabled.
---
--- @param karabiner   table    The karabiner module.
--- @param action_index table   id → action def map.
--- @param update_menu function Callback to refresh the menu bar.
--- @param enabled     boolean  Whether the integration is active.
--- @param hand        string   "left" or "right".
--- @return table List of hs.menubar menu item tables.
local function build_hand_items(karabiner, action_index, update_menu, enabled, hand)
	local engine_keys = {}
	for _, key_def in ipairs(karabiner.TAP_HOLD_KEYS or {}) do engine_keys[key_def.id] = key_def end
	local items = {}
	for _, entry in ipairs(KeyCatalog.of_hand(key_catalog(), hand)) do
		local key_def = engine_keys[entry.id]
		if key_def then
			items[#items + 1] = build_one_tap_hold_item(
				karabiner, action_index, update_menu, enabled, key_def, i18n.get(entry.label_key))
		end
	end
	return items
end

--- Reports every key the remap engine can bind that the shared catalogue does
--- not list: such a key would silently have no row in the submenu.
--- @param karabiner table The karabiner module.
local function report_uncatalogued_keys(karabiner)
	local listed = {}
	for _, entry in ipairs(key_catalog()) do listed[entry.id] = true end
	for _, key_def in ipairs(karabiner.TAP_HOLD_KEYS or {}) do
		if not listed[key_def.id] then
			Logger.error(LOG, "Tap-hold key '%s' is missing from [tap_hold.catalog] — it has no menu row.",
				tostring(key_def.id))
		end
	end
end





-- ==========================================
-- ==========================================
-- ======= 4/ Raccourcis (Mod Combos) =======
-- ==========================================
-- ==========================================

--- The label of one slot of a pair, with the empty words Windows shows: a
--- tap or a chord with nothing reads as the picker's « disabled », a hold
--- with nothing as the native key.
--- @param action_index table id → action def map.
--- @param slot string "tap", "hold" or "chord".
--- @param action_id string The slot's action id.
--- @return string label
--- @return boolean assigned
local function pair_slot_label(action_index, slot, action_id)
	if action_id == NONE_ACTION_ID then
		return i18n.get(slot == "hold" and "tap_hold.hold.none" or "dialog.action_picker.disabled"), false
	end
	return short_action_label(action_index, action_id), true
end

--- Reads one slot of a pair through the remap facade; a refused read is empty.
--- @param getter function Facade getter.
--- @param combo_id string Combo id.
--- @return string action_id
local function read_pair_slot(getter, combo_id)
	local ok, value = pcall(getter, combo_id)
	if not ok or type(value) ~= "string" then return NONE_ACTION_ID end
	return value
end

--- Builds one pair row: « First + Second : summary », the summary naming every
--- assigned slot, chord included (CombinationLabels.summary), and its menu of
--- tap, hold and chord slots, each opening the shared action picker — the
--- Windows layout (maintainer decision KCD-8 of 2026-11-21).
---
--- Every ordered pair is listed, symmetry or not, since each order keeps its
--- own tap and hold (KCD-5); only its chord row is shared: under symmetry a
--- reverse-order pair reads and writes the chord of the order that owns it.
--- @param karabiner   table    The karabiner module.
--- @param action_index table   id → action def map.
--- @param update_menu function Callback to refresh the menu bar.
--- @param combo_def   table    Entry from MOD_COMBOS.
--- @param pair_label  string   Translated physical pair.
--- @param chord_id    string   The combo id whose chord this pair shows.
--- @return table hs.menubar menu item.
local function build_one_combo_item(karabiner, action_index, update_menu, combo_def, pair_label, chord_id)
	local cid = combo_def.id
	local current = {
		tap   = read_pair_slot(karabiner.get_combo_tap_action, cid),
		hold  = read_pair_slot(karabiner.get_combo_hold_action, cid),
		chord = read_pair_slot(karabiner.get_combo_combo_action, chord_id),
	}
	local labels, summary_labels, is_active = {}, {}, false
	for _, slot in ipairs(CombinationLabels.SLOT_ORDER) do
		local label, assigned = pair_slot_label(action_index, slot, current[slot])
		labels[slot] = label
		if assigned then summary_labels[slot], is_active = label, true end
	end
	local summary = CombinationLabels.summary(summary_labels, i18n.get("dialog.action_picker.disabled"))

	-- Each slot opens the shared action picker, titled by the slot and the pair.
	local slot_rows = {
		tap = { caption = "menu.shortcuts.key_combinations_hold_tap", slot = "tap", id = cid,
			presentation_id = "key_combination_tap_action", getter = "get_combo_tap_action", setter = "set_combo_tap_action" },
		hold = { caption = "menu.shortcuts.key_combinations_hold_hold", slot = "hold", id = cid,
			presentation_id = "key_combination_hold_action", getter = "get_combo_hold_action", setter = "set_combo_hold_action" },
		chord = { caption = "menu.shortcuts.key_combinations_chord", slot = "combo", id = chord_id,
			presentation_id = "key_combination_chord_action", getter = "get_combo_combo_action", setter = "set_combo_combo_action" },
	}
	local slots = {}
	for _, slot in ipairs(CombinationLabels.SLOT_ORDER) do
		local spec = slot_rows[slot]
		slots[#slots + 1] = {
			label  = string.format(i18n.get(spec.caption), labels[slot]),
			action = function()
				return open_slot_picker(karabiner, { slot = spec.slot, id = spec.id, presentation_id = spec.presentation_id,
					suffix = pair_label, getter = spec.getter, setter = spec.setter }, update_menu)
			end,
		}
	end

	local render_ctx = {
		commands = {
			[ConfigKeys.COMMAND.KEY_COMBINATION_CLEAR] = function()
				return run_bulk_menu_command(karabiner, "clear_combo_binding",
					"Clearing one modifier combo…", "Modifier combo cleared.", false, update_menu, cid)
			end,
		},
		state_getters = { ["key_combination_pair_assigned"] = function() return is_active end },
	}
	local combo_submenu = ManifestMenu.build("key_combination_pair_menu", "KeyCombinations", nil, nil,
		render_ctx, { ["key_combination_slots"] = function() return slots end })

	return {
		label   = LabelValue.compose(i18n.get, pair_label, summary),
		checked = is_active or nil,
		-- This child has already passed through the shared renderer.
		submenu = combo_submenu,
	}
end

--- The hand a modifier combo is listed under: the hand of the key held first,
--- as the shared tap-hold catalogue assigns it.
--- @param combo_def table Entry from MOD_COMBOS.
--- @return string|nil "left" or "right"; nil when its first key is not catalogued.
local function combo_hand(combo_def)
	local from = type(combo_def.from) == "table" and combo_def.from.simultaneous
	local first = type(from) == "table" and from[1]
	local key_code = type(first) == "table" and first.key_code
	for _, entry in ipairs(key_catalog()) do
		if entry.id == key_code then return entry.hand end
	end
	return nil
end

--- Logs every modifier combo whose first key the catalogue does not list: it
--- belongs to no hand, so neither list of the group can show it.
--- @param karabiner table The karabiner module.
local function report_unplaced_combos(karabiner)
	for _, combo_def in ipairs(karabiner.MOD_COMBOS or {}) do
		if not combo_def.menu_hidden and combo_hand(combo_def) == nil then
			Logger.error(LOG, "Modifier combo '%s' begins on a key missing from [tap_hold.catalog] — it has no menu row.",
				tostring(combo_def.id))
		end
	end
end

--- Builds one hand's pair rows the Windows way (maintainer decision KCD-8 of
--- 2026-11-21): one submenu per key held first, in catalogue order, holding
--- one row per key struck under it, in catalogue order, ticked while any of
--- its pairs is assigned. Every ordered pair is listed (KCD-5). Rows are
--- grayed out when the integration is disabled.
---
--- @param karabiner   table    The karabiner module.
--- @param action_index table   id → action def map.
--- @param update_menu function Callback to refresh the menu bar.
--- @param enabled     boolean  Whether the integration is active.
--- @param hand        string   "left" or "right": the hand of the key held first.
--- @return table List of hs.menubar menu item tables.
local function build_raccourcis_items(karabiner, action_index, update_menu, enabled, hand)
	local catalogue = key_catalog()
	local is_symmetric = karabiner.get_combo_symmetric() == true
	local non_canonical = karabiner.NON_CANONICAL_COMBOS or {}
	-- Each listed pair by its two keys, so both orders find each other.
	local by_keys = {}
	for _, combo_def in ipairs(karabiner.MOD_COMBOS or {}) do
		local keys = not combo_def.menu_hidden and type(combo_def.from) == "table" and combo_def.from.simultaneous
		if type(keys) == "table" and keys[1] and keys[2] then
			by_keys[tostring(keys[1].key_code) .. "\0" .. tostring(keys[2].key_code)] = combo_def
		end
	end

	local items = {}
	for _, first in ipairs(KeyCatalog.of_hand(catalogue, hand)) do
		local rows, any_assigned = {}, false
		local group_label = nil
		for _, second in ipairs(catalogue) do
			local combo_def = second.id ~= first.id and by_keys[first.id .. "\0" .. second.id] or nil
			if combo_def then
				local labels = CombinationLabels.resolve(catalogue, first.id, second.id, i18n.get)
				group_label = labels.group_label
				-- Under symmetry the order that owns the chord runs it for both.
				local chord_id = combo_def.id
				if is_symmetric and non_canonical[combo_def.id] then
					local owner = by_keys[second.id .. "\0" .. first.id]
					if owner then chord_id = owner.id end
				end
				local row = build_one_combo_item(karabiner, action_index, update_menu, combo_def, labels.label, chord_id)
				any_assigned = any_assigned or row.checked == true
				rows[#rows + 1] = row
			end
		end
		if #rows > 0 then
			items[#items + 1] = {
				label    = group_label,
				checked  = any_assigned or nil,
				disabled = not enabled or nil,
				items    = enabled and rows or nil,
			}
		end
	end
	return items
end





-- ====================================
-- ====================================
-- ======= 5/ Delay Input Items =======
-- ====================================
-- ====================================

--- Builds the tap / hold delay item. Clicking it opens an AppleScript input dialog
--- so the user can type any value freely, not limited to a preset list.
--- The value is set globally in complex_modifications.parameters and applies to
--- ALL tap / hold rules without per-manipulator overrides.
--- The default displayed in the dialog comes from the module — single source of truth.
--- @param karabiner   table    The karabiner module.
--- @param update_menu function Callback to refresh the menu bar.
--- @return table hs.menubar menu item.
local function build_delay_item(karabiner, update_menu)
	local timeout_ms = karabiner.get_tap_hold_timeout()

	return {
		label = string.format(i18n.get("menu.tapholds.tap_hold_title"), fmt_delay(timeout_ms)),
		action    = function()
			-- Bring Hammerspoon to front so the dialog appears above other windows
			hs.focus()
			local prompt = string.format(i18n.get("menu.tapholds.tap_hold_dialog_prompt"), karabiner.DEFAULT_TAP_HOLD_TIMEOUT_MS)
			local title_d = i18n.get("menu.tapholds.tap_hold_dialog_title")
			local btn_ok = i18n.get("button.ok")
			local btn_cancel = i18n.get("button.cancel")
			local script = delay_dialog_script(prompt,
				timeout_ms or karabiner.DEFAULT_TAP_HOLD_TIMEOUT_MS, title_d, btn_cancel, btn_ok)
			local ok, result = hs.osascript.applescript(script)
			Logger.debug(LOG, "Delay input dialog: ok=%s result=%s.", tostring(ok), hs.inspect(result))
			if not ok or type(result) ~= "table" then return end
			local seconds = read_typed(GLOBAL_DELAY_KEY, result["text returned"],
				karabiner.DEFAULT_TAP_HOLD_TIMEOUT_MS / 1000)
			if seconds == nil then return end
			commit_menu_setting(karabiner, "Tap/hold timeout", function()
				return karabiner.set_tap_hold_timeout(whole_ms(seconds))
			end, update_menu)
		end,
	}
end

--- Builds the sticky modifier timeout item. Clicking opens a free-text input dialog.
--- The default displayed in the dialog comes from the module — single source of truth.
--- @param karabiner   table    The karabiner module.
--- @param update_menu function Callback to refresh the menu bar.
--- @return table hs.menubar menu item.
local function build_sticky_delay_item(karabiner, update_menu)
	local timeout_ms = karabiner.get_sticky_timeout()

	return {
		label = string.format(i18n.get("menu.tapholds.sticky_title"), timeout_ms == 0
			and i18n.get("menu.tapholds.sticky_no_limit") or fmt_delay(timeout_ms)),
		action    = function()
			hs.focus()
			local prompt = i18n.get("menu.tapholds.sticky_dialog_prompt")
			local title_d = i18n.get("menu.tapholds.sticky_dialog_title")
			local btn_ok = i18n.get("button.ok")
			local btn_cancel = i18n.get("button.cancel")
			local script = delay_dialog_script(prompt,
				timeout_ms or karabiner.DEFAULT_STICKY_TIMEOUT_MS, title_d, btn_cancel, btn_ok)
			local ok, result = hs.osascript.applescript(script)
			Logger.debug(LOG, "Sticky delay input: ok=%s result=%s.", tostring(ok), hs.inspect(result))
			if not ok or type(result) ~= "table" then return end
			-- 0 is no time limit; a negative or fractional answer is refused.
			local ms = read_typed(ValueCheck.KEY.TAP_HOLDS_STICKY_TIMEOUT_MS, result["text returned"],
				Manifest.default_for(ConfigKeys.KEY.TAP_HOLDS_STICKY_TIMEOUT_MS))
			if ms == nil then return end
			commit_menu_setting(karabiner, "Sticky timeout", function()
				return karabiner.set_sticky_timeout(ms)
			end, update_menu)
		end,
	}
end

--- Captions one lone modifier tap window.
--- @param ms number 0 for the strict tap-hold, else milliseconds.
--- @return string caption
local function lone_tap_caption(ms)
	if ms == 0 then return i18n.get("menu.tapholds.lone_tap_off") end
	return string.format(i18n.get("menu.tapholds.lone_tap_up_to"), string.format("%d ms", ms))
end

--- Builds the lone modifier tap window row and its choices: how long a
--- modifier key pressed alone still types its tap.
--- @param karabiner   table    The karabiner module.
--- @param update_menu function Callback to refresh the menu bar.
--- @return table Provider row carrying the choice rows.
local function build_lone_tap_item(karabiner, update_menu)
	local current_ms = karabiner.get_lone_modifier_tap_max_ms()
	-- The windows offered are the feature's preset_values, the one list the
	-- three drivers read; 0 is the strict tap-hold.
	local offered = LoneTap.choices(Manifest.find_entry_by_path(ConfigKeys.KEY.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS))
	local choices = {}
	for _, ms in ipairs(offered) do
		choices[#choices + 1] = {
			label   = ms == 0 and i18n.get("menu.tapholds.lone_tap_off") or string.format("%d ms", ms),
			checked = ms == current_ms or nil,
			action  = function()
				return commit_menu_setting(karabiner, "Lone modifier tap window", function()
					return karabiner.set_lone_modifier_tap_max_ms(ms)
				end, update_menu)
			end,
		}
	end
	return {
		label = string.format(i18n.get("menu.tapholds.lone_tap_title"),
			current_ms ~= nil and lone_tap_caption(current_ms) or "?"),
		items = choices,
	}
end

--- Builds the combo activation window item. Clicking opens a free-text input dialog.
--- Controls `basic.simultaneous_threshold_milliseconds` — the maximum delay
--- between the two keys of a shortcut for KE to fire the combo (chord) slot.
--- @param karabiner   table    The karabiner module.
--- @param update_menu function Callback to refresh the menu bar.
--- @return table hs.menubar menu item.
local function build_simultaneous_threshold_item(karabiner, update_menu)
	local threshold_ms = karabiner.get_simultaneous_threshold()

	return {
		label = string.format(i18n.get("menu.tapholds.simultaneous_title"), fmt_delay(threshold_ms)),
		action    = function()
			hs.focus()
			local prompt = string.format(i18n.get("menu.tapholds.simultaneous_dialog_prompt"), karabiner.DEFAULT_SIMULTANEOUS_THRESHOLD_MS)
			local title_d = i18n.get("menu.tapholds.simultaneous_dialog_title")
			local btn_ok = i18n.get("button.ok")
			local btn_cancel = i18n.get("button.cancel")
			local script = delay_dialog_script(prompt,
				threshold_ms or karabiner.DEFAULT_SIMULTANEOUS_THRESHOLD_MS, title_d, btn_cancel, btn_ok)
			local ok, result = hs.osascript.applescript(script)
			Logger.debug(LOG, "Simultaneous threshold input: ok=%s result=%s.", tostring(ok), hs.inspect(result))
			if not ok or type(result) ~= "table" then return end
			local ms = read_typed(ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS, result["text returned"],
				Manifest.default_for(ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS))
			if ms == nil then return end
			commit_menu_setting(karabiner, "Simultaneous threshold", function()
				return karabiner.set_simultaneous_threshold(ms)
			end, update_menu)
		end,
	}
end

--- Toggles symmetric combinations: when on, "touche 1 + touche 2" and "touche 2
--- + touche 1" fire the same chord; both orders keep their rows and their own
--- tap and hold, and share only the chord row. The row is the manifest's `check`
--- combo_symmetric; this is only what a click does.
--- @param karabiner   table    The karabiner module.
--- @param update_menu function Callback to refresh the menu bar.
--- @return boolean accepted
local function toggle_combo_symmetric(karabiner, update_menu)
	local is_symmetric = karabiner.get_combo_symmetric() == true
	return commit_menu_setting(karabiner, "Combo symmetry", function()
		return karabiner.set_combo_symmetric(not is_symmetric)
	end, update_menu)
end





-- ======================================
-- ======================================
-- ======= 6/ Top-Level Builder =========
-- ======================================
-- ======================================

-- Cached tap/hold + raccourcis row trees. Building them was the dominant cost
-- of opening the menubar (~300-380 ms measured) while every slot carried a
-- 73-action submenu; the slots now open the shared picker, but 182 pair rows
-- with their rendered pair menus are still rebuilt only when needed. The
-- trees depend only on the per-slot action bindings, the
-- symmetric-combo toggle and the enabled flag, so we memoise them under a
-- fingerprint of exactly those inputs and rebuild only when a binding actually
-- changes. A click that edits a binding changes the fingerprint, so the next open
-- rebuilds with fresh checkmarks. update_menu is a stable upvalue (set once in
-- ui.menu.init), so the cached closures stay valid across opens.
local _picker_cache = nil

--- Cheap fingerprint of every input that affects the picker trees. Reads in-memory
--- config accessors only (no I/O), so it is far cheaper than a rebuild.
--- @param karabiner table The karabiner module.
--- @param enabled boolean Whether the integration is active.
--- @return string
local function picker_fingerprint(karabiner, enabled)
	local parts = { enabled and "1" or "0", i18n.get_locale() }
	local ok_sym, sym = pcall(karabiner.get_combo_symmetric)
	parts[#parts + 1] = (ok_sym and sym) and "1" or "0"
	-- The global tap/hold timeout is rendered in every key's delay rows
	-- (the "use global (%s)" label and the effective value when no override), so a
	-- global change must invalidate the cached picker trees as well.
	local ok_g, g = pcall(karabiner.get_tap_hold_timeout)
	parts[#parts + 1] = (ok_g and g ~= nil) and tostring(g) or "none"
	local function add(getter, id, field)
		local ok, v = pcall(getter, id, field)
		parts[#parts + 1] = (ok and v ~= nil) and tostring(v) or "none"
	end
	for _, kd in ipairs(karabiner.TAP_HOLD_KEYS or {}) do
		add(karabiner.get_tap_action,  kd.id)
		add(karabiner.get_hold_action, kd.id)
		add(karabiner.get_tap_timeout, kd.id)  -- per-key delay shows in the submenu label
		for _, field in ipairs(Defaults.tap_dance_fields.all) do add(karabiner.get_dance_slot, kd.id, field) end
	end
	for _, cd in ipairs(karabiner.MOD_COMBOS or {}) do
		add(karabiner.get_combo_combo_action, cd.id)
		add(karabiner.get_combo_tap_action,   cd.id)
		add(karabiner.get_combo_hold_action,  cd.id)
	end
	return table.concat(parts, "|")
end

--- Returns the (memoised) tap/hold and raccourcis picker trees, rebuilding only
--- when the binding fingerprint changes. See _picker_cache rationale above.
--- @return table tap_hold { left, right } key rows per hand, table raccourcis
---         { left, right } combo rows per hand of the key held first
local function build_picker_trees(karabiner, update_menu, enabled)
	local fp = picker_fingerprint(karabiner, enabled)
	if _picker_cache and _picker_cache.fp == fp then
		Logger.debug(LOG, "Picker trees served from cache.")
		return _picker_cache.tap_hold, _picker_cache.raccourcis
	end
	Logger.debug(LOG, "Picker trees rebuilt (binding fingerprint changed).")
	report_uncatalogued_keys(karabiner)
	local action_index = build_action_index(karabiner)
	local tap_hold = {
		left  = build_hand_items(karabiner, action_index, update_menu, enabled, "left"),
		right = build_hand_items(karabiner, action_index, update_menu, enabled, "right"),
	}
	report_unplaced_combos(karabiner)
	local raccourcis = {
		left  = build_raccourcis_items(karabiner, action_index, update_menu, enabled, "left"),
		right = build_raccourcis_items(karabiner, action_index, update_menu, enabled, "right"),
	}
	_picker_cache = { fp = fp, tap_hold = tap_hold, raccourcis = raccourcis }
	return tap_hold, raccourcis
end

--- Leads a greyed group of rows with the reason they are unavailable.
--- @param rows table Cached rows, shared with later builds and never mutated.
--- @param enabled boolean « Ergopti uses Karabiner ».
--- @return table rows The cached rows when on, or a fresh list led by the hint.
local function with_karabiner_off_hint(rows, enabled)
	if enabled then return rows end
	local hinted = ManifestMenu.template_rows("tap_hold_karabiner_off_rows", {})
	if not hinted then return nil end
	for _, row in ipairs(rows) do hinted[#hinted + 1] = row end
	return hinted
end

--- Supplies the existing callback that reopens the Login Items steps.
--- @param karabiner table Remap facade.
--- @return function command
local function login_items_steps_command(karabiner)
	return function()
		Logger.info(LOG, "Showing the Login Items steps again from the Tap-Holds menu.")
		local ok, shown = xpcall(function()
			return require("onboarding.ui.permission_dialog.login_items_guide").reopen(karabiner)
		end, debug.traceback)
		if not ok then
			Logger.error(LOG, "The Login Items steps could not be shown: %s.", tostring(shown))
			return false
		end
		return shown == true
	end
end

-- Native guardian states retain their original opener selection. Each provider
-- reads the corresponding shared presentation; the native owner admits actions.
local GUARDIAN_STATUS_ROWS = {
	requires_approval = {
		rows = function(karabiner)
			return ManifestMenu.template_rows("tap_hold_guardian_approval_rows", {
				[ConfigKeys.COMMAND.TAP_HOLD_LOGIN_ITEMS_STEPS] = login_items_steps_command(karabiner),
			})
		end,
		opener = "open_guardian_settings",
	},
	unavailable = {
		rows = function()
			return ManifestMenu.template_rows("tap_hold_guardian_unavailable_rows", {})
		end,
		opener = "open_login_items",
	},
}

--- The rows that say why switched-on tap-holds do nothing: the remap guardian
--- is not ready, so no rule deploys, and before these rows only the log said so.
--- @param karabiner table Remap facade.
--- @param tap_holds_on boolean Tap-Holds feature switch.
--- @return table rows Empty unless the rules wait on the guardian.
local function guardian_status_rows(karabiner, tap_holds_on)
	if not tap_holds_on or karabiner.get_enabled() ~= true
		or type(karabiner.guardian_state) ~= "function" then return {} end
	local ok, state = pcall(karabiner.guardian_state)
	local spec = ok and GUARDIAN_STATUS_ROWS[state] or nil
	if not spec then return {} end
	local opener = karabiner[spec.opener]
	local rows = spec.rows(karabiner)
	if not rows then return {} end
	if type(opener) == "function" then
		local open_rows = ManifestMenu.template_rows("tap_hold_login_items_open_rows", {
			[ConfigKeys.COMMAND.TAP_HOLD_LOGIN_ITEMS_OPEN] = function()
				Logger.info(LOG, "Opening Login Items for the remap guardian (%s).", state)
				return opener(report_login_items_opened) == true
			end,
		})
		if not open_rows then return rows end
		for _, row in ipairs(open_rows) do rows[#rows + 1] = row end
	end
	return rows
end

--- The row that removes the rules an older ErgoptiPlus left in Karabiner,
--- shown only while they keep every setting from being applied. Its dialog is
--- the one the remap bridge offers by itself once per launch.
--- @param karabiner table Remap facade.
--- @return table rows Empty unless legacy rules are pending.
local function legacy_rules_rows(karabiner)
	if type(karabiner.legacy_rule_conflicts) ~= "function" then return {} end
	local ok, conflicts = pcall(karabiner.legacy_rule_conflicts)
	if not ok then
		Logger.error(LOG, "The pending legacy Karabiner rules could not be read: %s.", tostring(conflicts))
		return {}
	end
	if type(conflicts) ~= "table" then return {} end
	return ManifestMenu.template_rows("tap_hold_legacy_rules_rows", {
		[ConfigKeys.COMMAND.TAP_HOLD_LEGACY_RULES_CLEANUP] = function()
			Logger.info(LOG, "Showing the legacy Karabiner rules cleanup from the Tap-Holds menu.")
			local shown_ok, shown = xpcall(function()
				return require("keyboard.ui.legacy_rules_cleanup").open(karabiner)
			end, debug.traceback)
			if not shown_ok then
				Logger.error(LOG, "The legacy Karabiner rules cleanup could not be shown: %s.", tostring(shown))
				return false
			end
			return shown == true
		end,
	})
end

--- The row that tells the user Ergopti closed their own Karabiner-Elements
--- while it runs and gives it back on pause or quit (ADR 011, the maintainer's
--- rule of 2026-10-31). Windows and Linux have no Karabiner, as the provider
--- row's `platform_reason.remap_engine_is_per_driver` says.
--- @param karabiner table Remap facade.
--- @return table rows Empty unless Ergopti holds the user's Karabiner closed.
local function user_karabiner_closed_rows(karabiner)
	if type(karabiner.user_karabiner_closed) ~= "function" then return {} end
	local ok, closed = pcall(karabiner.user_karabiner_closed)
	if not ok or closed ~= true then return {} end
	return ManifestMenu.template_rows("tap_hold_user_karabiner_closed_rows", {}) or {}
end

--- The consent row of Ergopti's own Karabiner runtime (ADR 011): while it is
--- ticked, Ergopti closes the user's own Karabiner-Elements while it runs and
--- gives it back when paused or quit. It exists only on a boot that runs the
--- owned runtime.
--- @param karabiner table Remap facade.
--- @param update_menu function|nil Menu refresh callback.
--- @return table rows Empty unless the owned runtime runs.
local function close_other_karabiner_rows(karabiner, update_menu)
	if type(karabiner.owned_runtime_selected) ~= "function" or karabiner.owned_runtime_selected() ~= true
		or type(karabiner.get_close_other_instances) ~= "function" then return {} end
	local consent = karabiner.get_close_other_instances() == true
	return ManifestMenu.template_rows("tap_hold_close_other_karabiner_rows", {
		[ConfigKeys.COMMAND.TAP_HOLD_CLOSE_OTHER_KARABINER] = function()
			Logger.info(LOG, "Close other Karabiner instances toggled to %s from the Tap-Holds menu.", tostring(not consent))
			return commit_menu_setting(karabiner, "Close other Karabiner instances", function()
				return karabiner.set_close_other_instances(not consent)
			end, update_menu)
		end,
	}, { close_other_karabiner = function() return consent end }) or {}
end

--- Why Ergopti's own runtime cannot run, for the blocks the user can act on.
--- Only one VirtualHIDDevice version can be active on a Mac, so a user
--- Karabiner with another driver version blocks it (ADR 011), and a driver
--- macOS has not approved blocks it until it is allowed in System Settings.
--- The others, keyed by the owner's stable reasons (runtime_owner.lua REASON):
--- the runtime is not installed or its jobs are not loaded, a user Karabiner
--- runs while the consent row below is unticked, Karabiner's own quit was
--- refused, the pinned artifact could not be downloaded, or the capture could
--- not start, which a build without its signed capture module causes (v1.0.10:
--- the status was red with no explanation). Without these rows the tap-holds
--- were simply off, with nothing saying why. None falls back to the shared
--- runtime (keyboard/engine/init.lua M._owned.reconcile).
-- Literal template names, so the menu parity gate sees each publication.
local NOT_INSTALLED = function() return ManifestMenu.template_rows("tap_hold_owned_not_installed_rows", {}) end
-- An installed runtime the capture's identity proof refused: the install retires and replaces it.
local IDENTITY_REFUSED = function() return ManifestMenu.template_rows("tap_hold_owned_identity_refused_rows", {}) end
-- This copy of the app failed the same proof: a runtime reinstall cannot mend it, the row names the app's.
local APP_IDENTITY_REFUSED = function() return ManifestMenu.template_rows("tap_hold_owned_app_identity_refused_rows", {}) end
local SERVICE_STOPPED = function() return ManifestMenu.template_rows("tap_hold_owned_service_stopped_rows", {}) end
local CLOSE_FAILED = function() return ManifestMenu.template_rows("tap_hold_owned_close_failed_rows", {}) end
local BLOCK_ROWS = {
	virtual_hid_incompatible = function() return ManifestMenu.template_rows("tap_hold_vhid_incompatible_rows", {}) end,
	virtual_hid_not_active = function() return ManifestMenu.template_rows("tap_hold_vhid_not_active_rows", {}) end,
	runtime_not_installed = NOT_INSTALLED,
	runtime_job_not_loaded = SERVICE_STOPPED,
	virtual_hid_absent = NOT_INSTALLED,
	other_karabiner_running = function() return ManifestMenu.template_rows("tap_hold_owned_other_running_rows", {}) end,
	close_other_unsupported = CLOSE_FAILED,
	close_other_failed = CLOSE_FAILED,
	other_karabiner_still_running = CLOSE_FAILED,
	artifact_fetch_failed = function() return ManifestMenu.template_rows("tap_hold_owned_fetch_failed_rows", {}) end,
	capture_start_refused = function() return ManifestMenu.template_rows("tap_hold_owned_capture_refused_rows", {}) end,
	capture_identity_refused = IDENTITY_REFUSED,
	capture_app_identity_refused = APP_IDENTITY_REFUSED,
}

--- The reasons this menu explains, so a test can hold them to the owner's
--- USER_BLOCKS, which the boot notice reads.
--- @return table reasons Set of stable reasons.
function M._explained_owned_reasons()
	local reasons = {}
	for reason in pairs(BLOCK_ROWS) do reasons[reason] = true end
	return reasons
end

--- Shows a confirmation the owned runtime's fix opens, never the fix itself.
--- @param label string What is shown, for the log.
--- @param open function Opens the confirmation; returns true when shown.
--- @return boolean shown
local function show_fix(label, open)
	Logger.info(LOG, "Showing the %s from the Tap-Holds menu.", label)
	local shown_ok, shown = xpcall(open, debug.traceback)
	if not shown_ok then
		Logger.error(LOG, "The %s could not be shown: %s.", label, tostring(shown))
		return false
	end
	return shown == true
end

--- The fix rows this menu can offer, by kind. Each row declares `fixes =
--- ["remap_runtime"]`, so the renderer keeps it live while the capability
--- greys the rest of the submenu. A kind whose facade is absent offers none.
local FIX_ROWS = {
	-- ADR 011's driver-only update: the row opens a confirmation.
	vhid_update = function(karabiner)
		if type(karabiner.update_virtual_hid_driver) ~= "function" then return {} end
		return ManifestMenu.template_rows("tap_hold_vhid_update_rows", {
			[ConfigKeys.COMMAND.TAP_HOLD_VHID_UPDATE] = function()
				return show_fix("VirtualHIDDevice driver update", function()
					return require("keyboard.ui.virtual_hid_update").open(karabiner)
				end)
			end,
		}) or {}
	end,
	-- WP8's first install, the only door to it (maintainer, 2026-12-19): an
	-- earlier attempt that did not end is explained, with « Retry » and the log path.
	install = function(karabiner)
		if type(karabiner.install_owned_runtime) ~= "function" then return {} end
		return ManifestMenu.template_rows("tap_hold_owned_install_rows", {
			[ConfigKeys.COMMAND.TAP_HOLD_OWNED_INSTALL] = function()
				return show_fix("owned runtime install", function()
					local Dialog = require("ai.ui.owned_runtime_install")
					local journal = type(karabiner.owned_install_journal) == "function"
						and karabiner.owned_install_journal() or nil
					local attempt = journal and journal.read() or nil
					if Dialog.attempt_text(attempt) then return Dialog.open_after_attempt(karabiner, attempt, nil, journal) end
					return Dialog.open(karabiner, nil, journal)
				end)
			end,
		}) or {}
	end,
	-- « Réparer le service » (MRT-004).
	repair = function(karabiner)
		if type(karabiner.repair_owned_runtime) ~= "function" then return {} end
		return ManifestMenu.template_rows("tap_hold_owned_repair_rows", {
			[ConfigKeys.COMMAND.TAP_HOLD_OWNED_REPAIR] = function()
				return show_fix("owned runtime service repair", function()
					return require("ai.ui.owned_runtime_install").open_repair(karabiner)
				end)
			end,
		}) or {}
	end,
}

--- The fix of every owned-runtime block the Tap-Holds title shows red, as
--- data (maintainer, 2026-12-20: a greyed menu always keeps a way out). The
--- install, the repair and the driver update each resolve only the blocks
--- their facade admits (keyboard/engine/init.lua OWNED_INSTALL_REASONS,
--- OWNED_REPAIR_REASONS, the incompatible driver). Every other red block is
--- resolved by the launch it calls for: a capture refused (a second capture of
--- this Lua VM, or a build without its module, which the update a launch
--- checks for brings), lost or timed out, a download that failed, a probe that
--- could not read the system, a Karabiner that could not be closed. Those take
--- the tray's own Reload, offered here. test_owned_runtime holds this table to
--- every red reason of tap_holds_status.
local BLOCK_FIXES = {
	runtime_not_installed = "install",
	virtual_hid_absent = "install",
	capture_identity_refused = "install",
	-- Only a reinstall of the app mends it, which no row can run: the tray's Reload keeps the way out.
	capture_app_identity_refused = "reload",
	runtime_job_not_loaded = "repair",
	virtual_hid_incompatible = "vhid_update",
	artifact_unpinned = "reload",
	capture_unpinned = "reload",
	launchd_unreadable = "reload",
	system_extension_listing_failed = "reload",
	close_other_unsupported = "reload",
	close_other_failed = "reload",
	other_karabiner_still_running = "reload",
	coexistence_probe_failed = "reload",
	owned_configuration_missing = "reload",
	artifact_fetch_failed = "reload",
	capture_start_refused = "reload",
	capture_lost = "reload",
	capture_start_timeout = "reload",
	readiness_timer_refused = "reload",
	virtual_hid_unreadable = "reload",
}

--- The block-to-fix table, for the test that holds it to the red reasons.
--- @return table fixes Reason -> fix kind.
function M._block_fixes()
	local fixes = {}
	for reason, kind in pairs(BLOCK_FIXES) do fixes[reason] = kind end
	return fixes
end

--- The tray's Reload, as the fix of a block a launch resolves.
--- @param reload function|nil The tray's reload action (menu builder actions).
--- @return table rows Empty without the action.
local function reload_rows(reload)
	if type(reload) ~= "function" then return {} end
	local rows = ManifestMenu.template_rows("tap_hold_runtime_reload_rows", {
		[ConfigKeys.COMMAND.TAP_HOLD_RUNTIME_RELOAD] = function()
			Logger.info(LOG, "Reloading from the Tap-Holds menu to start the remap runtime again.")
			return reload()
		end,
	}) or {}
	-- Read by ui.menu.click_gate: a click during a reload joins it, as the tray's own row does.
	for _, row in ipairs(rows) do row.joins_reload = true end
	return rows
end

--- The disabled row that explains why the owned runtime does not run, then
--- the fix BLOCK_FIXES names for it; when that fix's facade is absent, the
--- tray's Reload instead, so a greyed submenu always keeps one live row.
--- @param karabiner table Remap facade.
--- @param reload function|nil The tray's reload action.
--- @return table rows Empty unless the owner reports a block.
local function owned_runtime_block_rows(karabiner, reload)
	if type(karabiner.owned_runtime_status) ~= "function" then return {} end
	local ok, status = pcall(karabiner.owned_runtime_status)
	-- A refused quit of the user's Karabiner settles as failed, the other blocks as unavailable.
	if not ok or type(status) ~= "table" or (status.state ~= "unavailable" and status.state ~= "failed") then
		return {}
	end
	local rows_fn, fix = BLOCK_ROWS[status.reason], BLOCK_FIXES[status.reason]
	local rows = rows_fn and rows_fn() or {}
	if fix == nil then return rows end
	local fixes = FIX_ROWS[fix] and FIX_ROWS[fix](karabiner) or {}
	if #fixes == 0 then fixes = reload_rows(reload) end
	for _, row in ipairs(fixes) do rows[#rows + 1] = row end
	return rows
end

--- Builds the Tap-holds row and its submenu.
---
--- `tap_holds_menu` in the shared manifest owns the structural sequence, the
--- same declaration Windows renders: the bulk commands, then this engine's
--- timings and the per-key tap/hold bindings under one header per hand. The
--- modifier chords are M.build_key_combinations', under Shortcuts. This module
--- supplies only the provider rows and the command capabilities.
---
--- The manifest's `tapholds_toggle` row is the Tap-Holds feature switch. It
--- never touches the remap engine itself, which the driver keeps running on
--- its own: off only stops generating the per-key rules, like a pause.
---
--- While Ergopti's own runtime is missing (a block its title shows red), the
--- manifest's `requires = ["remap_runtime"]` greys every row but the fix this
--- menu offers (install it, repair its service, update its driver), through
--- the shared renderer; the parent row is unticked here, since nothing set
--- under it can work until then.
--- @param ctx table Global UI context (must contain ctx.karabiner).
--- @return table|nil A provider row carrying the rendered submenu, or nil.
function M.build(ctx)
	local karabiner   = ctx and ctx.karabiner
	local update_menu = ctx and ctx.updateMenu

	if not karabiner then
		Logger.warn(LOG, "Remap module absent from context — tap-holds submenu skipped.")
		return nil
	end

	local receive = ManifestMenu.group_receiver("top_level", "tap_holds")
	if not receive then return nil end
	local enabled = karabiner.get_enabled()
	local tap_holds_on = type(karabiner.get_tap_holds_enabled) == "function"
		and karabiner.get_tap_holds_enabled() == true
	-- The tray's Reload (menu/ui/init.lua reload_from_menu), refusal notice included.
	local reload = ctx.reload_from_menu
	local block_rows = owned_runtime_block_rows(karabiner, reload)
	-- The renderer greys the submenu from the same probe (menu/engine/capabilities.lua).
	local remap_missing = require("menu.engine.capabilities").read("remap_runtime") == false

	-- The key lists build their trees on demand, inside the renderer's isolated
	-- provider call: an unreadable key catalogue then costs the key rows and is
	-- logged, not the whole Tap-Holds submenu.
	local providers = {
		-- The first engine-specific rows: while rules an older release left in
		-- Karabiner block the deploy, or the guardian is not ready, they open
		-- with why nothing applies and the way to fix it.
		["tap_hold_timings"] = function()
			local rows = legacy_rules_rows(karabiner)
			for _, row in ipairs(guardian_status_rows(karabiner, tap_holds_on)) do rows[#rows + 1] = row end
			for _, row in ipairs(block_rows) do rows[#rows + 1] = row end
			for _, row in ipairs(close_other_karabiner_rows(karabiner, update_menu)) do rows[#rows + 1] = row end
			for _, row in ipairs(user_karabiner_closed_rows(karabiner)) do rows[#rows + 1] = row end
			rows[#rows + 1] = build_delay_item(karabiner, update_menu)
			rows[#rows + 1] = build_sticky_delay_item(karabiner, update_menu)
			return rows
		end,
		["tap_hold_lone_tap"] = function()
			return { build_lone_tap_item(karabiner, update_menu) }
		end,
		-- With « Ergopti uses Karabiner » off the key rows are greyed: nothing
		-- can deploy them. Say why right above the first of them, at the top of
		-- the left hand; the chord rows, under Shortcuts, get the same hint
		-- (M.build_key_combinations). The cached trees are shared, so the hint
		-- goes into a fresh list.
		["tap_hold_keys_left"] = function()
			return with_karabiner_off_hint((build_picker_trees(karabiner, update_menu, enabled)).left, enabled)
		end,
		["tap_hold_keys_right"] = function()
			return (build_picker_trees(karabiner, update_menu, enabled)).right
		end,
	}

	-- The scope's restore and clear, the first group after the switch: the same
	-- rows and ids on every driver, this engine's implementation behind them.
	-- Like there, they leave the key combinations of the Shortcuts group alone.
	local commands = {
		[ConfigKeys.COMMAND.TAPHOLDS_TOGGLE] = function()
			return M.set_feature_enabled(karabiner, not tap_holds_on, update_menu)
		end,
		[ConfigKeys.COMMAND.SCOPE_RESTORE] = function() return run_scope(karabiner, "recommended", update_menu) end,
		[ConfigKeys.COMMAND.SCOPE_CLEAR] = function() return run_scope(karabiner, "clear", update_menu) end,
		-- Required on the click: Ergopti Studio, on the source's navigation layer,
		-- loads the layer data and its window stack, which a menu build has no use for.
		[ConfigKeys.COMMAND.EDIT_NAV_LAYER] = function()
			return require("layouts.ui.layout_manager").open_editor_on_nav({ karabiner = karabiner })
		end,
	}

	local render_ctx = {}
	for key, value in pairs(ctx or {}) do render_ctx[key] = value end
	render_ctx.commands = commands
	render_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do render_ctx.state_getters[key] = value end
	render_ctx.state_getters["tapholds_enabled"] = function() return tap_holds_on end

	-- `submenu`, not `items`: ManifestMenu.build returns rows it has ALREADY
	-- materialised. Handed over as `items`, the tray render dropped every one of
	-- them and the submenu opened empty on the real menu bar.
	local children = ManifestMenu.build("tap_holds_menu", "TapHolds", nil, nil, render_ctx, providers)
	local row = receive(children, {
		tapholds_enabled = function() return (tap_holds_on and not remap_missing) or nil end,
	})

	-- The AI title's dot (maintainer, 2026-11-23), read again live by the watch:
	-- a pause or the switch changing after this build repaints it too.
	local function read_status()
		local paused = ctx.paused == true
		if type(ctx.is_paused) == "function" then paused = ctx.is_paused() == true end
		local on = type(karabiner.get_tap_holds_enabled) == "function"
			and karabiner.get_tap_holds_enabled() == true
		return TapHoldsStatus.read(karabiner, on, paused)
	end
	local status = read_status()
	if row then TitleStatus.decorate(row, status) end
	-- The watch also follows the capability, so a runtime that comes back or goes
	-- away while paused, when the title has no dot, still rebuilds the greying.
	local function read_watched()
		return tostring(read_status()) .. "|" .. tostring(require("menu.engine.capabilities").read("remap_runtime"))
	end
	if type(update_menu) == "function" then _status_watch.watch(read_watched(), read_watched, update_menu) end
	return row
end

--- Switches the Tap-Holds feature, persists it, then redeploys the rules.
--- The switch is committed before deployment: without a live lease the next
--- provisioned generation is built from it, so a refused deploy is logged and
--- does not undo the user's choice.
--- @param karabiner table Remap module.
--- @param enabled boolean Desired switch state.
--- @param update_menu function|nil Menu refresh callback.
--- @return boolean committed
function M.set_feature_enabled(karabiner, enabled, update_menu)
	if type(karabiner) ~= "table" or type(karabiner.set_tap_holds_enabled) ~= "function" then
		Logger.error(LOG, "Tap-Holds switch is unavailable.")
		return false
	end
	if karabiner.set_tap_holds_enabled(enabled == true) ~= true then
		Logger.error(LOG, "Tap-Holds switch did not persist.")
		return false
	end
	_picker_cache = nil
	if type(karabiner.regenerate) == "function" then
		local ok_call, accepted = pcall(karabiner.regenerate, function(ok, reason)
			if ok ~= true then
				Logger.warn(LOG, "Tap-Holds rules not redeployed yet: %s.", tostring(reason))
			end
		end)
		if not ok_call then
			Logger.error(LOG, "Tap-Holds redeploy raised: %s.", tostring(accepted))
		end
	end
	if type(update_menu) == "function" then update_menu() end
	return true
end

--- Builds the « Combinaisons de touches » group of the Shortcuts submenu: the
--- rows `key_combinations_group` declares, answered by this engine's chords.
---
--- It opens with its own switch (persisted [category_enabled] key_combinations;
--- on while the user never set it, whatever the Tap-Holds switch says), then the symmetry
--- check, the chord delay, the tap → chord copy, and
--- one row per ordered pair of keys with its three slots, left hand then
--- right hand.
--- @param ctx table Global UI context (must contain ctx.karabiner).
--- @return table|nil The rendered rows of the group's submenu, or nil.
function M.build_key_combinations(ctx)
	local karabiner   = ctx and ctx.karabiner
	local update_menu = ctx and ctx.updateMenu

	if not karabiner then
		Logger.warn(LOG, "Remap module absent from context — key-combinations group skipped.")
		return nil
	end

	local enabled = karabiner.get_enabled()
	local providers = {
		["combo_timings"] = function()
			return { build_simultaneous_threshold_item(karabiner, update_menu) }
		end,
		-- Greyed with « Ergopti uses Karabiner » off, and led by the reason. One
		-- list per hand of the key held first; the manifest separates them.
		["key_combination_rows_left"] = function()
			local _, chords = build_picker_trees(karabiner, update_menu, enabled)
			return with_karabiner_off_hint(chords.left, enabled)
		end,
		["key_combination_rows_right"] = function()
			local _, chords = build_picker_trees(karabiner, update_menu, enabled)
			return with_karabiner_off_hint(chords.right, enabled)
		end,
	}

	local combos_on = karabiner.get_key_combinations_enabled() == true
	local commands = {
		[ConfigKeys.COMMAND.KEY_COMBINATIONS_TOGGLE] = function()
			return M.set_key_combinations_enabled(karabiner, not combos_on, update_menu)
		end,
		[ConfigKeys.COMMAND.SCOPE_RESTORE] = function()
			return run_scope(karabiner, "recommended", update_menu, "key_combinations")
		end,
		[ConfigKeys.COMMAND.SCOPE_CLEAR] = function()
			return run_scope(karabiner, "clear", update_menu, "key_combinations")
		end,
		[ConfigKeys.COMMAND.COMBO_SYMMETRIC] = function()
			return toggle_combo_symmetric(karabiner, update_menu)
		end,
		[ConfigKeys.COMMAND.COPY_TAP_TO_COMBO] = function()
			return run_bulk_menu_command(
				karabiner,
				"copy_tap_actions_to_combos",
				"Propagating tap → combo for all modifier combos…",
				"Tap → combo propagation done (%d combo(s) updated).",
				true,
				update_menu
			)
		end,
	}

	local render_ctx = {}
	for key, value in pairs(ctx or {}) do render_ctx[key] = value end
	render_ctx.commands = commands
	render_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do render_ctx.state_getters[key] = value end
	render_ctx.state_getters["key_combinations_enabled"] = function() return combos_on end
	render_ctx.state_getters[ConfigKeys.COMMAND.COMBO_SYMMETRIC] = function() return karabiner.get_combo_symmetric() == true end

	-- The rows ManifestMenu.build returns are already rendered: the group row
	-- takes them as its finished submenu.
	return ManifestMenu.build("key_combinations_group", "KeyCombinations", nil, nil, render_ctx, providers)
end

--- Switches the key combinations, persists the choice, then redeploys the
--- rules. Like the Tap-Holds switch, a refused deploy is logged and does not
--- undo the user's choice.
--- @param karabiner table Remap module.
--- @param enabled boolean Desired switch state.
--- @param update_menu function|nil Menu refresh callback.
--- @return boolean committed
function M.set_key_combinations_enabled(karabiner, enabled, update_menu)
	if type(karabiner) ~= "table" or type(karabiner.set_key_combinations_enabled) ~= "function" then
		Logger.error(LOG, "Key-combinations switch is unavailable.")
		return false
	end
	Logger.start(LOG, "Switching the key combinations %s…", enabled and "on" or "off")
	if karabiner.set_key_combinations_enabled(enabled == true) ~= true then
		Logger.error(LOG, "Key-combinations switch did not persist.")
		return false
	end
	_picker_cache = nil
	local ok_call, accepted = pcall(karabiner.regenerate, function(ok, reason)
		if ok ~= true then
			Logger.warn(LOG, "Key-combination rules not redeployed yet: %s.", tostring(reason))
		end
	end)
	if not ok_call then
		Logger.error(LOG, "Key-combination redeploy raised: %s.", tostring(accepted))
	end
	if type(update_menu) == "function" then update_menu() end
	Logger.success(LOG, "Key combinations switched %s.", enabled and "on" or "off")
	return true
end

--- Warms the picker-tree cache off the menu-open path so the first click renders
--- instantly instead of paying the ~300-380 ms build. Called from ui.menu.init
--- once boot settles. Safe to call repeatedly.
--- @param ctx table Menu context (provides karabiner + updateMenu).
function M.prime(ctx)
	local karabiner = ctx and ctx.karabiner
	if not karabiner or type(karabiner.get_enabled) ~= "function" then return end
	local ok, enabled = pcall(karabiner.get_enabled)
	pcall(build_picker_trees, karabiner, ctx and ctx.updateMenu, ok and enabled or false)
end

-- Perf / cache test seams.
M._picker_fingerprint  = picker_fingerprint
M._build_picker_trees  = build_picker_trees
M._reset_picker_cache  = function() _picker_cache = nil end
M._status_watch        = _status_watch

return M
