--- _shared/tap_hold/engine/key_catalog.lua

--- ==============================================================================
--- MODULE: Tap-Hold Key Catalogue (shared)
--- DESCRIPTION:
--- Reads `[tap_hold.catalog]` from `_shared/tap_hold/data/defaults.toml`: every key a
--- tap-hold can be set on, in tray order, with its hand and the id each
--- driver's engine gives it. Its name is the shared key name table's
--- (_shared/layouts/data/keycodes/key_names.json), under each OS's usual name. A driver asks for its own column and
--- gets its keys in order; the Tap-Hold submenu lists them under one header per
--- hand.
---
--- WHY THIS IS SHARED:
--- three drivers kept three lists, each claiming to mirror a menu-manifest key
--- (`tap_hold_keys_catalog`) that never existed. The macOS one fell back to a
--- built-in table in which `action = true` stood where `fn = true` was meant, so
--- Fn was listed under the right hand. The Windows reader of the same table is
--- windows/tap_hold/engine/writer.ahk (_TH_BuildKeyDefs).
---
--- FAIL FAST: a malformed catalogue raises. A tray that silently guessed a hand
--- or a key would be the exact failure this table exists to end.
--- ==============================================================================

local KeyNames = require("platform.input.keycodes.key_names")

local M = {}

--- The driver columns an entry may carry.
M.PLATFORMS = { "ahk", "hs", "linux" }

--- The key name table's platform of each driver column.
local KEY_NAME_PLATFORM = { ahk = "windows", hs = "macos", linux = "linux" }

--- The hands, in the order the Tap-Hold submenu shows them.
M.HANDS = { "left", "right" }

local KNOWN_FIELDS = { id = true, hand = true, ahk = true, hs = true, linux = true, combinations = true }




-- ==================================
-- ==================================
-- ======= 1/ Validation ============
-- ==================================
-- ==================================

--- Whether a value is a non-empty string.
--- @param value any
--- @return boolean
local function is_name(value)
	return type(value) == "string" and value ~= ""
end

--- Validates the whole catalogue, every column included, and raises on the
--- first defect so no driver reads a table another would refuse.
--- @param keys table The `keys` array of `[tap_hold.catalog]`.
local function validate(keys)
	local hands = {}
	for _, hand in ipairs(M.HANDS) do hands[hand] = true end
	local seen = {}
	local seen_by_platform = {}
	for _, platform in ipairs(M.PLATFORMS) do seen_by_platform[platform] = {} end
	for index, entry in ipairs(keys) do
		local where = string.format("[tap_hold.catalog] keys[%d]", index)
		if type(entry) ~= "table" then error(where .. " is not a table", 0) end
		if not is_name(entry.id) then error(where .. " has no id", 0) end
		where = where .. " '" .. entry.id .. "'"
		if seen[entry.id] then error(where .. " is listed twice", 0) end
		seen[entry.id] = true
		if not hands[entry.hand] then
			error(string.format("%s: hand must be 'left' or 'right', got '%s'", where, tostring(entry.hand)), 0)
		end
		-- The name comes from the shared key name table, never from the catalogue.
		if KeyNames.canonical(entry.id) ~= entry.id then error(where .. " has no key name", 0) end
		local columns = 0
		for _, platform in ipairs(M.PLATFORMS) do
			local id = entry[platform]
			if id ~= nil then
				if not is_name(id) then error(string.format("%s: %s must be a key id", where, platform), 0) end
				if seen_by_platform[platform][id] then
					error(string.format("%s: the %s key '%s' is listed twice", where, platform, id), 0)
				end
				seen_by_platform[platform][id] = true
				columns = columns + 1
			end
		end
		if columns == 0 then error(where .. " names no driver's key", 0) end
		if entry.combinations ~= nil and entry.combinations ~= false then
			error(where .. ": combinations may only be false (a key joins the pairs by default)", 0)
		end
		for field in pairs(entry) do
			if not KNOWN_FIELDS[field] then
				error(string.format("%s: unknown field '%s'", where, tostring(field)), 0)
			end
		end
	end
