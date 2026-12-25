--- tap_hold/engine/keyboards_apart.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart (Linux)
--- DESCRIPTION:
--- What the Linux loader and manager do with the `[keyboards]` tables of
--- tap_hold.toml: validates their tap-hold keys, hands them to the engine and
--- answers for the action a binding of such a key runs.
---
--- FEATURES & RATIONALE:
--- 1. A user without such a table pays nothing: every function answers at once
---    on nil, and the physical-key registry is not read.
--- 2. The names are the shared module's (tap_hold/engine/keyboards.lua); this
---    one only knows which keys this driver's engine runs.
--- ==============================================================================

local M = {}

local DanceConfig = require("tap_hold.engine.dance_config")
local Engine = require("tap_hold.engine.engine")
local EvdevCodes = require("platform.input.evdev_codes")
local Keyboards = require("tap_hold.engine.keyboards")
local Logger = require("core.logger.engine.shim")
local Outdated = require("settings.engine.migration.outdated")
local Shapes = require("tap_hold.engine.shapes")
local TableUtil = require("core.text.engine.table_util")

local LOG = "tap_hold.engine.keyboards_apart"

-- Whether the device finder was told of a keyboard.
local reads_every_node = false

-- The keys a layout types, then the ones only a keyboard set apart may name.
local KEY_REGISTRIES = { "layouts/data/keycodes/physical_keys.json", "tap_hold/data/keyboard_only_keys.json" }




-- =========================================
-- =========================================
-- ======= 1/ Reading ======================
-- =========================================
-- =========================================

--- Where a field is kept, for a warning that names it.
--- @param path table Array of names.
--- @param field any
--- @return table A new path.
function M.path_to(path, field)
	local at = {}
	for index, name in ipairs(path) do at[index] = name end
	at[#at + 1] = tostring(field)
	return at
end

--- The evdev code of each key named by its HID usage, which has no physical code.
local function read_usages(read_shared)
	return require("core.text.engine.json").decode(read_shared("tap_hold/data/hid_usage_keys.json")).keys
end

--- Every key of a keyboard by its physical code: { CapsLock = { id = "caps_lock",
--- evdev = 58 }, KeyA = { id = "KeyA", evdev = 30, typing = true } }. The id is the
--- tap-hold catalogue's where it has the key, whose rules then apply, else the code.
--- The registries are read only for a file that sets a keyboard apart, the one of
--- the HID usages only for a file that names a key by its own.
--- @param read_shared function read_shared(path) -> text.
--- @return table
local function keys_by_code(read_shared)
	local ids, by_code = {}, {}
	for key_id, evdev in pairs(Engine.KEY_CODES) do ids[evdev] = key_id end
	local decode = require("core.text.engine.json").decode
	local function entry_of(code, evdev)
		return { id = ids[evdev] or code, evdev = evdev, typing = ids[evdev] == nil and EvdevCodes.MODIFIER_OF[evdev] == nil }
	end
	for _, path in ipairs(KEY_REGISTRIES) do
		for code, record in pairs(decode(read_shared(path)).keys) do
			if record.evdev and (record.kind or "key") == "key" then
				by_code[code] = entry_of(code, record.evdev)
			end
		end
	end
	local usages
	return setmetatable(by_code, { __index = function(_, code)
		if Keyboards.parse_usage(code) == nil then return nil end
		usages = usages or read_usages(read_shared)
		return usages[code] and entry_of(code, usages[code]) or nil
	end })
end

--- The name of a key that has no physical code, by its evdev code.
--- @param evdev integer
--- @param read_shared function read_shared(path) -> text.
--- @return string|nil name Its lowest HID usage; nil for a key named otherwise.
function M.usage_of(evdev, read_shared)
	local decode, name = require("core.text.engine.json").decode, nil
	for _, path in ipairs(KEY_REGISTRIES) do
		for _, record in pairs(decode(read_shared(path)).keys) do
			if record.evdev == evdev then return nil end
		end
	end
	for usage, code in pairs(read_usages(read_shared)) do
		if code == evdev and (name == nil or usage < name) then name = usage end
	end
	return name
end

--- One key's own fields, the unknown ones reported and left out.
--- @param path table Where the file keeps the key.
--- @param stored table
--- @param port table See M.read.
--- @param user_file string
--- @return table
local function known_fields(path, code, stored, port, user_file)
	local fields = {}
	for field, value in pairs(stored) do
		if port.fields[field] then fields[field] = value
		-- A macOS-only hold, and a dance count refused with its own notice.
		elseif field ~= "hold_action" and not DanceConfig.refuses(user_file, code, field, port.dance_fields, port.translate) then
			Outdated.report_in_file(user_file, M.path_to(path, field), "no tap-hold key has this field")
		end
	end
	return fields
end

--- One keyboard's chords. A modifier key ends none: it is one of the held ones.
--- @return table Array, in the order of their names.
local function chords_of(id, stored, by_code, user_file)
	local chords = {}
	for _, name in ipairs(TableUtil.sorted_keys(stored)) do
		local chord = Keyboards.parse_chord(name)
		local known = by_code[chord.code]
		if known and EvdevCodes.MODIFIER_OF[known.evdev] then
			Outdated.report_in_file(user_file, { Keyboards.SECTION, id, "chords", name }, "a chord ends with a key that is no modifier")
		elseif known then
			chords[#chords + 1] = { name = name, evdev = known.evdev, mods = chord.mods, binding = Keyboards.binding(id, name),
				config = { tap_action = stored[name] } }
		else
			Logger.info(LOG, "Chord '%s' set apart on '%s' is unknown to this build: it stays the keyboard's.", name, id)
		end
	end
	return chords
end

--- The keys some keyboards set apart, validated as a general key is. Such a key
--- is the whole key: nothing of the general one, nor of the recommendation, is
--- laid under it.
--- @param user table|nil Decoded user file.
--- @param shapes table|nil Its decoder receipt.
--- @param user_file string What a warning names.
--- @param port table The loader's { fields = set of a key's fields, validated,
---   hold_picker, global_seconds, dance_fields, translate, read_shared(path) -> text }:
---   this module opens no file.
--- @return table|nil keyboards id -> { name, keys = { key id -> { code, evdev, typing,
---   binding, config } }, chords = array of { name, evdev, mods, binding, config } };
---   nil when there is none.
function M.read(user, shapes, user_file, port)
	local read = Keyboards.read(user, function(value) return Shapes.is_table(value, shapes) end,
		function(path, detail) Outdated.report_in_file(user_file, path, detail) end)
	if not read then return nil end
	local by_code, result = keys_by_code(port.read_shared), {}
	for id, keyboard in pairs(read) do
		local keys = {}
		for code, stored in pairs(keyboard.keys) do
			local known, path = by_code[code], { Keyboards.SECTION, id, "keys", code }
			if known then
				local key_id = known.id
				local config = port.validated(key_id, path, known_fields(path, code, stored, port, user_file),
					port.hold_picker, function() return user_file, true end, port.global_seconds)
				keys[key_id] = { code = code, evdev = known.evdev, typing = known.typing, binding = Keyboards.binding(id, code), config = config }
				DanceConfig.warn_if_risky(user_file, key_id, config, port.dance_fields, port.translate)
			else
				Logger.info(LOG, "Key '%s' set apart on '%s' is unknown to this build: it stays the keyboard's.", code, id)
			end
		end
		result[id] = { name = keyboard.name, keys = keys, chords = chords_of(id, keyboard.chords, by_code, user_file) }
	end
	return result
