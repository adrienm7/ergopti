--- common/shortcuts/engine/sequences/config.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Configuration
--- DESCRIPTION:
--- Turns the decoded config.toml of a Lua driver into the engine's options:
--- the [shortcuts.sequences] bindings, the [shortcuts.sequence_groups] names
--- and the [shortcuts.sequence_settings] rows, each absent value taken from
--- its single source (the timing registry for the timings, the manifest for
--- the others).
---
--- FEATURES & RATIONALE:
--- 1. One reader for macOS and Linux: both name their timing registry reader
---    core.timing.engine.timings; the driver passes its manifest reader only
---    (project-no-lua-function-is-written-twice).
--- 2. Fails fast on a malformed setting; a malformed binding is not raised but
---    handed to the engine, whose check() reports it as invalid, so one bad
---    line never disables the others and is still named in the log.
--- 3. Bindings are sorted by trigger, so which of two conflicting bindings is
---    kept does not depend on the TOML decoder's table order.
--- 4. A trigger the manifest binds out of the box (release-left_ctrl-left_shift) is added when
---    the user's table does not name it, after the user's own bindings, so a
---    conflict refuses the default and never the user's choice. "none" switches
---    a trigger off.
--- ==============================================================================

local Keys = require("settings._generated.keys")

local M = {}

local KEY, LEAF = Keys.KEY, Keys.LEAF

-- The action of a trigger that is switched off, as in every binding table.
M.NO_ACTION = require("shortcuts.engine.sequences.sequences_data").no_action

--- The parameter-store identity of a sequence binding (keyboard__<slot> twin).
--- @param trigger string
--- @return string
function M.binding_id(trigger)
	return "sequence__" .. trigger
end

--- Reads a nested table by its dotted configuration key.
local function section(decoded, dotted)
	local node = decoded
	for part in dotted:gmatch("[^.]+") do
		if type(node) ~= "table" then return nil end
		node = node[part]
	end
	return node
end

--- The timing registry's value of a sequence timing the user has not set: its
--- [shortcut_sequences] key is the setting's leaf (one name, two files).
--- @param leaf string A LEAF of shortcuts.sequence_settings.
--- @return number ms
local function default_timing(leaf)
	local Timings = require("core.timing.engine.timings")
	local defaults = {
		[LEAF.DOUBLE_TAP_WINDOW_MS] = Timings.ms("shortcut_sequences", "double_tap_window_ms"), -- config-key-literal-ok: a timing registry key
		[LEAF.NEXT_KEY_TIMEOUT_MS] = Timings.ms("shortcut_sequences", "next_key_timeout_ms"), -- config-key-literal-ok: a timing registry key
		[LEAF.HINT_DELAY_MS] = Timings.ms("shortcut_sequences", "hint_delay_ms"), -- config-key-literal-ok: a timing registry key
	}
	return assert(defaults[leaf], "shortcut sequences: no timing for " .. tostring(leaf))
end

--- Raises a configuration error naming the setting.
local function refuse(key, value, expected)
	error("shortcut sequences: " .. key .. " must be " .. expected .. ", got " .. tostring(value), 0)
end

