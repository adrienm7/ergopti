--- _shared/tap_hold/engine/keyboards.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart (shared)
--- DESCRIPTION:
--- Reads the `[keyboards]` tables of tap_hold.toml: one entry per keyboard
--- model whose keys do something else than on the other keyboards
--- (_shared/tap_hold/data/SCHEMA.md). It owns the names (a keyboard, a key, a
--- modifier + key chord) and the binding an action of such a key runs under.
---
--- FEATURES & RATIONALE:
--- 1. A keyboard is its model. A port changes when the cable moves and many
---    keyboards have no serial number, so two keyboards of one model share an
---    entry, and nothing personal is stored.
--- 2. A key is its W3C physical code, never a tap-hold catalogue id: the entry
---    is of one physical keyboard, whose keys carry the same code on every OS,
---    where the catalogue's ids follow positions (« follow the position »).
--- 3. One shape for every key from the start: a driver that cannot bind a key
---    yet leaves the entry alone instead of refusing the file.
--- ==============================================================================

local M = {}

--- The top-level table of tap_hold.toml.
M.SECTION = "keyboards"

--- The keyboard built into the computer, whatever its model.
M.BUILT_IN = "built_in"

--- The prefix of every tap-hold binding.
M.BINDING_PREFIX = "tap_hold__"

-- What separates the parts of a binding.
local SEPARATOR = "__"

-- The order of a chord's modifiers in its name (physical_slots.lua's).
local MODIFIER_ORDER = { "ctrl", "alt", "shift", "super" }

local KNOWN_FIELDS = { name = true, keys = true, chords = true }




-- ===========================
-- ===========================
-- ======= 1/ Names ==========
-- ===========================
-- ===========================

--- Names a keyboard model from its USB or Bluetooth identity.
--- @param vendor integer
--- @param product integer
--- @return string|nil id e.g. "046d_c31c"; nil for a device without an identity.
function M.model_id(vendor, product)
	if type(vendor) ~= "number" or type(product) ~= "number" or (vendor == 0 and product == 0) then return nil end
	return string.format("%04x_%04x", vendor, product)
end

--- Whether a value names a keyboard: a model or the built-in one.
--- @param id any
--- @return boolean
function M.is_keyboard_id(id)
	return id == M.BUILT_IN or (type(id) == "string" and id:match("^%x%x%x%x_%x%x%x%x$") ~= nil and id == id:lower())
end

--- Whether a value names a key: a W3C KeyboardEvent.code, or the HID usage of
--- a key that has none.
--- @param code any
--- @return boolean
function M.is_key(code)
	if type(code) ~= "string" then return false end
	return code:match("^[A-Z][A-Za-z0-9]*$") ~= nil
		or (code:match("^usage_%x%x%x%x_%x%x%x%x$") ~= nil and code == code:lower())
end

--- Reads the name of a key that has no code: its HID usage.
--- @param code any e.g. "usage_000c_0192"
--- @return integer|nil page, integer|nil usage Nil for any other name.
function M.parse_usage(code)
	if not M.is_key(code) then return nil, nil end
	local page, usage = code:match("^usage_(%x+)_(%x+)$")
	if page == nil then return nil, nil end
	return tonumber(page, 16), tonumber(usage, 16)
end

