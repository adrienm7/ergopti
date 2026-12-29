--- dictionary/engine/dictionary_settings.lua

--- ==============================================================================
--- MODULE: Dictionary Settings (Linux)
--- DESCRIPTION:
--- The Linux owner of the manifest section `hotstrings.dictionary`
--- ({ergoptia.docs}/design/dictionary-autocorrect.md): what a mistake becomes, what the
--- word being typed offers, how much the word engine dares, the dictionary languages
--- and the applications where the layer stays silent. Reads and writes them in config.toml for the dictionary layer
--- (dictionary/engine/dictionary_layer.lua) and its tray rows.
---
--- FEATURES & RATIONALE:
--- 1. Absence is the manifest default, read through the manifest reader: the
---    defaults have one source.
--- 2. A stored value of the wrong shape is reported as outdated (the config
---    cleanup offers it) and read as its default, as every other Linux reader
---    of config.toml does.
--- 3. Cached between refreshes: the layer asks on the typing path, never the disk.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Manifest = require("menu.engine.manifest_reader")
local Paths = require("settings.engine.paths")
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")
local ConfigOutdated = require("settings.engine.migration.outdated")
local ConfigKeys = require("settings.engine.keys")
local LEAF = ConfigKeys.LEAF
local TableUtil = require("core.text.engine.table_util")
local ValueCheck = require("settings.engine.value_check")

local LOG = "dictionary.settings"

--- The configuration path of each leaf.
M.PATH = {
	correct = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT,
	correct_send = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT_SEND,
	grammar = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_GRAMMAR,
	completion = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_COMPLETION,
	learn_times = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_TIMES,
	learn_next = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_NEXT,
	words_bold = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_BOLD,
	words_mild = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_MILD,
	languages = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LANGUAGES,
	disabled_apps = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_DISABLED_APPS,
}

local _settings = nil




-- ===================================
-- ===================================
-- ======= 1/ Reading ================
-- ===================================
-- ===================================

--- The leaf name at the end of a configuration path.
local function leaf_of(path)
	return path:match("([^.]+)$")
end

--- Whether a value is a list of non-empty strings.
local function is_string_list(value)
	if type(value) ~= "table" then return false end
	if TableUtil.count(value) ~= #value then return false end
	for _, item in ipairs(value) do
		if type(item) ~= "string" or item == "" then return false end
	end
	return true
end

--- A sorted copy of a list.
local function sorted_copy(list)
	local copy = {}
	for index, item in ipairs(list) do copy[index] = item end
	table.sort(copy)
	return copy
end

--- The manifest entry of a setting.
local function entry_of(path)
	return assert(Manifest.find_entry_by_path(path), "the feature manifest does not declare " .. path)
end

--- Whether a value is one its setting takes: its type, an answer of its list, a number of its value schema.
local function is_accepted(path, value)
	local entry = entry_of(path)
	if entry.type == "array" then return is_string_list(value) end
	if entry.type == "number" then return ValueCheck.check_value(ValueCheck.declaration(path), value).ok end
	return (ConfigOutdated.manifest_value_fits(entry, value, "linux"))
end

--- Resolves the leaves of a decoded configuration.
--- @param document table Decoded config.toml.
--- @param mark function|nil Cleanup mark(...segments) for every leaf kept.
--- @return table settings One value by key of M.PATH.
local function resolve(document, mark)
	local hotstrings = ConfigOutdated.settings_table(document[ConfigKeys.KEY.HOTSTRINGS],
		{ ConfigKeys.KEY.HOTSTRINGS }, Logger) or {}
	local section = ConfigOutdated.settings_table(hotstrings[LEAF.DICTIONARY],
		{ ConfigKeys.KEY.HOTSTRINGS, LEAF.DICTIONARY }, Logger) or {}
	local settings = {}
	for name, path in pairs(M.PATH) do
		entry_of(path)
		local leaf = leaf_of(path)
		local value = section[leaf]
		if value ~= nil and not is_accepted(path, value) then
			ConfigOutdated.report({ ConfigKeys.KEY.HOTSTRINGS, LEAF.DICTIONARY, leaf }, ConfigOutdated.REFUSED, Logger)
			value = nil
		elseif value ~= nil and mark then
			mark(ConfigKeys.KEY.HOTSTRINGS, LEAF.DICTIONARY, leaf)
		end
		if value == nil then value = Manifest.default_for(path) end
		settings[name] = type(value) == "table" and sorted_copy(value) or value
	end
	return settings
end

--- Reads config.toml once.
local function read_settings()
	local content, status, detail = Writer.read_classified(Paths.config("config.toml"))
	assert(status == "ok" or status == "absent", "dictionary configuration is unreadable: " .. tostring(detail))
	local decoded = Codec.decode(content or "")
	assert(type(decoded) == "table", "dictionary configuration is malformed")
	return resolve(decoded), { status = status, content = content }
end

--- Marks the leaves this owner reads, for the unused-key cleanup.
--- @param document table Decoded config.toml.
--- @param mark function mark(...segments).
function M.mark_config_reads(document, mark)
	resolve(document, mark)
end

--- Reloads the settings from config.toml.
--- @return boolean acknowledged
function M.refresh()
	local called, value = pcall(read_settings)
	if not called then
		Logger.error(LOG, "Dictionary configuration refresh refused: %s.", tostring(value))
		return false
	end
	_settings = value
	Logger.debug(LOG, "Dictionary settings: correct=%s completion=%s languages=%s disabled_apps=%d.",
		value.correct, tostring(value.completion), table.concat(value.languages, ","),
		#value.disabled_apps)
	return true
end

--- The settings, read once. An unreadable file keeps the layer off until a
--- refresh succeeds, and says so.
--- @return table One value by key of M.PATH.
function M.current()
	if _settings == nil and not M.refresh() then
		Logger.error(LOG, "Dictionary configuration is unreadable; the layer stays off until a refresh succeeds.")
		_settings = resolve({})
		_settings.correct, _settings.completion = "off", false
		_settings.languages, _settings.disabled_apps = {}, {}
	end
	return _settings
end




-- ===================================
-- ===================================
-- ======= 2/ Writing ================
-- ===================================
-- ===================================

--- Writes one leaf, then reads the settings again.
--- @param name string A key of M.PATH.
--- @param value any Its new value.
--- @return boolean committed
function M.set(name, value)
	local path = M.PATH[name]
	if path == nil then error("unknown dictionary setting " .. tostring(name), 2) end
	if not is_accepted(path, value) then error("dictionary setting " .. name .. " refuses this value", 2) end
	local stored = type(value) == "table" and sorted_copy(value) or value
	local called, committed, detail = pcall(function()
		local _, source = read_settings()
		return Writer.batch_write(Paths.config("config.toml"), { Manifest.sparse_operation(path, stored) }, nil, source)
	end)
	if not called or committed ~= true then
		Logger.error(LOG, "%s was not persisted: %s.", path, tostring(called and detail or committed))
		return false
	end
	Logger.info(LOG, "%s updated.", path)
	return M.refresh()
end

--- Forgets the cached settings (test seam).
function M._reset_for_tests()
	_settings = nil
end

--- Adopts settings without reading config.toml (test seam).
--- @param settings table
function M._adopt_for_tests(settings)
	_settings = settings
end

return M
