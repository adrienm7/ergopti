--- shortcuts/ui/menu/scope.lua

--- Applies complete shortcut intent through the existing native and source owners.
local M = {}
local Manifest = require("menu.engine.manifest_reader")
local Preferences = require("settings.engine.preferences.preferences")
local Scope = require("settings.engine.scope.preferences_scope")
local MOD_COMBOS = require("settings._generated.keys").KEY.MOD_COMBOS
local COMBINATIONS_MASTER = require("settings._generated.keys").KEY.CATEGORY_ENABLED_KEY_COMBINATIONS

local STATE_FIELDS = { "shortcuts", require("settings._generated.keys").LEAF.CHATGPT_URL, "shortcut_keys", "script_control_enabled", "script_control_shortcuts",
	-- The switches of the personal file's registered parts (personal_features.lua).
	"personal_shortcuts" }

-- [shortcuts.caps_word], its pointer kinds and its key kinds belong to their settings owner,
-- which names their state keys; the scope applies them through it.
local CapsWordAutoOff = require("keyboard.engine.capsword_auto_off")
local TableUtil = require("core.text.engine.table_util")
for _, key in ipairs({ CapsWordAutoOff.IDLE_KEY, CapsWordAutoOff.TERMINATORS_KEY,
	CapsWordAutoOff.POINTER_KEY, CapsWordAutoOff.KEYS_KEY }) do
	STATE_FIELDS[#STATE_FIELDS + 1] = key
end

-- [clipboard] belongs to the clipboard history, in the same way.
local ClipboardHistory = require("clipboard.engine.history_owner")
local CLIPBOARD_SECTION = require("settings._generated.keys").KEY.CLIPBOARD
for _, key in pairs(ClipboardHistory.STATE_KEYS) do STATE_FIELDS[#STATE_FIELDS + 1] = key end

-- The rows of the script chords' submenu: their section, and the parameters
-- of the bindings they dispatch under (shortcuts/engine/script_control.lua
-- BINDING_PREFIX).
local SCRIPT_CHORD_SECTION = require("settings._generated.keys").KEY.SHORTCUTS_SCRIPT_CONTROL
local SCRIPT_CHORD_PARAMETERS = "gestures.action_parameters." .. require("shortcuts.engine.script_control").BINDING_PREFIX

--- Whether a Shortcuts scope row belongs to the script chords' submenu, whose
--- restore and clear narrow the scope to it (config_scope_transaction `select`).
--- @param path string Configuration path of a scope row.
--- @return boolean
function M.script_chord_rows(path)
	return path == SCRIPT_CHORD_SECTION or path:sub(1, #SCRIPT_CHORD_SECTION + 1) == SCRIPT_CHORD_SECTION .. "."
		or path:sub(1, #SCRIPT_CHORD_PARAMETERS) == SCRIPT_CHORD_PARAMETERS
end

--- The rows of one modifier group of the keyboard slots (Option, Ctrl,
--- Ctrl+Shift, Cmd, Cmd+Shift), whose restore and clear narrow the scope to
--- the group's slots and the parameters of the bindings they dispatch under.
--- @param slot_ids table Array of the group's slot ids, as its submenu lists them.
--- @param binding_id function Slot id -> binding id (keyboard_shortcuts.binding_id).
--- @return function select Configuration path -> boolean.
function M.keyboard_group_rows(slot_ids, binding_id)
	assert(type(slot_ids) == "table" and #slot_ids > 0 and type(binding_id) == "function",
		"a keyboard group scope needs its slots and their binding identity")
	local paths, parameter_prefixes = {}, {}
	for _, slot in ipairs(slot_ids) do
		assert(type(slot) == "string" and slot ~= "", "keyboard group slot ids must be strings")
		paths["shortcuts.keyboard." .. slot] = true
		parameter_prefixes[#parameter_prefixes + 1] = "gestures.action_parameters." .. binding_id(slot) .. "__"
	end
	return function(path)
		if paths[path] then return true end
		for _, prefix in ipairs(parameter_prefixes) do
			if path:sub(1, #prefix) == prefix then return true end
		end
		return false
	end
end

local clone = TableUtil.deep_copy

--- Puts a row of CapsWord or of the clipboard history where its owner reads it.
--- @param row table The scope row: its section and key.
--- @param value any Its new value.
--- @param desired table The state being prepared.
--- @return boolean Whether one of the two owns the row.
local function own_row(row, value, desired)
	local path = row.section .. "." .. row.key
	if row.section == "shortcuts.caps_word.pointer" then
		desired[CapsWordAutoOff.POINTER_KEY][row.key] = value
	elseif row.section == "shortcuts.caps_word.keys" then
		desired[CapsWordAutoOff.KEYS_KEY][row.key] = value
	elseif row.section == require("settings._generated.keys").KEY.SHORTCUTS_CAPS_WORD then
		local flat = Preferences.flat_key_for(path)
		assert(flat ~= nil, "CapsWord scope row has no settings owner: " .. row.key)
		desired[flat] = value
	elseif row.section == CLIPBOARD_SECTION then
		local field = ClipboardHistory.STATE_KEYS[path]
		assert(field ~= nil, "clipboard scope row has no settings owner: " .. row.key)
		desired[field] = value
	else
		return false
	end
	return true
end

--- Creates an atomic scope without publishing a menu command or acquiring a second store.
--- ScriptControl's boot-owned eventtap posture is preserved independently of its action gate.
--- @param options table Real shortcut, parameter, native and preference transaction owners.
--- @return table owner Apply, pending and retained-compensation operations.
function M.new(options)
	local shortcuts, bindings, keyboard = options.shortcuts, options.bindings, options.keyboard
	local taps, script, gestures, state = options.tap_keys, options.script_control, options.gestures, options.state
	assert(type(options.start_script_control) == "function" and type(options.idle) == "function",
		"shortcut scope needs script-control acquisition and menu admission owners")
	local captured
	local function read_started(owner)
		local value = owner.is_started()
		assert(type(value) == "boolean", "shortcut native ownership is ambiguous")
		return value
	end
	local function apply_native(target)
		-- Quiesce both independent producers even if either teardown refuses.
		local script_stopped = script.stop()
		local bindings_stopped = shortcuts.pause_bindings("feature_toggle")
		if script_stopped ~= true or bindings_stopped ~= true then return false end
		if read_started(script) or read_started(bindings) or read_started(keyboard) then return false end
		local configuration = { shortcuts = { keyboard = target.keyboard, tap_keys = target.tap_keys } }
		if keyboard.apply_configuration(configuration, target.keyboard_claims) ~= true
			or taps.apply_configuration(configuration, gestures.is_assignable) ~= true then return false end
		for id, enabled in pairs(target.keys) do
			-- No `and … or`: a missing `enable` must be refused, never become `disable`.
			local lifecycle
			if enabled then lifecycle = bindings.enable else lifecycle = bindings.disable end
			if type(lifecycle) ~= "function" or lifecycle(id) ~= true
				or bindings.is_enabled(id) ~= enabled then return false end
		end
		if bindings.set_chatgpt_url(target.url) ~= true or bindings.get_chatgpt_url() ~= target.url then return false end
		for key, action in pairs(target.script_actions) do
			if script.set_shortcut_action(key, action) ~= true
				or script.get_shortcut_actions()[key] ~= action then return false end
		end
		if script.set_chords_enabled(target.script_chords_on) ~= true
			or script.chords_enabled() ~= target.script_chords_on then return false end
		for id, action in pairs(target.keyboard_expected) do if keyboard.get_action(id) ~= action then return false end end
		for id, action in pairs(target.tap_keys) do if taps.get_action(id) ~= action then return false end end
		if target.master and shortcuts.resume_bindings("feature_toggle", configuration, target.keyboard_claims) ~= true then return false end
		if target.script_started and options.start_script_control() ~= true then return false end
		if read_started(bindings) ~= target.master or read_started(keyboard) ~= target.master
			or read_started(script) ~= target.script_started then return false end
		return true
	end
	local function set_state(values)
		for _, key in ipairs(STATE_FIELDS) do state[key] = clone(values[key]) end
	end
	local ports = {}
	for key, value in pairs(options) do ports[key] = value end
	ports.scope, ports.demotion_feature = "shortcuts", "shortcuts"

	ports.transaction_factory = function(config)
		config.gestures = gestures
		-- The registered personal parts join the inventory, as Windows'
		-- PersonalShortcutScopePaths does; none before the personal file runs.
		config.owned_paths = function()
			local paths = clone(keyboard.get_owned_config_paths())
			local Personal = require("shortcuts.engine.personal_features")
			if Personal.is_initialised() then
				for _, path in ipairs(Personal.scope_paths()) do paths[#paths + 1] = path end
			end
			return paths
		end
		-- Ordinary resets preserve obsolete assignment parents until explicit
		-- cleanup; the script chords' submenu writes only its own leaves.
		local containers = config.select == nil and Preferences.SHORTCUT_CONTAINERS or nil
		-- [mod_combos] lives in tap_hold.toml and the key combinations' master
		-- is a remap state row: the remap engine applies the Shortcuts scope's
		-- combination section and master itself (tap_hold/engine
		-- REMAP_SCOPE_SECTIONS), so this config.toml transaction leaves both.
		local narrowed = config.select
		config.select = function(path)
			if path == MOD_COMBOS or path:sub(1, #MOD_COMBOS + 1) == MOD_COMBOS .. "." then return false end
			if path == COMBINATIONS_MASTER then return false end
			return narrowed == nil or narrowed(path) == true
		end
		config.parameter_name_owned = function(domain, name)
			if domain == "keyboard" and require("shortcuts.engine.physical_slots").is_namespace(name) then
				return keyboard.physical_slot_descriptor(name) ~= nil
			end
			return nil
		end
		config.prepare_rows = function(source, rows)
			return Preferences.prepare_shortcut_updates(source, rows, containers)
		end
		return Scope.new(config)
	end
	ports.runtime = {
		capture = function()
			assert(options.idle() == true and script.is_pause_transition_pending() == false
				and shortcuts.has_bindings_pause_debt() == false, "shortcut scope has unsettled ownership")
			local assignments, claims = keyboard.get_configuration_intent()
			local native = { master = read_started(bindings), script_started = read_started(script),
				keyboard = assignments, keyboard_claims = claims,
				keyboard_expected = clone(keyboard.get_assignments()), tap_keys = {}, keys = {},
				script_actions = script.get_shortcut_actions(), script_chords_on = script.chords_enabled(),
				url = bindings.get_chatgpt_url() }
			assert(read_started(keyboard) == native.master, "shortcut children have inconsistent native posture")
			taps.ensure_loaded(gestures.is_assignable)
			for _, key in ipairs(taps.keys()) do native.tap_keys[key.id] = taps.get_action(key.id) end
			for _, row in ipairs(bindings.list_shortcuts()) do
				if Manifest.has_default("shortcuts.keys." .. row.id) then
					local value = bindings.is_enabled(row.id)
					assert(type(value) == "boolean", "shortcut preference posture is unavailable")
					native.keys[row.id] = value
				end
			end
			local desired = {}
			for _, key in ipairs(STATE_FIELDS) do desired[key] = clone(state[key]) end
			-- What CapsWord runs is its owner's, as each native posture above is.
			for key, value in pairs(CapsWordAutoOff.current_values()) do desired[key] = value end
			for key, value in pairs(ClipboardHistory.current_values()) do desired[key] = value end
			captured = { native = native, state = desired }
			return captured
		end,
		apply = function(_, updates)
			local native, desired = clone(captured.native), clone(captured.state)
			local reload_sequences = false
			desired.shortcut_keys = desired.shortcut_keys or {}
			desired.script_control_shortcuts = desired.script_control_shortcuts or {}
			desired.personal_shortcuts = desired.personal_shortcuts or {}
			for _, row in ipairs(updates) do
				if row.section ~= require("settings._generated.keys").KEY.GESTURES_ACTION_PARAMETERS then
					local value = row.value
					if row.delete then
						if row.section == require("settings._generated.keys").KEY.SHORTCUTS_KEYBOARD and keyboard.physical_slot_descriptor(row.key) ~= nil then value = "none"
						else value = Manifest.default_for(row.section .. "." .. row.key) end
					end
					if row.section == require("settings._generated.keys").KEY.SHORTCUTS_KEYBOARD then
						native.keyboard_expected[row.key] = value
						if row.delete then
							native.keyboard[row.key], native.keyboard_claims[row.key] = nil, nil
						else
							native.keyboard[row.key], native.keyboard_claims[row.key] = value, true
						end
					elseif row.section == require("settings._generated.keys").KEY.SHORTCUTS_TAP_KEYS then native.tap_keys[row.key] = value
					elseif row.section == require("settings._generated.keys").KEY.SHORTCUTS_KEYS then
						assert(native.keys[row.key] ~= nil, "scope key has no native binding owner: " .. row.key)
						native.keys[row.key], desired.shortcut_keys[row.key] = value, value
					elseif row.section == require("settings._generated.keys").KEY.SHORTCUTS_SCRIPT_CONTROL then
						if row.key == "chords_enabled" then desired.script_control_enabled = value
						else desired.script_control_shortcuts[row.key] = value end
					elseif row.section == "shortcuts" and row.key == "enabled" then native.master, desired.shortcuts = value, value
					elseif row.section == "shortcuts" and row.key == require("settings._generated.keys").LEAF.CHATGPT_URL then native.url, desired.chatgpt_url = value, value
					elseif row.section == require("shortcuts.engine.personal_features").PATH_PREFIX then
						-- A part's switch is read when it runs: the state is its owner.
						desired.personal_shortcuts[row.key] = value
					elseif row.section == require("settings._generated.keys").KEY.SHORTCUTS_SEQUENCE_SETTINGS
						or row.section == require("settings._generated.keys").KEY.SHORTCUTS_SEQUENCES then
						-- config.toml is the store of these rows: the sequence adapter reads
						-- them again once the scope has written it.
						reload_sequences = true
					elseif own_row(row, value, desired) then -- Held by the state of its owner.
					else error("shortcut scope has no runtime owner: " .. row.section .. "." .. row.key) end
				end
			end
			-- The switch off keeps every slot's action (a clear writes "none" in
			-- each slot, since an absent slot starts with its preset).
			for key in pairs(native.script_actions) do
				local value = desired.script_control_shortcuts[key]
				if Manifest.has_default("shortcuts.script_control." .. key) then
					assert(type(value) == "string" and (value == "none" or gestures.is_assignable(value)),
						"invalid script action in scope candidate")
					native.script_actions[key] = value
				end
			end
			assert(type(desired.script_control_enabled) == "boolean", "invalid script chords switch in scope candidate")
			native.script_chords_on = desired.script_control_enabled
			-- The CapsWord settings compile before any native publication; a
			-- refused native step puts the previous ones back.
			if CapsWordAutoOff.apply_state(desired) ~= true then return false end
			if apply_native(native) ~= true then
				CapsWordAutoOff.apply_state(captured.state)
				return false
			end
			-- Last: turning the history off forgets it, which nothing could put back.
			if ClipboardHistory.apply_state(desired) ~= true then return false end
			set_state(desired)
			if reload_sequences then
				require("core.timing.engine.deferred_work").after(0, function()
					require("shortcuts.engine.sequences").reload()
				end, "shortcut scope sequences")
			end
			return true
		end,
		restore = function(snapshot)
			if CapsWordAutoOff.apply_state(snapshot.state) ~= true then return false end
			if ClipboardHistory.apply_state(snapshot.state) ~= true then return false end
			if apply_native(snapshot.native) ~= true then return false end
			set_state(snapshot.state)
			return true
		end,
	}
	local owner = require("settings.ui.menu.scoped_preferences").new(ports)
	return owner
end

return M