--- Reads the bindings: the user's own, sorted by trigger, then the triggers the
--- manifest binds out of the box and the user's table does not name.
--- @param decoded table The decoded config.toml.
--- @param manifest_rows function (section) -> array of { id, default }.
--- @return table bindings Array of { trigger, action, swallow?, scope?, shipped? }.
function M.bindings(decoded, manifest_rows)
	local raw = section(decoded, KEY.SHORTCUTS_SEQUENCES) or {}
	if type(raw) ~= "table" then refuse(KEY.SHORTCUTS_SEQUENCES, raw, "a table") end
	local bindings, triggers = {}, {}
	for trigger in pairs(raw) do triggers[#triggers + 1] = tostring(trigger) end
	table.sort(triggers)
	for _, trigger in ipairs(triggers) do
		local value = raw[trigger]
		local binding = { trigger = trigger }
		if type(value) == "string" then
			binding.action = value
		elseif type(value) == "table" then
			binding.action, binding.swallow = value.action, value.swallow == true
			if value.scope ~= nil and value.scope ~= "all" then
				binding.scope = { mode = value.scope, apps = value.apps }
			end
		end
		if binding.action ~= M.NO_ACTION then bindings[#bindings + 1] = binding end
	end
	for _, row in ipairs(manifest_rows(KEY.SHORTCUTS_SEQUENCES)) do
		if raw[row.id] == nil and row.default ~= M.NO_ACTION then
			bindings[#bindings + 1] = { trigger = row.id, action = row.default, shipped = true }
		end
	end
	return bindings
end

--- Builds the engine options from a decoded configuration.
--- @param decoded table The decoded config.toml ({} when absent).
--- @param deps table { manifest_default = function(dotted_key) -> value,
---   manifest_rows = function(section) -> array of { id, default }, driver = string, slots = { slot ids } }.
--- @return table options Engine.new options, plus hints_on, hint_wait_ms and groups.
function M.options(decoded, deps)
	assert(type(decoded) == "table", "shortcut sequences: decoded configuration required")
	assert(type(deps) == "table" and type(deps.manifest_default) == "function"
		and type(deps.manifest_rows) == "function", "shortcut sequences: manifest reader required")
	local settings = section(decoded, KEY.SHORTCUTS_SEQUENCE_SETTINGS) or {}
	if type(settings) ~= "table" then refuse(KEY.SHORTCUTS_SEQUENCE_SETTINGS, settings, "a table") end

	local function timing(leaf, key)
		local value = settings[leaf]
		if value == nil then return default_timing(leaf) end
		if type(value) ~= "number" or value ~= math.floor(value) or value < 0 then
			refuse(key, value, "a whole number of milliseconds")
		end
		return value
	end
	local function setting(leaf, key, kind)
		local value = settings[leaf]
		if value == nil then value = deps.manifest_default(key) end
		if type(value) ~= kind then refuse(key, value, "a " .. kind) end
		return value
	end

	local bindings = M.bindings(decoded, deps.manifest_rows)

	local groups = {}
	local raw_groups = section(decoded, KEY.SHORTCUTS_SEQUENCE_GROUPS) or {}
	if type(raw_groups) ~= "table" then refuse(KEY.SHORTCUTS_SEQUENCE_GROUPS, raw_groups, "a table") end
	for prefix, label in pairs(raw_groups) do
		if type(label) == "string" and label ~= "" then groups[tostring(prefix)] = label end
	end

	return {
		bindings = bindings,
		groups = groups,
		driver = deps.driver,
		slots = deps.slots,
		leader = setting(LEAF.LEADER, KEY.SHORTCUTS_SEQUENCE_SETTINGS_LEADER, "string"),
		unknown = setting(LEAF.UNKNOWN_CONTINUATION, KEY.SHORTCUTS_SEQUENCE_SETTINGS_UNKNOWN_CONTINUATION, "string"),
		hints_on = setting(LEAF.SHOW_HINTS, KEY.SHORTCUTS_SEQUENCE_SETTINGS_SHOW_HINTS, "boolean"),
		double_window_ms = timing(LEAF.DOUBLE_TAP_WINDOW_MS, KEY.SHORTCUTS_SEQUENCE_SETTINGS_DOUBLE_TAP_WINDOW_MS),
		step_wait_ms = timing(LEAF.NEXT_KEY_TIMEOUT_MS, KEY.SHORTCUTS_SEQUENCE_SETTINGS_NEXT_KEY_TIMEOUT_MS),
		hint_wait_ms = timing(LEAF.HINT_DELAY_MS, KEY.SHORTCUTS_SEQUENCE_SETTINGS_HINT_DELAY_MS),
	}
end

--- Marks the configuration leaves the reader owns, for the outdated-key report.
--- @param decoded table
--- @param mark function(...segments)
function M.mark_config_reads(decoded, mark)
	for _, dotted in ipairs({ KEY.SHORTCUTS_SEQUENCES, KEY.SHORTCUTS_SEQUENCE_GROUPS }) do
		local node = section(decoded, dotted)
		if type(node) == "table" then
			for name in pairs(node) do mark("shortcuts", dotted:match("[^.]+$"), tostring(name)) end
		end
	end
	local settings = section(decoded, KEY.SHORTCUTS_SEQUENCE_SETTINGS)
	if type(settings) == "table" then
		for name in pairs(settings) do mark("shortcuts", LEAF.SEQUENCE_SETTINGS, tostring(name)) end
	end
end

return M
