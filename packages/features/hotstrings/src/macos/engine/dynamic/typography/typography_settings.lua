--- hotstrings/engine/dynamic/typography/typography_settings.lua

--- ==============================================================================
--- MODULE: Typography Settings (macOS)
--- DESCRIPTION:
--- Publishes the menu state's hotstrings.typography leaves to the shared layer
--- (hotstrings/engine/dynamic/typography/layer.lua) and gives it its ports. An absent leaf
--- is its manifest default, a malformed one is refused.
--- ==============================================================================

local Layer = require("hotstrings.engine.dynamic.typography.layer")
local Manifest = require("menu.engine.manifest_reader")
local Logger = require("core.logger.engine.logger")
local KEY = require("settings._generated.keys").KEY
local LEAF = require("settings._generated.keys").LEAF

local M = {}

local LOG = "hotstrings.typography_settings"
local PREFIX = KEY.HOTSTRINGS_TYPOGRAPHY .. "."

local _settings = nil
local _started = false

--- The settings of the section, by leaf name.
M.LEAVES = {}
for index, name in ipairs(Layer.SWITCHES) do M.LEAVES[index] = name end
M.LEAVES[#M.LEAVES + 1] = LEAF.LANGUAGE

--- The menu-state field of a leaf (settings/engine/preferences/preferences.lua).
--- @param name string
--- @return string
function M.field(name) return "typography_" .. name end

--- The codes of the languages with rules, in the manifest's order.
--- @return table
function M.languages()
	return assert(Manifest.find_entry_by_path(PREFIX .. LEAF.LANGUAGE), "the manifest lacks the typography language").enum_values
end

--- Every leaf of a menu state, by leaf name.
--- @param state table
--- @return table
function M.of_state(state)
	local settings = {}
	for _, name in ipairs(M.LEAVES) do settings[name] = state[M.field(name)] end
	return settings
end

--- Resolves published leaves, the manifest default standing for an absent one.
local function resolved(raw)
	local settings = {}
	for _, name in ipairs(M.LEAVES) do
		local value = raw[name]
		if value == nil then value = Manifest.default_for(PREFIX .. name) end
		local expected = name == LEAF.LANGUAGE and "string" or "boolean"
		if type(value) ~= expected then error("typography settings: " .. name .. " must be a " .. expected, 2) end
		settings[name] = value
	end
	return settings
end

--- Gives the layer its ports, once.
local function start()
	if _started then return end
	local Paths = require("core.fs.engine.paths")
	local FileSystem = require("core.fs.adapters.file_system")
	Layer.init({ platform = "macos", read_shared = function(path) return FileSystem.read(Paths.shared(path)) end })
	_started = true
end

--- Publishes the settings to the layer.
--- @param raw table The leaves; an absent one is its manifest default.
--- @return boolean committed
function M.publish(raw)
	local ok, settings = pcall(resolved, raw)
	if not ok then
		Logger.error(LOG, "Typography settings refused: %s.", tostring(settings))
		return false
	end
	start()
	_settings = settings
	return Layer.configure(settings)
end

--- The settings in force.
--- @return table
function M.current()
	if _settings == nil then _settings = resolved({}) end
	return _settings
end

--- Forgets everything (tests).
function M._reset_for_tests()
	_settings, _started = nil, false
	Layer._reset_for_tests()
end

return M
