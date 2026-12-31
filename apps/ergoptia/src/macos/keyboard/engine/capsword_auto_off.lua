--- keyboard/engine/capsword_auto_off.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Settings (macOS)
--- DESCRIPTION:
--- Owns the [shortcuts.caps_word] settings on macOS: their menu-state keys,
--- their manifest defaults and the compiled shared policy
--- (common/keyboard/engine/caps_word_auto_off.lua) that keyboard/engine/runtime/watchers.lua asks
--- for every keystroke and pointer event while CapsWord is on.
---
--- FEATURES & RATIONALE:
--- 1. No Local Lists: the pointer kinds and the key kinds are the macOS entries of
---    their manifest sections, each held as one table keyed by kind; the
---    delimiters are the hotstring catalogue's keys (through the policy); the
---    defaults are the manifest's.
--- 2. Live Apply: apply_state() recompiles from the menu state, so a menu change
---    reaches the next event without restarting the Karabiner lease watcher.
--- 3. Fail Fast: a state the policy refuses keeps the previous policy and is
---    reported as an ERROR; the loader has already read an outdated stored value
---    as its default, so a refusal here is a driver defect, never user data.
--- ==============================================================================

local M = {}

local Logger   = require("core.logger.engine.logger")
local Manifest = require("menu.engine.manifest_reader")
local Policy   = require("keyboard.engine.caps_word_auto_off")
local TableUtil = require("core.text.engine.table_util")
local ConfigKeys = require("settings._generated.keys")

local LOG = "capsword"
local PLATFORM = "hs"
local SECTION = ConfigKeys.KEY.SHORTCUTS_CAPS_WORD
local POINTER_SECTION = "shortcuts.caps_word.pointer"
local KEYS_SECTION = SECTION .. ".keys"

--- Menu-state key of the inactivity delay.
M.IDLE_KEY = "caps_word_idle_timeout_seconds"
--- Menu-state key of the delimiter list.
M.TERMINATORS_KEY = "caps_word_terminators"
--- Menu-state key of the pointer table (kind -> boolean).
M.POINTER_KEY = "caps_word_pointer"
--- Menu-state key of the key-kind table (kind -> boolean).
M.KEYS_KEY = KEYS_SECTION:gsub("^shortcuts%.", ""):gsub("%.", "_")

--- Whether a declaration exists on this driver.
--- @param entry table Manifest declaration.
--- @return boolean
local function on_this_platform(entry)
	for _, platform in ipairs(entry.platforms or {}) do
		if platform == PLATFORM then return true end
	end
	return false
end