end




-- ==================================
-- ==================================
-- ======= 2/ Public API ============
-- ==================================
-- ==================================

--- One driver's keys, in catalogue order.
--- @param defaults table The decoded `_shared/tap_hold/data/defaults.toml`.
--- @param platform string "ahk", "hs" or "linux".
--- @return table Array of { id, key, hand, label_key, combinations }: `id` is the
---   driver's own key id, `key` the catalogue id, `label_key` the locale key the
---   shared key name table gives it on that driver's OS, `combinations` whether
---   the key joins the pairs of « Combinaisons de touches ».
function M.for_platform(defaults, platform)
	local known = false
	for _, name in ipairs(M.PLATFORMS) do known = known or name == platform end
	if not known then error("unknown tap-hold platform '" .. tostring(platform) .. "'", 2) end
	local catalog = type(defaults) == "table" and type(defaults.tap_hold) == "table"
		and defaults.tap_hold.catalog or nil
	if type(catalog) ~= "table" or type(catalog.keys) ~= "table" or #catalog.keys == 0 then
		error("the shared tap-hold defaults declare no [tap_hold.catalog] keys", 0)
	end
	validate(catalog.keys)
	local out = {}
	for _, entry in ipairs(catalog.keys) do
		if entry[platform] ~= nil then
			out[#out + 1] = { id = entry[platform], key = entry.id, hand = entry.hand,
				label_key = KeyNames.i18n(entry.id, KEY_NAME_PLATFORM[platform]),
				combinations = entry.combinations ~= false }
		end
	end
	if #out == 0 then error("[tap_hold.catalog] lists no key for '" .. platform .. "'", 0) end
	return out
end

--- Reads and validates the shared defaults document.
--- @param path string Absolute defaults path.
--- @param read_file function(path) -> string|nil, the driver's file reader.
--- @return table decoded
local function read_defaults(path, read_file)
	assert(type(read_file) == "function", "the shared tap-hold data needs the driver's file reader")
	local text = read_file(path)
	if type(text) ~= "string" then error("cannot read the shared tap-hold data: " .. tostring(path), 0) end
	local ok, decoded = pcall(require("core.text.engine.toml_codec").decode, text)
	if not ok or type(decoded) ~= "table" then
		error("the shared tap-hold data does not parse: " .. tostring(path), 0)
	end
	return decoded
end

--- Reads a shipped tap-hold TOML document, raising when it does not parse.
--- @param path string Absolute path.
--- @param read_file function(path) -> string|nil, the driver's file reader.
--- @return table decoded
function M.read_toml(path, read_file)
	return read_defaults(path, read_file)
end

--- Reads the shared defaults file and returns one driver's keys.
--- @param path string Absolute path of `_shared/tap_hold/data/defaults.toml`.
--- @param platform string "ahk", "hs" or "linux".
--- @param read_file function(path) -> string|nil, the driver's file reader.
--- @return table See M.for_platform.
function M.load(path, platform, read_file)
	return M.for_platform(read_defaults(path, read_file), platform)
end

--- Resolves the shared typing-priority list to one driver's catalogue ids.
--- @param defaults table Decoded shared tap-hold defaults.
--- @param platform string Driver column.
--- @return table set Driver key id -> true; unsupported catalogue keys omitted.
function M.rollover_for_platform(defaults, platform)
	local catalog = M.for_platform(defaults, platform)
	local rollover = defaults.tap_hold.rollover
	local keys = type(rollover) == "table" and rollover.keys or nil
	if type(keys) ~= "table" or #keys == 0 then
		error("[tap_hold.rollover] declares no keys", 0)
	end
	local aliases, known, seen, result = {}, {}, {}, {}
	local count = 0
	for _, entry in ipairs(defaults.tap_hold.catalog.keys) do known[entry.id] = true end
	for _, entry in ipairs(catalog) do aliases[entry.key] = entry.id end
	for index, key in pairs(keys) do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #keys
			or type(key) ~= "string" or not known[key] or seen[key] then
			error("[tap_hold.rollover] contains an invalid or repeated key: " .. tostring(key), 0)
		end
		count = count + 1
		seen[key] = true
		if aliases[key] then result[aliases[key]] = true end
	end
	if count ~= #keys then error("[tap_hold.rollover] keys must be dense", 0) end
	return result
