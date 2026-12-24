--- tap_hold/engine/keyboards_apart.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart (macOS)
--- DESCRIPTION:
--- Reads the `[keyboards]` tables of tap_hold.toml into the bindings the
--- Karabiner generator builds rules from (keyboard/engine/runtime/
--- keyboard_rules.lua): the tap-hold keys that do something else on one keyboard.
---
--- FEATURES & RATIONALE:
--- 1. A key is named by its physical code, never by position: Karabiner takes
---    the same HID key on every keyboard, so `AltLeft` is left Option on a Mac
---    keyboard and Alt on a PC one, as printed.
--- 2. A file without such a table reads nothing more: the physical-key registry
---    stays on disk.
--- ==============================================================================

local M = {}

local Keyboards = require("tap_hold.engine.keyboards")
local LEAF = require("settings.engine.keys").LEAF
local Logger = require("core.logger.engine.logger")
local Outdated = require("settings.engine.migration.outdated")
local TapHoldFile = require("tap_hold.engine.file")
local ValueCheck = require("settings.engine.value_check")

local LOG = "karabiner"
local KEY_DELAY_KEY = ValueCheck.KEY.TAP_HOLD_KEYS_ANY_TIME_ACTIVATION_SECONDS

--- The macOS tap-hold keys by physical code: { CapsLock = "caps_lock" }.
--- @param key_defs table tap_hold_keys.json.
--- @return table
local function key_ids_by_code(key_defs)
	local ids, by_code = {}, {}
	for _, key_def in ipairs(key_defs) do ids[key_def.from.key_code] = key_def.id end
	for code, record in pairs(TapHoldFile.physical_keys()) do
		local id = type(record.karabiner) == "table" and ids[record.karabiner.key_code]
		if id then by_code[code] = id end
	end
	return by_code
end

--- One key's binding, an empty slot spelled as the generator reads it. A delay
--- it cannot deploy is reported; the key then follows the global one.
--- @return table
local function binding_of(entry, segments, path, key_id)
	local binding = TapHoldFile.key_binding(entry, table.concat(segments, "."), path, key_id)
	binding.tap, binding.hold = binding.tap or "none", binding.hold or "none"
	local seconds = entry[LEAF.TIME_ACTIVATION_SECONDS]
	local checked = seconds ~= nil and ValueCheck.check_value(ValueCheck.declaration(KEY_DELAY_KEY), seconds)
	if checked and not checked.ok then
		segments[#segments + 1] = LEAF.TIME_ACTIVATION_SECONDS
		Outdated.report_in_file(path, segments, string.format("a key's delay is refused (%s, %s..%s s); the key follows the global delay",
			checked.reason, tostring(checked.min), tostring(checked.max)), Logger)
		binding.timeout_ms = nil
	end
	return binding
end

--- Reads the keyboards set apart.
--- @param document table The decoded file, or its model, which carries the
---   section as it is.
--- @param shapes table|nil Its shape receipt.
--- @param key_defs table tap_hold_keys.json.
--- @param path string The file, named by warnings.
--- @return table|nil keyboards id -> { macOS key id -> binding }; nil when no key
---   is set apart.
function M.read(document, shapes, key_defs, path)
	local read = Keyboards.read(document,
		function(value) return type(value) == "table" and not (shapes and shapes.arrays[value]) end,
		function(segments, detail) Outdated.report_in_file(path, segments, detail, Logger) end)
	if not read then return nil end
	local key_ids, result = key_ids_by_code(key_defs), {}
	for id, keyboard in pairs(read) do
		local bindings = {}
		for code, entry in pairs(keyboard.keys) do
			local key_id = key_ids[code]
			if key_id then
				bindings[key_id] = binding_of(entry, { Keyboards.SECTION, id, "keys", code }, path, key_id)
			else
				Logger.info(LOG, "Key '%s' set apart on '%s' is no tap-hold key: this build leaves it to the keyboard.", code, id)
			end
		end
		if next(keyboard.chords) then
			Logger.info(LOG, "The chords set apart on '%s' are kept in the file: this build does not run them.", id)
		end
		if next(bindings) then result[id] = bindings end
	end
	return next(result) and result or nil
end

--- Every tap-hold binding of a configuration, for a reader that asks what any
--- key can run, whichever keyboard it is on.
--- @param state table { tap_hold_config, keyboards_apart }.
--- @return table bindings Key id -> binding; the general table itself when no
---   keyboard is set apart.
function M.all_bindings(state)
	if not state.keyboards_apart then return state.tap_hold_config end
	local all = {}
	for key_id, binding in pairs(state.tap_hold_config) do all[key_id] = binding end
	for id, bindings in pairs(state.keyboards_apart) do
		for key_id, binding in pairs(bindings) do all[Keyboards.binding(id, key_id)] = binding end
	end
	return all
end

return M
