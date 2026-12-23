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
local Keyboards = require("tap_hold.engine.keyboards")
local Logger = require("core.logger.engine.shim")
local Outdated = require("settings.engine.migration.outdated")
local Shapes = require("tap_hold.engine.shapes")
local TableUtil = require("core.text.engine.table_util")

local LOG = "tap_hold.engine.keyboards_apart"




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

--- The tap-hold keys by their physical code: { CapsLock = "caps_lock" }. The
--- registry is read only for a file that sets a keyboard apart.
--- @param registry string The text of physical_keys.json.
--- @return table
local function key_ids_by_code(registry)
	local ids, by_code = {}, {}
	for key_id, evdev in pairs(Engine.KEY_CODES) do ids[evdev] = key_id end
	for code, record in pairs(require("core.text.engine.json").decode(registry).keys) do
		if record.kind == "key" and ids[record.evdev] then by_code[code] = ids[record.evdev] end
	end
	return by_code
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

--- The keys some keyboards set apart, validated as a general key is. Such a key
--- is the whole key: nothing of the general one, nor of the recommendation, is
--- laid under it.
--- @param user table|nil Decoded user file.
--- @param shapes table|nil Its decoder receipt.
--- @param user_file string What a warning names.
--- @param port table The loader's { fields = set of a key's fields, validated,
---   hold_picker, global_seconds, dance_fields, translate, read_shared(path) -> text }:
---   this module opens no file.
--- @return table|nil keyboards id -> { name, keys = { key id -> { code, binding, config } } };
---   nil when there is none.
function M.read(user, shapes, user_file, port)
	local read = Keyboards.read(user, function(value) return Shapes.is_table(value, shapes) end,
		function(path, detail) Outdated.report_in_file(user_file, path, detail) end)
	if not read then return nil end
	local key_ids, result = key_ids_by_code(port.read_shared("layouts/data/keycodes/physical_keys.json")), {}
	for id, keyboard in pairs(read) do
		local keys = {}
		for code, stored in pairs(keyboard.keys) do
			local key_id, path = key_ids[code], { Keyboards.SECTION, id, "keys", code }
			if key_id then
				local config = port.validated(key_id, path, known_fields(path, code, stored, port, user_file),
					port.hold_picker, function() return user_file, true end, port.global_seconds)
				keys[key_id] = { code = code, binding = Keyboards.binding(id, code), config = config }
				DanceConfig.warn_if_risky(user_file, key_id, config, port.dance_fields, port.translate)
			else
				Logger.info(LOG, "Key '%s' set apart on '%s' is no tap-hold key: this build leaves it to the keyboard.", code, id)
			end
		end
		if next(keyboard.chords) then
			Logger.info(LOG, "The chords set apart on '%s' are kept in the file: this build does not run them.", id)
		end
		result[id] = { name = keyboard.name, keys = keys }
	end
	return result
end

--- Warns about each tap this driver cannot run, as the manager does for the
--- general keys.
--- @param loaded table The loaded configuration.
--- @param supported table Set of the taps it can.
function M.report_unsupported(loaded, supported)
	for id, keyboard in pairs(loaded.keyboards or {}) do
		for _, own in pairs(keyboard.keys) do
			local tap = own.config.enabled ~= false and own.config.tap_action or ""
			if tap ~= "" and tap ~= "none" and not supported[tap] then
				Outdated.report_in_file(loaded.user_path, { Keyboards.SECTION, id, "keys", own.code, "tap_action" },
					"this driver runs no tap action '" .. tap .. "'; the tap does nothing")
			end
		end
	end
end




-- =========================================
-- =========================================
-- ======= 2/ Running ======================
-- =========================================
-- =========================================

--- The keys set apart, as the engine takes them.
--- @param keyboards table|nil M.read()'s.
--- @param admitted function admitted(action) -> boolean; a tap it refuses (a dry
---   run) leaves the key's own tap.
--- @return table|nil Nil when there is none: the engine is then the one it
---   always was.
function M.runtime(keyboards, admitted)
	local result = {}
	for id, keyboard in pairs(keyboards or {}) do
		if next(keyboard.keys) then
			result[id] = TableUtil.deep_copy(keyboard.keys)
			for _, own in pairs(result[id]) do
				if not admitted(own.config.tap_action or "") then own.config.tap_action = "" end
			end
		end
	end
	return next(result) and result or nil
end

--- The code and the catalogue id of the key a binding names.
--- @return integer|nil code, string|nil key_id
local function code_of(engine, loaded, name)
	if Engine.KEY_CODES[name] then return Engine.KEY_CODES[name], name end
	local keyboard = Keyboards.parse_binding(Keyboards.BINDING_PREFIX .. name)
	local codes = keyboard and engine.keyboards and engine.keyboards[keyboard]
	for key_id, own in pairs(codes and loaded.keyboards[keyboard].keys or {}) do
		if own.binding == Keyboards.BINDING_PREFIX .. name then return codes[Engine.KEY_CODES[key_id]], key_id end
	end
	return nil, nil
end

--- The tap an engine runs for a key.
--- @param engine table
--- @param loaded table The configuration it was built from.
--- @param name string What follows "tap_hold__" in the key's binding.
--- @return string|nil action
function M.tap_of(engine, loaded, name)
	local code, key_id = code_of(engine, loaded, name)
	local key = code and engine.by_code[code]
	return key and key.id == key_id and key.tap or nil
end

--- Appends a collision claim per key set apart. A claim names no keyboard, so
--- no other owner may take such a key on any of them.
--- @param engine table|nil
--- @param claims table The collision inventory's, appended to.
function M.append_claims(engine, claims)
	for _, codes in pairs(engine and engine.keyboards or {}) do
		for code, own_code in pairs(codes) do
			local row = engine.by_code[own_code]
			if row then claims[#claims + 1] = { kind = "prefix", binding = row.binding, codes = { code }, unmodified_only = true } end
		end
	end
end

return M