end

--- Reads one driver's typing-priority key set from the shared defaults.
--- @param path string Absolute defaults path.
--- @param platform string Driver column.
--- @param read_file function(path) -> string|nil, the driver's file reader.
--- @return table set Driver key id -> true.
function M.load_rollover(path, platform, read_file)
	return M.rollover_for_platform(read_defaults(path, read_file), platform)
end

--- The per-key delays the shared defaults used to ship, resolved to one
--- driver's key ids. They are not defaults any more: the loaders and writers of
--- Windows and Linux use them to tell a delay nobody chose (copied into a user
--- file by a rewrite) from one the user set; see `[tap_hold.retired_delays]`.
--- @param defaults table Decoded shared tap-hold defaults.
--- @param platform string Driver column.
--- @return table retired Driver key id -> seconds; keys the driver does not
---   have are omitted.
function M.retired_delays_for_platform(defaults, platform)
	local catalog = M.for_platform(defaults, platform)
	local declared = M.retired_delays(defaults)
	local result = {}
	for _, entry in ipairs(catalog) do
		if declared[entry.key] ~= nil then result[entry.id] = declared[entry.key] end
	end
	return result
end

--- The per-key delays the shared defaults used to ship, under the catalogue
--- ids: the ids of the shared tap_hold.toml (_shared/tap_hold/data/SCHEMA.md).
--- @param defaults table Decoded shared tap-hold defaults.
--- @return table retired Catalogue key id -> seconds.
function M.retired_delays(defaults)
	if type(defaults) ~= "table" or type(defaults.tap_hold) ~= "table" or type(defaults.tap_hold.catalog) ~= "table"
		or type(defaults.tap_hold.catalog.keys) ~= "table" then
		error("the shared tap-hold defaults declare no [tap_hold.catalog] keys", 0)
	end
	validate(defaults.tap_hold.catalog.keys)
	local declared = defaults.tap_hold.retired_delays
	if type(declared) ~= "table" then error("the shared tap-hold defaults declare no [tap_hold.retired_delays]", 0) end
	local known = {}
	for _, entry in ipairs(defaults.tap_hold.catalog.keys) do known[entry.id] = true end
	for id, seconds in pairs(declared) do
		if not known[id] then error("[tap_hold.retired_delays] " .. tostring(id) .. " is not in [tap_hold.catalog]", 0) end
		if type(seconds) ~= "number" or seconds <= 0 then
			error(string.format("[tap_hold.retired_delays] %s must be a number of seconds above zero, got %s",
				tostring(id), tostring(seconds)), 0)
		end
	end
	local result = {}
	for id, seconds in pairs(declared) do result[id] = seconds end
	return result
end

--- Reads one driver's retired per-key delays from the shared defaults.
--- @param path string Absolute defaults path.
--- @param platform string Driver column.
--- @param read_file function(path) -> string|nil, the driver's file reader.
--- @return table retired See M.retired_delays_for_platform.
function M.load_retired_delays(path, platform, read_file)
	return M.retired_delays_for_platform(read_defaults(path, read_file), platform)
end

--- The keys a pair of « Combinaisons de touches » can be made of, in order:
--- every key but those the catalogue keeps out (`combinations = false`), for
--- which no driver arms a pair.
--- @param keys table A result of M.for_platform.
--- @return table
function M.combination_keys(keys)
	local out = {}
	for _, key in ipairs(keys) do
		if key.combinations ~= false then out[#out + 1] = key end
	end
	return out
end

--- The keys of one hand, in order.
--- @param keys table A result of M.for_platform.
--- @param hand string "left" or "right".
--- @return table
function M.of_hand(keys, hand)
	local out = {}
	for _, key in ipairs(keys) do
		if key.hand == hand then out[#out + 1] = key end
	end
	return out
end

return M
