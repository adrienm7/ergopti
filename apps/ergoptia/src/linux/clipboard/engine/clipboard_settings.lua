--- clipboard/engine/clipboard_settings.lua

--- ==============================================================================
--- MODULE: Clipboard Settings (Linux)
--- DESCRIPTION:
--- The Linux owner of the `clipboard` section of config.toml: the switches and
--- the limits of the history of copies. What each one means is shared
--- (clipboard/engine/settings.lua); this module reads and writes the file.
---
--- FEATURES & RATIONALE:
--- 1. An absent setting is the manifest's default: defaults have one source.
--- 2. A value of the wrong shape is reported as outdated, which the configuration
---    cleanup offers to remove, and read as its default.
--- 3. A file that cannot be read keeps the history off, never on: the user may
---    have turned it off there.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Codec = require("core.text.engine.toml_codec")
local ConfigOutdated = require("settings.engine.migration.outdated")
local KEY = require("settings._generated.keys").KEY
local LeafWriter = require("settings.engine.leaf_writer")
local Manifest = require("menu.engine.manifest_reader")
local Paths = require("settings.engine.paths")
local Shared = require("clipboard.engine.settings")
local Writer = require("core.text.engine.toml_codec.writer")

local LOG = "clipboard.settings"

--- Every setting of the section.
M.KEYS = {
	KEY.CLIPBOARD_HISTORY_ENABLED, KEY.CLIPBOARD_DAYS, KEY.CLIPBOARD_MOST, KEY.CLIPBOARD_LONGEST,
	KEY.CLIPBOARD_HEAVIEST, KEY.CLIPBOARD_CODE_MINUTES, KEY.CLIPBOARD_SENSITIVE_MINUTES,
	KEY.CLIPBOARD_PRIVATE_WINDOWS, KEY.CLIPBOARD_PICTURES_ENABLED, KEY.CLIPBOARD_PICTURES_MOST,
	KEY.CLIPBOARD_PICTURES_DAYS, KEY.CLIPBOARD_PICTURE_MEGABYTES, KEY.CLIPBOARD_PICTURES_MEGABYTES,
	KEY.CLIPBOARD_CLEAN_LINKS,
}

-- The values by key, once read.
local _values = nil

--- The section and the name of a key.
local function split(key) return key:match("^([^.]+)%.(.+)$") end

--- Whether a decoded value is one of the setting's.
--- @param entry table The manifest's entry.
--- @param value any
local function valid(entry, value)
	if type(value) ~= entry.type then return false end
	if entry.type ~= "number" then return true end
	for _, preset in ipairs(entry.preset_values) do
		if preset == value then return true end
	end
	return false
end

--- Resolves every setting of a decoded configuration.
--- @param document table Decoded config.toml.
--- @param mark function|nil mark(...segments) for every setting kept.
--- @return table values By key.
local function resolve(document, mark)
	local values = {}
	for _, key in ipairs(M.KEYS) do
		local section_name, name = split(key)
		local section = ConfigOutdated.settings_table(document[section_name], { section_name }, Logger) or {}
		local entry, value = Manifest.find_entry_by_path(key), section[name]
		assert(entry, "the feature manifest does not declare " .. key)
		if value ~= nil and not valid(entry, value) then
			ConfigOutdated.report({ section_name, name }, ConfigOutdated.REFUSED, Logger)
			value = nil
		elseif value ~= nil and mark then
			mark(section_name, name)
		end
		if value == nil then value = Manifest.default_for(key) end
		values[key] = value
	end
	return values
end

--- Reads config.toml once.
local function read_file()
	local content, status, detail = Writer.read_classified(Paths.config("config.toml"))
	assert(status == "ok" or status == "absent", "config.toml is unreadable: " .. tostring(detail))
	local decoded = Codec.decode(content or "")
	assert(type(decoded) == "table", "config.toml is malformed")
	return resolve(decoded), { status = status, content = content }
end

--- Marks what this owner reads, for the cleanup of unused keys.
--- @param document table Decoded config.toml.
--- @param mark function mark(...segments).
function M.mark_config_reads(document, mark) resolve(document, mark) end

--- Reads the settings again.
--- @return boolean read
function M.refresh()
	local called, values = pcall(read_file)
	if not called then
		Logger.error(LOG, "The clipboard settings could not be read: %s.", tostring(values))
		return false
	end
	_values = values
	return true
end

--- One setting's value.
--- @param key string One of M.KEYS.
--- @return any
function M.get(key)
	if not _values and not M.refresh() then
		_values = {}
		for _, name in ipairs(M.KEYS) do _values[name] = Manifest.default_for(name) end
		_values[KEY.CLIPBOARD_HISTORY_ENABLED] = false
	end
	local value = _values[key]
	if value == nil then error("unknown clipboard setting " .. tostring(key), 2) end
	return value
end

--- What the history reads (clipboard/engine/settings.lua).
--- @return boolean enabled, table settings, boolean clean
function M.current() return Shared.read(M.get) end

--- Writes one setting, then reads them again.
--- @param key string One of M.KEYS.
--- @param value any
--- @return boolean committed
function M.set(key, value)
	local entry = Manifest.find_entry_by_path(key)
	if not entry or not valid(entry, value) then error("refused clipboard setting " .. tostring(key), 2) end
	return LeafWriter.write(key, value, read_file, LOG) and M.refresh()
end

--- Forgets what was read (test seam).
function M._reset_for_tests() _values = nil end

return M