--- The kinds this driver declares in one section, in manifest order.
--- @param section string Dotted manifest section.
--- @return table kinds
local function declared_kinds(section)
	local kinds = {}
	for _, entry in ipairs(Manifest.declared_section_entries(section)) do
		if on_this_platform(entry) then kinds[#kinds + 1] = entry.id end
	end
	assert(#kinds > 0, "the manifest declares no macOS kind in " .. section)
	return kinds
end

local POINTER_KINDS = declared_kinds(POINTER_SECTION)
local KEY_KINDS = declared_kinds(KEYS_SECTION)

--- The declared pointer kinds, in manifest order (a detached copy).
--- @return table kinds
function M.pointer_kinds()
	local copy = {}
	for index, kind in ipairs(POINTER_KINDS) do copy[index] = kind end
	return copy
end

--- Detached copy of one setting value.
local function copy_value(value)
	if type(value) ~= "table" then return value end
	return TableUtil.shallow_copy(value)
end

--- Detached copy of the owned keys of a menu state.
--- @param state table Menu state (flat keys).
--- @return table values
local function owned_values(state)
	return {
		[M.IDLE_KEY] = copy_value(state[M.IDLE_KEY]),
		[M.TERMINATORS_KEY] = copy_value(state[M.TERMINATORS_KEY]),
		[M.POINTER_KEY] = copy_value(state[M.POINTER_KEY]),
		[M.KEYS_KEY] = copy_value(state[M.KEYS_KEY]),
	}
end

--- Detached manifest defaults, keyed by menu-state key (Preferences folds every
--- core module's DEFAULT_STATE into the boot state).
local function manifest_defaults()
	local pointer, keys = {}, {}
	for _, kind in ipairs(POINTER_KINDS) do
		pointer[kind] = Manifest.default_for(POINTER_SECTION .. "." .. kind)
	end
	for _, kind in ipairs(KEY_KINDS) do keys[kind] = Manifest.default_for(KEYS_SECTION .. "." .. kind) end
	return {
		[M.IDLE_KEY] = Manifest.default_for(SECTION .. ".idle_timeout_seconds"),
		[M.TERMINATORS_KEY] = Manifest.default_for(SECTION .. ".terminators"),
		[M.POINTER_KEY] = pointer,
		[M.KEYS_KEY] = keys,
	}
end

M.DEFAULT_STATE = manifest_defaults()





-- ========================================
-- ========================================
-- ======= 1/ Compiled Policy Owner =======
-- ========================================
-- ========================================

--- Compiles the policy values a menu-state table holds.
--- @param state table Menu state (flat keys).
--- @return table|nil policy
--- @return string|nil reason
local function compile_state(state)
	if type(state) ~= "table" then return nil, "invalid_settings" end
	return Policy.compile({
		idle_timeout_seconds = state[M.IDLE_KEY],
		terminators = state[M.TERMINATORS_KEY],
		pointer = state[M.POINTER_KEY],
		key_kinds = state[M.KEYS_KEY],
	}, POINTER_KINDS)
end

local _policy = assert(compile_state(M.DEFAULT_STATE), "the manifest CapsWord defaults do not compile")
local _values = owned_values(M.DEFAULT_STATE)

-- The one owner that must re-time a running session when the policy changes.
local _observer = nil

--- Registers (or, with nil, clears) the callback run after every accepted
--- policy change, including the rollback of a refused save.
--- @param observer function|nil Callback taking no argument.
--- @return boolean accepted
function M.set_observer(observer)
	if observer ~= nil and type(observer) ~= "function" then
		Logger.error(LOG, "CapsWord policy observer must be a function or nil.")
		return false
	end
	_observer = observer
	return true
end

--- Applies the CapsWord settings of one menu state.
--- @param state table Menu state (flat keys).
--- @return boolean applied True when the state compiled and is now current.
function M.apply_state(state)
	local policy, reason = compile_state(state)
	if not policy then
		Logger.error(LOG, "CapsWord auto-off settings refused (%s); the previous ones stay in force.",
			tostring(reason))
		return false
	end
	_policy = policy
	_values = owned_values(state)
	local enabled = {}
	for _, kind in ipairs(POINTER_KINDS) do
		if policy.pointer[kind] then enabled[#enabled + 1] = kind end
	end
	local enabled_keys = {}
	for _, kind in ipairs(KEY_KINDS) do
		if policy.key_kinds[kind] then enabled_keys[#enabled_keys + 1] = kind end
	end
	Logger.debug(LOG, "CapsWord auto-off: delay=%ss, delimiters=[%s], keys=[%s], pointer=[%s].",
		tostring(state[M.IDLE_KEY]), table.concat(state[M.TERMINATORS_KEY], ","),
		table.concat(enabled_keys, ","), table.concat(enabled, ","))
	if _observer then
		local ok, err = pcall(_observer)
		if not ok then Logger.error(LOG, "CapsWord policy observer raised: %s.", tostring(err)) end
	end
	return true
end

--- The compiled policy in force.
--- @return table policy
function M.policy()
	return _policy
end

--- The settings in force, by menu-state key (a detached copy), for an owner
--- that must restore exactly what runs (the Shortcuts scope transaction).
--- @return table values
function M.current_values()
	return owned_values(_values)
end

return M
