--- tap_hold/ui/menu_tap_holds.lua

--- ==============================================================================
--- MODULE: Linux Menu Tap-Hold Submenu
--- DESCRIPTION:
--- Builds the tray's tap-hold submenu: one row per key of the shared catalogue
--- with its tap and hold actions and threshold, edited through the tap-hold
--- writer.
--- ==============================================================================

local M = {}

local SaveFailure = require("settings.engine.publication.save_failure")
local KeyNames = require("platform.input.keycodes.key_names")
local Logger = require("core.logger.engine.shim")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local prompt_text_async = require("menu.ui.builder.dialogs").prompt_text_async
local show_error = require("menu.ui.builder.dialogs").show_error
local plain_markup = require("menu.ui.builder.dialogs").plain_markup

local LOG = "tap_hold.ui.menu_tap_holds"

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
	local ValueCheck = require("settings.engine.value_check")
	local result = ValueCheck.parse_entry(ValueCheck.declaration(key), text, default)
	if result.ok and result.inherit then return ValueCheck.INHERIT end
	if result.ok then return result.value end
	Logger.warn(LOG, "Typed value '%s' for %s refused (%s).", tostring(text), key, result.reason)
	show_error(plain_markup(ValueCheck.refusal_text(key, result, i18n_safe)), i18n_safe("dialog.value_check.title"))
	return nil
end

--- Display name of a tap-hold key: its name in the shared key name table, the
--- one the Windows and macOS menus show. A key the table does not name raises
--- rather than printing its id.
--- @param entry table One entry of the manager's key_catalog().
--- @return string
local function _tap_hold_key_label(entry)
	return KeyNames.label(entry.key, "linux", i18n_safe)
end

--- Display name of a tap action: the key itself for "", else the catalogue's.
--- @param action string|nil
--- @param gestures table|nil The gestures manager, for the actions it labels.
--- @return string
local function _tap_hold_action_label(action, gestures)
	if type(action) ~= "string" or action == "" then return i18n_safe("tap_hold.tap.none") end
	-- Probed: an action the gestures manager labels has no sg_actions key.
	local ok_i18n, I18n = pcall(require, "core.i18n.engine.i18n")
	if ok_i18n and type(I18n.has) == "function" and I18n.has("sg_actions." .. action) then
		return i18n_safe("sg_actions." .. action)
	end
	if gestures and type(gestures.get_action_label) == "function" then
		local ok, named = pcall(gestures.get_action_label, action)
		if ok and type(named) == "string" and named ~= "" then return named end
	end
	return action
end

--- The hold option a key's entry matches.
--- @param options table From the manager's hold_options().
--- @param entry table The key's configuration.
--- @return table|nil
local function _tap_hold_current_hold(options, entry)
	local modifier = type(entry.hold_modifier) == "string" and entry.hold_modifier or ""
	local layer = type(entry.hold_layer) == "string" and entry.hold_layer or ""
	for _, option in ipairs(options) do
		if (option.kind == "none" and modifier == "" and layer == "")
			or (option.kind == "modifier" and option.id == modifier and layer == "")
			or (option.kind == "layer" and option.id == layer) then
			return option
		end
	end
	return nil
end