--- Reads a chord's name: its modifiers in canonical order, then its key.
--- @param name any e.g. "ctrl_shift_KeyA"
--- @return table|nil chord { mods = { name -> true }, code }
function M.parse_chord(name)
	if type(name) ~= "string" then return nil end
	local rest, mods, any = name, {}, false
	for _, modifier in ipairs(MODIFIER_ORDER) do
		if rest:sub(1, #modifier + 1) == modifier .. "_" then
			mods[modifier], any, rest = true, true, rest:sub(#modifier + 2)
		end
	end
	if not any or not M.is_key(rest) then return nil end
	return { mods = mods, code = rest }
end

--- The binding an action of one keyboard's key runs under. It names the
--- keyboard: an action's parameter is stored by its binding, and two keyboards
--- may open two addresses from the same key.
--- @param keyboard string
--- @param key string A key or a chord name.
--- @return string
function M.binding(keyboard, key)
	return M.BINDING_PREFIX .. keyboard .. SEPARATOR .. key
end

--- Splits the binding of a key set apart.
--- @param binding any
--- @return string|nil keyboard, string|nil key Nil for any other binding, the
---   one of a general tap-hold key included.
function M.parse_binding(binding)
	if type(binding) ~= "string" or binding:sub(1, #M.BINDING_PREFIX) ~= M.BINDING_PREFIX then return nil, nil end
	local keyboard, key = binding:sub(#M.BINDING_PREFIX + 1):match("^(.-)" .. SEPARATOR .. "(.+)$")
	if not M.is_keyboard_id(keyboard) or not (M.is_key(key) or M.parse_chord(key)) then return nil, nil end
	return keyboard, key
end




-- ==============================
-- ==============================
-- ======= 2/ The tables ========
-- ==============================
-- ==============================

-- What each kind of entry must be: its name, then its value.
local ENTRY_KINDS = {
	keys = {
		named = M.is_key, name_rule = "a key is named by its physical code (KeyA, CapsLock)",
		holds = function(value, is_table) return is_table(value) end, value_rule = "it must be a table",
	},
	chords = {
		named = function(name) return M.parse_chord(name) ~= nil end,
		name_rule = "a chord is modifiers in the order ctrl, alt, shift, super, then a key (ctrl_shift_KeyA)",
		holds = function(value) return type(value) == "string" and value ~= "" end, value_rule = "it must name an action",
	},
}

--- Reads one kind of entry of a keyboard, the refused ones reported.
--- @return table
local function read_entries(id, kind, stored, is_table, report)
	local entries, rules = {}, ENTRY_KINDS[kind]
	if stored == nil then return entries end
	if not is_table(stored) then
		report({ M.SECTION, id, kind }, "it must be a table")
		return entries
	end
	for name, value in pairs(stored) do
		local at = { M.SECTION, id, kind, tostring(name) }
		if not rules.named(name) then report(at, rules.name_rule)
		elseif not rules.holds(value, is_table) then report(at, rules.value_rule)
		else entries[name] = value end
	end
	return entries
end

--- Reads one keyboard's table.
--- @return table keyboard { name, keys, chords }
local function read_keyboard(id, entry, is_table, report)
	for field in pairs(entry) do
		if not KNOWN_FIELDS[field] then report({ M.SECTION, id, tostring(field) }, "no keyboard has this field") end
	end
	local name = entry.name
	if name ~= nil and type(name) ~= "string" then
		report({ M.SECTION, id, "name" }, "it must be a string")
		name = nil
	end
	return { name = name, keys = read_entries(id, "keys", entry.keys, is_table, report),
		chords = read_entries(id, "chords", entry.chords, is_table, report) }
end

--- Reads every keyboard of a decoded tap_hold.toml. An entry that cannot be
--- read is reported and left out; the others apply. Fields of a key are the
--- caller's to validate, as for a general key.
--- @param document table|nil Decoded file.
--- @param is_table function is_table(value) -> boolean, false for an array.
--- @param report function report(path, detail) for an entry left out.
--- @return table|nil keyboards id -> { name, keys = { code -> fields },
---   chords = { name -> action } }; nil when the file sets no keyboard apart.
function M.read(document, is_table, report)
	local section = type(document) == "table" and document[M.SECTION] or nil
	if section == nil then return nil end
	if not is_table(section) then
		report({ M.SECTION }, "it must be a table of keyboards")
		return nil
	end
	local keyboards = {}
	for id, entry in pairs(section) do
		local path = { M.SECTION, tostring(id) }
		if not M.is_keyboard_id(id) then
			report(path, "a keyboard is named by its model (046d_c31c) or " .. M.BUILT_IN)
		elseif not is_table(entry) then
			report(path, "it must be a table")
		else
			keyboards[id] = read_keyboard(id, entry, is_table, report)
		end
	end
	return next(keyboards) and keyboards or nil
end

return M
