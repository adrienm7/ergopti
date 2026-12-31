--- tap_hold/engine/keyboards_apart.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart (macOS)
--- DESCRIPTION:
--- Reads the `[keyboards]` tables of tap_hold.toml into the bindings the
--- Karabiner generator builds rules from (keyboard/engine/runtime/
--- keyboard_rules.lua): the keys and chords that do something else on one keyboard.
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
local LEAF = require("settings._generated.keys").LEAF
local Logger = require("core.logger.engine.logger")
local Outdated = require("settings.engine.migration.outdated")
local TableUtil = require("core.text.engine.table_util")
local TapHoldFile = require("tap_hold.engine.file")
local ValueCheck = require("settings.engine.value_check")

local LOG = "karabiner"
local KEY_DELAY_KEY = ValueCheck.KEY.TAP_HOLD_KEYS_ANY_TIME_ACTIVATION_SECONDS

-- The modifier keys, by the chord modifier each is: a chord ends with none of them.
local MODIFIER_KEYS = { ShiftLeft = true, ShiftRight = true, ControlLeft = true, ControlRight = true,
	AltLeft = true, AltRight = true, MetaLeft = true, MetaRight = true }

-- What Karabiner calls the HID pages it takes a number of, by page. The keyboard
-- page's modifier keys keep their names, whose rules know them as modifiers.
local FIELD_OF_PAGE = { [0x07] = "key_code", [0x0c] = "consumer_key_code" }
local FIRST_MODIFIER_USAGE, LAST_MODIFIER_USAGE = 0xe0, 0xe7

--- The definition of a key named by its HID usage: Karabiner takes the number.
--- @return table|nil
local function usage_definition(code)
	local page, usage = Keyboards.parse_usage(code)
	local field = page and FIELD_OF_PAGE[page]
	if field == nil or page == 0x07 and usage >= FIRST_MODIFIER_USAGE and usage <= LAST_MODIFIER_USAGE then return nil end
	return { id = code, label = code, added = true, typing = true, from = { [field] = usage, modifiers = { optional = { "caps_lock" } } } }
end

--- The Karabiner definition of each key by its physical code: the tap-hold
--- catalogue's own, whose rules then apply, else one that types. The latter is
--- itself while a modifier is held, so Command+A stays Command+A when only KeyA
--- is set: its `from` accepts Caps Lock alone.
--- @param key_defs table tap_hold_keys.json.
--- @return table by_code { CapsLock = its entry of key_defs, KeyA = { id = "KeyA",
---   label, from, typing = true, added = true } }
local function definitions_by_code(key_defs)
	local catalogued, by_code = {}, {}
	for _, key_def in ipairs(key_defs) do catalogued[key_def.from.key_code] = key_def end
	for code, record in pairs(TapHoldFile.physical_keys()) do
		local named = type(record.karabiner) == "table" and (record.kind or "key") == "key" and record.karabiner or nil
		if named then
			by_code[code] = catalogued[named.key_code] or { id = code, label = code, added = true, typing = not MODIFIER_KEYS[code],
				from = { key_code = named.key_code, consumer_key_code = named.consumer_key_code,
					modifiers = { optional = { MODIFIER_KEYS[code] and "any" or "caps_lock" } } } }
		end
	end
	return setmetatable(by_code, { __index = function(_, code) return usage_definition(code) end })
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

--- One keyboard's keys.
--- @return table keys key id -> binding
--- @return table definitions Array of the definitions the catalogue lacks.
local function keys_of(id, stored, by_code, path)
	local keys, definitions = {}, {}
	for _, code in ipairs(TableUtil.sorted_keys(stored)) do
		local key_def = by_code[code]
		if key_def then
			keys[key_def.id] = binding_of(stored[code], { Keyboards.SECTION, id, "keys", code }, path, key_def.id)
			if key_def.added then definitions[#definitions + 1] = key_def end
		else
			Logger.info(LOG, "Key '%s' set apart on '%s' is unknown to this build: it stays the keyboard's.", code, id)
		end
	end
	return keys, definitions
end

--- One keyboard's chords.
--- @return table Array of { name, mods, from, key_id = the tap-hold key it ends with, tap }.
local function chords_of(id, stored, by_code, path)
	local chords = {}
	for _, name in ipairs(TableUtil.sorted_keys(stored)) do
		local chord, segments = Keyboards.parse_chord(name), { Keyboards.SECTION, id, "chords", name }
		local key_def = by_code[chord.code]
		if MODIFIER_KEYS[chord.code] then
			Outdated.report_in_file(path, segments, "a chord ends with a key that is no modifier", Logger)
		elseif key_def then
			local binding = TapHoldFile.key_binding({ tap_action = stored[name] }, table.concat(segments, "."), path, key_def.id)
			chords[#chords + 1] = { name = name, mods = chord.mods, from = key_def.from,
				key_id = not key_def.added and key_def.id or nil, tap = binding.tap or "none" }
		else
			Logger.info(LOG, "Chord '%s' set apart on '%s' is unknown to this build: it stays the keyboard's.", name, id)
		end
	end
	return chords
end

--- Reads the keyboards set apart.
--- @param document table The decoded file, or its model, which carries the
---   section as it is.
--- @param shapes table|nil Its shape receipt.
--- @param key_defs table tap_hold_keys.json.
--- @param path string The file, named by warnings.
--- @return table|nil keyboards id -> { keys = { key id -> binding }, definitions, chords };
---   nil when nothing is set apart.
function M.read(document, shapes, key_defs, path)
	local read = Keyboards.read(document,
		function(value) return type(value) == "table" and not (shapes and shapes.arrays[value]) end,
		function(segments, detail) Outdated.report_in_file(path, segments, detail, Logger) end)
	if not read then return nil end
	local by_code, result = definitions_by_code(key_defs), {}
	for id, keyboard in pairs(read) do
		local keys, definitions = keys_of(id, keyboard.keys, by_code, path)
		local chords = chords_of(id, keyboard.chords, by_code, path)
		if next(keys) or #chords > 0 then result[id] = { keys = keys, definitions = definitions, chords = chords } end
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
	for id, keyboard in pairs(state.keyboards_apart) do
		for key_id, binding in pairs(keyboard.keys) do all[Keyboards.binding(id, key_id)] = binding end
		for _, chord in ipairs(keyboard.chords) do all[Keyboards.binding(id, chord.name)] = { tap = chord.tap, hold = "none" } end
	end
	return all
end

return M