--- Builds the Tap-Holds submenu: the feature switch, reset and disable-all,
--- then one row per key with its tap picker, hold picker and delay — the
--- Windows menu, on the engine this daemon runs. Every change writes the
--- user's tap_hold.toml (keys and delays) or config.toml (the switch and the
--- timings) and reloads the engine, so it is in force at once.
--- @param ctx table Menu context (ctx.tap_holds is the tap-hold manager).
--- @return table One menu entry with its submenu.
local function _build_tap_holds(ctx)
	local receive = ManifestMenu and ManifestMenu.group_receiver("top_level", "tap_holds")
	if not receive then return nil end
	local th = ctx.tap_holds
	if not th then
		local declared = ManifestMenu.template_rows("linux_tap_holds_absent_parent", {}, {}, {})
		if not declared or #declared ~= 1 then return nil end
		return declared[1]
	end
	local Writer = require("tap_hold.engine.writer")
	local HoldOptions = require("tap_hold.engine.hold_options")
	local KeyCatalog = require("tap_hold.engine.key_catalog")

	local function changed(ok)
		if not ok then SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end) end
		if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	end

	local keys = th.keys()
	local options = th.hold_options()
	local feature_on = th.feature_enabled() == true

	local capture_edit = th.capture_configuration_edit
	-- Runs while paused: a pause stops typing, not configuration (EDD-1). The
	-- manager's scope retires an editor across a pause or resume transition.
	local function edit_guard(setter_name)
		local setter = Writer[setter_name]
		if type(capture_edit) ~= "function" or type(setter) ~= "function" then return nil end
		local ok, scope = pcall(capture_edit)
		if not ok or type(scope) ~= "function" then return nil end
		local function ports_current()
			return ctx.tap_holds == th and th.capture_configuration_edit == capture_edit
				and package.loaded["tap_hold.engine.writer"] == Writer and Writer[setter_name] == setter
		end
		local function current()
			if not ports_current() then return false end
			local checked, live = pcall(scope)
			return checked and live == true and ports_current()
		end
		if not current() then return nil end
		return current, setter
	end

	--- Opens the searchable action picker for a key's tap.
	--- @param catalog_entry table The key's entry of the manager's key_catalog().
	--- @param current string The key's tap now.
	local function pick_tap(catalog_entry, current)
		local guard, setter = edit_guard("set_tap")
		if not guard then changed(false); return false end
		local key_id = catalog_entry.id
		local ok_picker, Picker = pcall(require, "shortcuts.ui.action_picker.bridge")
		if not ok_picker or type(Picker.open) ~= "function" then
			Logger.error(LOG, "Action picker is unavailable for the tap of '%s'.", key_id)
			return
		end
		local items = {}
		for _, id in ipairs(th.tap_actions()) do
			items[#items + 1] = { type = "action", id = id, label = _tap_hold_action_label(id, ctx.gestures) }
		end
		table.sort(items, function(left, right) return left.label < right.label end)
		if guard() ~= true then changed(false); return false end
		Picker.open({
			presentation_id = "tap_hold_action",
			presentation_suffix = _tap_hold_key_label(catalog_entry),
			current = current == "" and "__native__" or current,
			allow_native = true,
			native_label = i18n_safe("tap_hold.tap.none"),
			items = items,
		}, function(option)
			if guard() ~= true then changed(false); return false end
			local called, persisted = pcall(setter, key_id, option == "__native__" and "" or option, guard)
			local accepted = called and persisted == true
			changed(accepted)
			return accepted
		end)
	end

	--- Opens the shared action picker on a key's hold, listing what a hold can
	--- be: the options of [tap_hold.hold_picker] (the modifiers, their
	--- combinations and the navigation layer). A pick is written by the same
	--- set_hold as the former submenu; an id the hold does not offer, or a
	--- refused write, keeps the picker open.
	--- @param catalog_entry table The key's entry of the manager's key_catalog().
	--- @param current table|nil The key's hold option now.
	--- @return boolean opened
	local function pick_hold(catalog_entry, current)
		local key_id = catalog_entry.id
		local ok_picker, Picker = pcall(require, "shortcuts.ui.action_picker.bridge")
		if not ok_picker or type(Picker.open) ~= "function" then
			Logger.error(LOG, "Action picker is unavailable for the hold of '%s'.", key_id)
			return false
		end
		local items, by_id = HoldOptions.picker_items(options, i18n_safe, "linux")
		local opened = Picker.open({
			presentation_id = "tap_hold_hold_action",
			presentation_suffix = _tap_hold_key_label(catalog_entry),
			current = current and HoldOptions.picker_id(current) or "none",
			items = items,
		}, function(picked)
			local option = type(picked) == "string" and by_id[picked] or nil
			if not option then
				Logger.error(LOG, "The hold of '%s' does not offer the picked action '%s'.", key_id, tostring(picked))
				return false
			end
			local called, persisted = pcall(Writer.set_hold, key_id, option.kind, option.id)
			local accepted = called and persisted == true
			changed(accepted)
			return accepted
		end)
		if opened ~= true then
			Logger.error(LOG, "The hold picker of '%s' did not open.", key_id)
			return false
		end
		return true
	end

	--- Opens the shared action picker on one tap-dance slot of a key: a tap
	--- slot lists what a tap can be, a hold slot what a hold can be and then
	--- every tap action (run once when the hold starts). The picker's « none »
	--- row empties the slot, so the key no longer waits for that count.
	--- @param catalog_entry table The key's entry of the manager's key_catalog().
	--- @param field string The slot's field (shared_file.toml [tap_dance]).
	--- @param is_hold boolean Whether the slot is a hold.
	--- @param current string The slot's value now, "" when empty.
	--- @return boolean opened
	local function pick_dance(catalog_entry, field, is_hold, current)
		local guard, setter = edit_guard("set_dance_slot")
		if not guard then changed(false); return false end
		local key_id = catalog_entry.id
		local ok_picker, Picker = pcall(require, "shortcuts.ui.action_picker.bridge")
		if not ok_picker or type(Picker.open) ~= "function" then
			Logger.error(LOG, "Action picker is unavailable for the tap dance of '%s'.", key_id)
			return false
		end
		local items = {}
		if is_hold then items = HoldOptions.picker_items(options, i18n_safe, "linux") end
		local actions = {}
		for _, id in ipairs(th.tap_actions()) do
			actions[#actions + 1] = { type = "action", id = id, label = _tap_hold_action_label(id, ctx.gestures) }
		end
		table.sort(actions, function(left, right) return left.label < right.label end)
		for _, item in ipairs(actions) do items[#items + 1] = item end
		if guard() ~= true then changed(false); return false end
		return Picker.open({
			presentation_id = is_hold and "tap_hold_hold_action" or "tap_hold_action",
			presentation_suffix = _tap_hold_key_label(catalog_entry),
			current = current == "" and (is_hold and "none" or "__native__") or current,
			allow_native = not is_hold,
			native_label = i18n_safe("tap_hold.tap.none"),
			items = items,
		}, function(option)
			if guard() ~= true then changed(false); return false end
			local value = (option == "__native__" or option == "none") and "" or option
			local called, persisted = pcall(setter, key_id, field, value, guard)
			local accepted = called and persisted == true
			changed(accepted)
			return accepted
		end) == true
	end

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
	local function ask_delay(key_id, current_ms, global_ms)
		local guard, setter = edit_guard("set_threshold")
		if not guard then changed(false); return false end
		return prompt_text_async(i18n_safe("menu.tapholds.key_tap_delay_dialog_title"),
			string.format(i18n_safe("menu.tapholds.key_tap_delay_dialog_prompt"), global_ms),
			tostring(current_ms), function(value)
				if value == nil then return nil end
				local ValueCheck = require("settings.engine.value_check")
				local seconds = read_typed(ValueCheck.KEY.TAP_HOLD_KEYS_ANY_TIME_ACTIVATION_SECONDS, value, ValueCheck.INHERIT)
				if seconds == nil then return false end
				if rawequal(seconds, ValueCheck.INHERIT) then seconds = nil end
				return commit_typed(guard, function() return setter(key_id, seconds, guard) end)
			end) == true
	end

	--- Asks for the GLOBAL delay, in milliseconds: the delay of every key that has
	--- none of its own. A key with a delay of its own keeps it.
	local function ask_global_delay(current_ms)
		local guard, setter = edit_guard("set_global_threshold")
		if not guard then changed(false); return false end
		local default_ms = math.floor(require("tap_hold.engine.loader").GLOBAL_DEFAULT_SECONDS * 1000 + 0.5)
		return prompt_text_async(i18n_safe("menu.tapholds.tap_hold_dialog_title"),
			string.format(i18n_safe("menu.tapholds.tap_hold_dialog_prompt"), default_ms),
			tostring(current_ms), function(value)
				if value == nil then return nil end
				local seconds = read_typed(require("settings.engine.value_check").KEY.TAP_HOLD_TIME_ACTIVATION_SECONDS, value,
					require("tap_hold.engine.loader").GLOBAL_DEFAULT_SECONDS)
				if seconds == nil then return false end
				return commit_typed(guard, function() return setter(seconds, guard) end)
			end) == true
	end

	--- Asks how long a one-shot modifier waits for its key, in milliseconds
	--- (macOS's sticky delay row): 0 (no time limit) or a positive whole
	--- number, live once written. A negative or fractional answer is refused.
	local function ask_one_shot_delay(current_ms)
		local guard, setter = edit_guard("set_one_shot_timeout_ms")
		if not guard then changed(false); return false end
		return prompt_text_async(i18n_safe("menu.tapholds.sticky_dialog_title"),
			i18n_safe("menu.tapholds.sticky_dialog_prompt"), tostring(current_ms), function(value)
				if value == nil then return nil end
				-- The shared value check names the accepted range in its refusal.
				local ms = read_typed(require("settings.engine.value_check").KEY.TAP_HOLDS_STICKY_TIMEOUT_MS, value,
					require("menu.engine.manifest_reader").default_for(require("settings.engine.keys").KEY.TAP_HOLDS_STICKY_TIMEOUT_MS))
				if ms == nil then return false end
				return commit_typed(guard, function() return setter(ms, guard) end)
			end) == true
	end

	--- Persists how long a modifier key pressed alone still taps, live.
	--- @param ms number One of the feature's preset_values.
	--- @return boolean
	local function set_lone_tap(ms)
		local guard, setter = edit_guard("set_lone_tap_max_ms")
		if not guard then changed(false); return false end
		local call_ok, persisted = pcall(setter, ms, guard)
		if not call_ok or persisted ~= true then
			changed(false)
			return false
		end
		changed(true)
		return true
	end

	--- The window's caption: Off for the strict tap-hold, else its length.
	--- @param ms number
	--- @return string
	local function lone_tap_caption(ms)
		if ms == 0 then return i18n_safe("menu.tapholds.lone_tap_off") end
		return string.format(i18n_safe("menu.tapholds.lone_tap_up_to"), ms .. " ms")
	end

	--- Removes a key's own delay, so it follows the global delay again.
	local function reset_delay(key_id)
		local guard, setter = edit_guard("set_threshold")
		if not guard then changed(false); return false end
		local call_ok, persisted = pcall(setter, key_id, nil, guard)
		if not call_ok or persisted ~= true then
			changed(false)
			return false
		end
		changed(true)
		return true
	end

	--- The rows of one hand: its keys in the shared catalogue's order, each
	--- with its disable, tap, hold and delay rows. The manifest draws the two
	--- hand headers and the separator between the hands around them.
	--- @param hand string "left" or "right".
	--- @return table
	local function hand_rows(hand)
		local rows = {}
		for _, catalog_entry in ipairs(KeyCatalog.of_hand(th.key_catalog(), hand)) do
			local key_id = catalog_entry.id
			local entry = keys[key_id] or {}
			local active = keys[key_id] ~= nil and entry.enabled ~= false
			local tap = active and type(entry.tap_action) == "string" and entry.tap_action or ""
			local hold = active and _tap_hold_current_hold(options, entry) or options[1]
			local tap_label = _tap_hold_action_label(tap, ctx.gestures)
			local hold_label = hold and HoldOptions.label(hold, i18n_safe, "linux") or i18n_safe("tap_hold.hold.none")
			local configured = tap ~= "" or (hold ~= nil and hold.kind ~= "none")
			-- A key follows the global delay until the user gives it one of its own;
			-- `entry` carries the effective value either way.
			local own_delay = th.has_own_delay(key_id)
			local global_ms = math.floor(th.global_seconds() * 1000 + 0.5)
			local ms = own_delay and math.floor((tonumber(entry.time_activation_seconds) or 0) * 1000 + 0.5) or global_ms

			-- The tap-dance slots: { command, field, is_hold, caption getter }.
			local dance_rows = {}
			local dance_fields = th.tap_dance_fields()
			local Keys = require("settings.engine.keys")
			for count, suffix in pairs({ [2] = "DOUBLE_TAP", [3] = "TRIPLE_TAP", [4] = "QUADRUPLE_TAP" }) do
				dance_rows[#dance_rows + 1] = { Keys.COMMAND["TAP_HOLD_KEY_" .. suffix], dance_fields.taps[count], false }
			end
			for count, suffix in pairs({ [2] = "HOLD_AFTER_TAP", [3] = "HOLD_AFTER_DOUBLE_TAP", [4] = "HOLD_AFTER_TRIPLE_TAP" }) do
				dance_rows[#dance_rows + 1] = { Keys.COMMAND["TAP_HOLD_KEY_" .. suffix], dance_fields.holds[count], true }
			end
			local commands = {}
			local getters = {}
			for _, row in ipairs(dance_rows) do
				local command, field, is_hold = row[1], row[2], row[3]
				local value = active and type(entry[field]) == "string" and entry[field] or ""
				commands[command] = function() return pick_dance(catalog_entry, field, is_hold, value) end
				getters[command .. "_caption"] = function()
					if value == "" then return "—" end
					if is_hold then
						for _, option in ipairs(options) do
							if option.kind ~= "none" and option.id == value then
								return HoldOptions.label(option, i18n_safe, "linux")
							end
						end
					end
					return _tap_hold_action_label(value, ctx.gestures)
				end
			end
			local key_rows = ManifestMenu.template_rows("tap_hold_key_rows", {
				[require("settings.engine.keys").COMMAND.TAP_HOLD_KEY_NATIVE] = function() changed(Writer.set_native(key_id)) end,
				[require("settings.engine.keys").COMMAND.TAP_HOLD_KEY_TAP] = function() pick_tap(catalog_entry, tap) end,
				[require("settings.engine.keys").COMMAND.TAP_HOLD_KEY_HOLD_ACTION] = function() return pick_hold(catalog_entry, hold) end,
				[require("settings.engine.keys").COMMAND.TAP_HOLD_KEY_DELAY] = function() return ask_delay(key_id, ms, global_ms) end,
				[require("settings.engine.keys").COMMAND.TAP_HOLD_KEY_DELAY_USE_GLOBAL] = function() return reset_delay(key_id) end,
				[Keys.COMMAND.TAP_HOLD_KEY_DOUBLE_TAP] = commands[Keys.COMMAND.TAP_HOLD_KEY_DOUBLE_TAP],
				[Keys.COMMAND.TAP_HOLD_KEY_TRIPLE_TAP] = commands[Keys.COMMAND.TAP_HOLD_KEY_TRIPLE_TAP],
				[Keys.COMMAND.TAP_HOLD_KEY_QUADRUPLE_TAP] = commands[Keys.COMMAND.TAP_HOLD_KEY_QUADRUPLE_TAP],
				[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_TAP] = commands[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_TAP],
				[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_DOUBLE_TAP] = commands[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_DOUBLE_TAP],
				[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_TRIPLE_TAP] = commands[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_TRIPLE_TAP],
			}, {
				["tap_hold_key_double_tap_caption"] = getters[Keys.COMMAND.TAP_HOLD_KEY_DOUBLE_TAP .. "_caption"],
				["tap_hold_key_triple_tap_caption"] = getters[Keys.COMMAND.TAP_HOLD_KEY_TRIPLE_TAP .. "_caption"],
				["tap_hold_key_quadruple_tap_caption"] = getters[Keys.COMMAND.TAP_HOLD_KEY_QUADRUPLE_TAP .. "_caption"],
				["tap_hold_key_hold_after_tap_caption"] = getters[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_TAP .. "_caption"],
				["tap_hold_key_hold_after_double_tap_caption"] = getters[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_DOUBLE_TAP .. "_caption"],
				["tap_hold_key_hold_after_triple_tap_caption"] = getters[Keys.COMMAND.TAP_HOLD_KEY_HOLD_AFTER_TRIPLE_TAP .. "_caption"],
				["tap_hold_key_configured"] = function() return configured end,
				["tap_hold_key_tap_caption"] = function() return tap_label end,
				["tap_hold_key_hold_caption"] = function() return hold_label end,
				["tap_hold_key_delay_caption"] = function()
					if own_delay then return ms .. " ms" end
					return string.format(i18n_safe("menu.tapholds.key_tap_delay_inherited"), global_ms .. " ms")
				end,
				["tap_hold_key_global_delay_caption"] = function() return global_ms .. " ms" end,
				["tap_hold_key_delay_is_global"] = function() return not own_delay end,
				["tap_hold_key_delay_has_override"] = function() return own_delay end,
			}, {})
			if key_rows then

				rows[#rows + 1] = {
					label = _tap_hold_key_label(catalog_entry) .. "  :  "
						.. (configured and (tap_label .. "  /  " .. hold_label) or "—"),
					checked = configured or nil,
					items = key_rows,
				}
			end
		end
		return rows
	end

	local providers = {
		["tap_hold_global_delay"] = function()
			local global_ms = math.floor(th.global_seconds() * 1000 + 0.5)
			local rows = {}
			-- While the capture cannot remap, the renderer greys this submenu
			-- (requires = ["remap_runtime"]); the tray's Reload stays as its way
			-- out (tap_hold_runtime_reload_rows declares `fixes`).
			if require("menu.engine.capabilities").read("remap_runtime") == false
				and type(ctx.on_reload) == "function" then
				for _, row in ipairs(ManifestMenu.template_rows("tap_hold_runtime_reload_rows", {
					[require("settings.engine.keys").COMMAND.TAP_HOLD_RUNTIME_RELOAD] = function()
						-- The daemon owns the reload, as for the tray's Reload row: a
						-- refusal that is not a reload already in flight is said.
						Logger.info(LOG, "Reload requested from the Tap-Holds menu to start the capture again…")
						local ok, accepted = pcall(ctx.on_reload)
						local pending = ok and accepted == false and type(ctx.reload_in_flight) == "function"
							and ctx.reload_in_flight() == true
						if not ok or (accepted == false and not pending) then
							Logger.error(LOG, "Reload request was refused: %s.", tostring(accepted))
							require("settings.ui.reload_refusal").notify()
						end
					end,
				}, {}, {}) or {}) do
					-- Read by ui/menu/rebuild_owner, as on the tray's own Reload row.
					row.joins_reload = true
					rows[#rows + 1] = row
				end
			end
			rows[#rows + 1] = {
				label = string.format(i18n_safe("menu.tapholds.tap_hold_title"), global_ms .. " ms"),
				action = function() return ask_global_delay(global_ms) end,
			}
			return rows
		end,
		["tap_hold_one_shot_delay"] = function()
			local current_ms = th.one_shot_timeout_ms()
			return { {
				label = string.format(i18n_safe("menu.tapholds.sticky_title"), current_ms == 0
					and i18n_safe("menu.tapholds.sticky_no_limit") or current_ms .. " ms"),
				action = function() return ask_one_shot_delay(current_ms) end,
			} }
		end,
		["tap_hold_lone_tap"] = function()
			local current_ms = th.lone_tap_max_ms()
			-- The windows offered are the feature's preset_values, the one list the
			-- three drivers read; 0 is Off, the strict tap-hold.
			local offered = require("tap_hold.engine.lone_tap").choices(require("menu.engine.manifest_reader")
				.find_entry_by_path(require("settings.engine.keys").KEY.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS))
			local choices = {}
			for _, ms in ipairs(offered) do
				choices[#choices + 1] = {
					label = lone_tap_caption(ms),
					checked = ms == current_ms or nil,
					action = function() return set_lone_tap(ms) end,
				}
			end
			return { {
				label = string.format(i18n_safe("menu.tapholds.lone_tap_title"), lone_tap_caption(current_ms)),
				items = choices,
			} }
		end,
		["tap_hold_keys_left"] = function() return hand_rows("left") end,
		-- The right hand ends with why the Copilot key is no key here: it arrives
		-- as Super, Shift and F23, and this engine resolves one evdev key per
		-- tap-hold (tap_hold_copilot_rows; Windows reads the chord as one key).
		["tap_hold_keys_right"] = function()
			local rows = hand_rows("right")
			local hint = ManifestMenu.template_rows("tap_hold_copilot_rows", {}, {}, {})
			if type(hint) ~= "table" then error("the Linux Copilot key reason rows are not declared", 0) end
			for _, row in ipairs(hint) do rows[#rows + 1] = row end
			return rows
		end,
	}

	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	render_ctx.commands = {}
	for key, value in pairs(ctx.commands or {}) do render_ctx.commands[key] = value end
	-- The feature switch is persisted in config.toml ([tap_holds] enabled), as
	-- the Windows toggle is; turning it on also lifts a runtime « Disable all ».
	render_ctx.commands[require("settings.engine.keys").COMMAND.TAPHOLDS_TOGGLE] = function()
		local want = not feature_on
		local ok = Writer.set_enabled(want)
		if ok and want then ok = th.set_enabled(true) end
		changed(ok)
	end
	-- The scope's restore and clear, the first group after the switch, run the
	-- shared scope transaction at once: both files backed up, the engine
	-- acknowledging the candidate before it is published.
	local function apply_scope(mode)
		-- Runs while paused: a pause stops typing, not configuration (EDD-1).
		local committed = require("tap_hold.engine.scope").apply(mode)
		changed(committed)
		return committed
	end
	render_ctx.commands[require("settings.engine.keys").COMMAND.SCOPE_RESTORE] = function() return apply_scope("recommended") end
	render_ctx.commands[require("settings.engine.keys").COMMAND.SCOPE_CLEAR] = function() return apply_scope("clear") end
	render_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do render_ctx.state_getters[key] = value end
	render_ctx.state_getters["tapholds_enabled"] = function() return feature_on end

	-- The navigation layer: Ergopti Studio on the source's nav layer, applied
	-- through keyboard/engine/layers/nav_layer_save.lua.
	render_ctx.commands[require("settings.engine.keys").COMMAND.EDIT_NAV_LAYER] = function()
		if type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
			Logger.error(LOG, "No webview manager in the menu context — Ergopti Studio cannot open.")
			return
		end
		require("layouts.ui.layout_manager.bridge").open_editor_window(ctx.webview, { nav = true })
	end

	local rows = ManifestMenu
		and ManifestMenu.build("tap_holds_menu", "TapHolds", nil, nil, render_ctx, providers)
		or {}
	-- The parent row ticks like Shortcuts and Gestures: the same state as the switch.
	return receive(rows, { tapholds_enabled = function() return feature_on end })
end

M.build = _build_tap_holds

return M