end

--- Warns about each tap this driver cannot run, as the manager does for the
--- general keys.
--- @param loaded table The loaded configuration.
--- @param supported table Set of the taps it can.
function M.report_unsupported(loaded, supported)
	local function check(tap, path)
		if tap and tap ~= "" and tap ~= "none" and not supported[tap] then
			Outdated.report_in_file(loaded.user_path, path, "this driver runs no tap action '" .. tap .. "'; the tap does nothing")
		end
	end
	for id, keyboard in pairs(loaded.keyboards or {}) do
		for _, own in pairs(keyboard.keys) do
			check(own.config.enabled ~= false and own.config.tap_action, { Keyboards.SECTION, id, "keys", own.code, "tap_action" })
		end
		for _, chord in ipairs(keyboard.chords) do
			check(chord.config.tap_action, { Keyboards.SECTION, id, "chords", chord.name })
		end
	end
end




-- =========================================
-- =========================================
-- ======= 2/ Running ======================
-- =========================================
-- =========================================

--- The keys and chords set apart, as the engine takes them.
--- @param keyboards table|nil M.read()'s.
--- @param admitted function admitted(action) -> boolean; a tap it refuses (a dry
---   run) leaves the key's own tap, and a chord's own meaning.
--- @return table|nil Nil when there is none: the engine is then the one it
---   always was.
function M.runtime(keyboards, admitted)
	local result = {}
	for id, keyboard in pairs(keyboards or {}) do
		if next(keyboard.keys) or #keyboard.chords > 0 then
			result[id] = { keys = TableUtil.deep_copy(keyboard.keys), chords = {} }
			for _, own in pairs(result[id].keys) do
				if not admitted(own.config.tap_action or "") then own.config.tap_action = "" end
			end
			for _, chord in ipairs(keyboard.chords) do
				if admitted(chord.config.tap_action) then table.insert(result[id].chords, chord) end
			end
		end
	end
	return next(result) and result or nil
end

--- Has every key node of the keyboards set apart read, the media keys' own one
--- included; the hook takes and gives back nodes at its next device check.
--- @param keyboards table|nil M.read()'s, nil when none is in use.
function M.read_every_node(keyboards)
	if keyboards == nil and not reads_every_node then return end
	require("hotstrings.engine.device_finder").set_keyboards_apart(TableUtil.sorted_keys(keyboards or {}))
	reads_every_node = keyboards ~= nil
end

--- The tap an engine runs for a key, or the action of a chord.
--- @param engine table
--- @param name string What follows "tap_hold__" in the binding.
--- @return string|nil action
function M.tap_of(engine, name)
	local code = Engine.KEY_CODES[name]
	if code then return engine.by_code[code] and engine.by_code[code].tap or nil end
	local binding = Keyboards.BINDING_PREFIX .. name
	for _, key in pairs(engine.keyboards and engine.by_code or {}) do
		if key.binding == binding then return key.tap end
	end
	return nil
end

--- Appends a collision claim per key set apart. A claim names no keyboard, so
--- no other owner may take such a key on any of them.
--- @param engine table|nil
--- @param claims table The collision inventory's, appended to.
function M.append_claims(engine, claims)
	for _, codes in pairs(engine and engine.keyboards or {}) do
		for code, own_code in pairs(codes) do
			local row = engine.by_code[own_code]
			-- A key that types is this engine's on its keyboard alone: elsewhere it may
			-- carry a shortcut, which this one never lets run there.
			if row and not row.typing then claims[#claims + 1] = { kind = "prefix", binding = row.binding, codes = { code }, unmodified_only = true } end
		end
	end
end

return M
