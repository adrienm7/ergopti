--- dictionary/engine/dictionary_settings.lua

--- ==============================================================================
--- MODULE: Dictionary Settings (macOS)
--- DESCRIPTION:
--- The settings of hotstrings.dictionary as the dictionary layer takes them: the
--- menu-state field of each, its manifest default when it is absent, and a refusal
--- for a value its declaration does not allow.
--- ==============================================================================

local Choices = require("dictionary.engine.choices")
local ConfigKeys = require("settings.engine.keys")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Manifest = require("menu.engine.manifest_reader")
local ValueCheck = require("settings.engine.value_check")

local M = {}

--- The configuration path of each setting.
M.PATH = Choices.PATH

--- The menu-state field of a setting (settings/engine/preferences/preferences.lua).
--- @param name string A key of M.PATH.
--- @return string
function M.field(name) return "dictionary_" .. name end

--- The settings a menu state holds, by name; nil for one left at its manifest default.
--- @param state table
--- @return table
function M.of_state(state)
	local leaves = {}
	for name in pairs(M.PATH) do leaves[name] = state[M.field(name)] end
	return leaves
end

--- The manifest default of one setting.
local function default_of(key)
	return Manifest.default_for(M.PATH[key])
end

--- Checks a list of strings and returns it as a set too.
--- @return table list, table set
local function string_list(value, label)
	if type(value) ~= "table" then error("dictionary settings: " .. label .. " must be a list", 3) end
	local list, set = {}, {}
	for index, item in ipairs(value) do
		if type(item) ~= "string" or item == "" then
			error(string.format("dictionary settings: %s[%d] is not a non-empty string", label, index), 3)
		end
		list[#list + 1] = item
		set[item] = true
	end
	return list, set
end

--- Normalizes published settings, the manifest default standing for an absent value.
--- @param raw table One value by key of M.PATH.
--- @return table
function M.normalized(raw)
	if type(raw) ~= "table" then error("dictionary settings must be a table", 2) end
	local out = {}
	for key, path in pairs(M.PATH) do
		local entry = assert(Manifest.find_entry_by_path(path), "the feature manifest does not declare " .. path)
		local value = raw[key]
		if value == nil then value = default_of(key) end
		if entry.type == "array" then
			local set
			value, set = string_list(value, key)
			if key == ConfigKeys.LEAF.DISABLED_APPS then out.disabled_set = set end
		else
			local number = entry.type == "number"
				and function(checked) return ValueCheck.check_value(ValueCheck.declaration(path), checked).ok end or nil
			if not ConfigOutdated.manifest_value_fits(entry, value, "hs", number) then
				error("dictionary settings: " .. key .. " refuses this value", 2)
			end
		end
		out[key] = value
	end
	return out
end

return M
