--- hotstrings/engine/dynamic/typography/typography_settings.lua

--- ==============================================================================
--- MODULE: Typography Settings (Linux)
--- DESCRIPTION:
--- The Linux owner of the manifest section `hotstrings.typography`
--- (design page typography.md): reads and writes its leaves in config.toml and
--- publishes them to the shared layer (hotstrings/engine/dynamic/typography/layer.lua).
---
--- FEATURES & RATIONALE:
--- 1. Absence is the manifest default, read through the manifest reader: the
---    defaults have one source.
--- 2. A stored value of the wrong shape is reported as outdated and read as its
---    default, as every other Linux reader of config.toml does.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Manifest = require("menu.engine.manifest_reader")
local Paths = require("settings.engine.paths")
local Writer = require("core.text.engine.toml_codec.writer")
local LeafWriter = require("settings.engine.leaf_writer")
local Codec = require("core.text.engine.toml_codec")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Layer = require("hotstrings.engine.dynamic.typography.layer")
local KEY = require("settings._generated.keys").KEY
local LEAF = require("settings._generated.keys").LEAF

local LOG = "hotstrings.typography_settings"
local PREFIX = KEY.HOTSTRINGS_TYPOGRAPHY .. "."

local _settings = nil
local _started = false




-- ===================================
-- ===================================
-- ======= 1/ Reading ================
-- ===================================
-- ===================================

--- The codes of the languages with rules, in the manifest's order.
--- @return table
function M.languages()
	return assert(Manifest.find_entry_by_path(PREFIX .. LEAF.LANGUAGE), "the manifest lacks the typography language").enum_values
end

--- Whether a stored value fits its leaf.
local function is_valid(name, value)
	if name ~= LEAF.LANGUAGE then return type(value) == "boolean" end
	for _, code in ipairs(M.languages()) do
		if code == value then return true end
	end
	return false
end

--- Resolves the leaves of a decoded configuration.
--- @param document table Decoded config.toml.
--- @param mark function|nil Cleanup mark(...segments) for every leaf kept.
--- @return table settings
local function resolve(document, mark)
	local hotstrings = ConfigOutdated.settings_table(document[KEY.HOTSTRINGS], { KEY.HOTSTRINGS }, Logger) or {}
	local section = ConfigOutdated.settings_table(hotstrings[LEAF.TYPOGRAPHY],
		{ KEY.HOTSTRINGS, LEAF.TYPOGRAPHY }, Logger) or {}
	local settings = {}
	local function read(name)
		local value = section[name]
		if value ~= nil and not is_valid(name, value) then
			ConfigOutdated.report({ KEY.HOTSTRINGS, LEAF.TYPOGRAPHY, name }, ConfigOutdated.REFUSED, Logger)
			value = nil
		elseif value ~= nil and mark then
			mark(KEY.HOTSTRINGS, LEAF.TYPOGRAPHY, name)
		end
		if value == nil then value = Manifest.default_for(PREFIX .. name) end
		settings[name] = value
	end
	for _, name in ipairs(Layer.SWITCHES) do read(name) end
	read(LEAF.LANGUAGE)
	return settings
end

--- Reads config.toml once.
local function read_settings()
	local content, status, detail = Writer.read_classified(Paths.config("config.toml"))
	assert(status == "ok" or status == "absent", "typography configuration is unreadable: " .. tostring(detail))
	local decoded = Codec.decode(content or "")
	assert(type(decoded) == "table", "typography configuration is malformed")
	return resolve(decoded), { status = status, content = content }
end

--- Marks the leaves this owner reads, for the unused-key cleanup.
--- @param document table Decoded config.toml.
--- @param mark function mark(...segments).
function M.mark_config_reads(document, mark)
	resolve(document, mark)
end

--- Reads the settings again and, once started, publishes them to the layer. An
--- unreadable file keeps the settings in force, the defaults before the first read.
--- @param reason string What asked, for the log.
--- @return boolean applied
function M.refresh(reason)
	local called, outcome = pcall(read_settings)
	if not called then
		Logger.error(LOG, "Typography settings refresh (%s) refused: %s.", reason, tostring(outcome))
		return false
	end
	_settings = outcome
	return not _started or Layer.configure(outcome)
end

--- The settings in force.
--- @return table
function M.current()
	if _settings == nil and not M.refresh("first read") then _settings = resolve({}) end
	return _settings
end

--- Starts the layer on the stored settings. Once, after « ready ».
--- @return boolean started
function M.start()
	if _started then error("the typography layer is already started", 2) end
	Layer.init({
		platform = "linux",
		read_shared = function(path)
			local handle = assert(io.open(require("core.fs.engine.paths").shared(path), "rb"))
			local text = handle:read("*a")
			handle:close()
			return text
		end,
	})
	_started = true
	return Layer.configure(M.current())
end

--- Starts the layer from the loop: a failure leaves typography off, in the log.
function M.start_or_report()
	local called, failure = pcall(M.start)
	if not called then Logger.error(LOG, "The typography layer was not started: %s.", tostring(failure)) end
end




-- ===================================
-- ===================================
-- ======= 2/ Writing ================
-- ===================================
-- ===================================

--- Writes one leaf, then applies the settings.
--- @param name string A leaf of the section.
--- @param value any Its new value.
--- @return boolean committed
function M.set(name, value)
	if not is_valid(name, value) then error("typography setting " .. tostring(name) .. " refuses that value", 2) end
	local path = PREFIX .. name
	return LeafWriter.write(path, value, read_settings, LOG) and M.refresh("menu")
end

--- Forgets everything (test seam).
function M._reset_for_tests()
	_settings, _started = nil, false
	Layer._reset_for_tests()
end

return M
