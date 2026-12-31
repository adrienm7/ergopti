--- metrics/engine/preferences.lua

--- ==============================================================================
--- MODULE: Canonical Metrics Preferences (Linux)
--- DESCRIPTION:
--- Owns the collector and WPM choices in config.toml: the booleans, the numbers and the one
--- list of applications whose typing is never recorded. Widget positions and
--- collected data retain their separate owners; legacy storage cannot grant
--- consent or reactivate a preference removed by the canonical scope writer.
--- ==============================================================================

local M = {}
local Manifest = require("menu.engine.manifest_reader")
local ConfigPaths = require("settings.engine.paths")
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")
local Logger = require("core.logger.engine.shim")
local ConfigOutdated = require("settings.engine.migration.outdated")
local ValueCheck = require("settings.engine.value_check")
local LOG = "metrics.engine.preferences"
local _scope_owner = nil

--- Admits ordinary preference mutation only outside a retained scope transaction.
--- @return boolean admitted
function M.admit() return _scope_owner == nil end

--- Acquires the metrics preference domain before any scope effects.
--- @param owner table Transaction identity.
--- @return boolean acquired
function M.acquire(owner)
	if type(owner) ~= "table" or _scope_owner ~= nil then return false end
	_scope_owner = owner
	return true
end

--- Releases only the exact owner after all compensation has settled.
--- @param owner table Transaction identity.
--- @return boolean released
function M.release(owner)
	if _scope_owner ~= owner or owner.pending() then return false end
	_scope_owner = nil
	return true
end

local function owned_as(path, kind)
	local entry = type(path) == "string" and Manifest.find_entry_by_path(path) or nil
	assert(entry and path:match("^metrics%.[^.]+$") and entry.type == kind,
		"unknown " .. kind .. " metrics preference: " .. tostring(path))
	return path:sub(#"metrics." + 1)
end

local function owned(path) return owned_as(path, "boolean") end

--- Whether a decoded value is one of a number preference's.
--- @param path string Canonical manifest path.
--- @param value any
--- @return boolean
local function number_of(path, value)
	return ValueCheck.check_value(ValueCheck.declaration(path), value).ok
end

--- Whether a decoded value is a list of strings.
--- @param value any
--- @return boolean
local function string_list(value)
	if type(value) ~= "table" then return false end
	for index = 1, #value do if type(value[index]) ~= "string" then return false end end
	for key in pairs(value) do
		if type(key) ~= "number" or key < 1 or key > #value then return false end
	end
	return true
end

--- Resolves owned booleans from one parsed configuration without file effects.
--- A leaf an older build or a hand edit left in another shape is outdated
--- configuration for that leaf alone: warned once, read as its neutral
--- default (never as consent) and left unmarked for the cleanup.
--- @param config table Parsed canonical configuration.
--- @param mark function|nil Exact consumed-key collector.
--- @param written table|nil Set of paths the caller's own transaction wrote:
---   those must hold a boolean, since a wrong one is that write's failure.
--- @return table values Canonical path to effective boolean.
function M.resolve(config, mark, written)
	assert(type(config) == "table", "metrics preferences contain malformed TOML")
	local metrics = config.metrics
	if metrics ~= nil and type(metrics) ~= "table" then
		ConfigOutdated.report({ "metrics" }, "a table of settings is expected here", Logger)
		metrics = nil
	end
	local values = {}
	metrics = metrics or {}
	for _, entry in ipairs(Manifest.features()) do
		if entry.path:match("^metrics%.[^.]+$") and entry.type == "boolean" then
			local key = owned(entry.path)
			local value = metrics[key]
			if value ~= nil and type(value) ~= "boolean" then
				assert(not (written and written[entry.path]), "invalid boolean metrics preference: " .. entry.path)
				ConfigOutdated.report({ "metrics", key }, "the value is not a boolean", Logger)
				value = nil
			end
			if mark and value ~= nil then mark("metrics", key) end
			if value == nil then value = Manifest.default_for(entry.path) end
			values[entry.path] = value
		elseif entry.path:match("^metrics%.[^.]+$") and entry.type == "number" then
			local key = owned_as(entry.path, "number")
			local value = metrics[key]
			if value ~= nil and not number_of(entry.path, value) then
				assert(not (written and written[entry.path]), "invalid number metrics preference: " .. entry.path)
				ConfigOutdated.report({ "metrics", key }, "the value is not one of its numbers", Logger)
				value = nil
			end
			if mark and value ~= nil then mark("metrics", key) end
			if value == nil then value = Manifest.default_for(entry.path) end
			values[entry.path] = value
		elseif entry.path:match("^metrics%.[^.]+$") and entry.type == "array" then
			local key = owned_as(entry.path, "array")
			local value = metrics[key]
			if value ~= nil and not string_list(value) then
				assert(not (written and written[entry.path]), "invalid list metrics preference: " .. entry.path)
				ConfigOutdated.report({ "metrics", key }, "the value is not a list of strings", Logger)
				value = nil
			end
			if mark and value ~= nil then mark("metrics", key) end
			if value == nil then value = Manifest.default_for(entry.path) end
			local copy = {}
			for index = 1, #value do copy[index] = value[index] end
			values[entry.path] = copy
		end
	end
	return values
end

--- Reads validated values and their exact source for conditional publication.
--- @return table values Canonical effective preferences.
--- @return table source Classified source bytes.
--- @return table config Decoded source before neutral defaults are resolved.
--- @return table shapes Canonical source array/map evidence.
function M.snapshot()
	local bytes, status, detail = Writer.read_classified(ConfigPaths.config("config.toml"))
	assert(status == "ok" or status == "absent", "metrics preferences are unreadable: " .. tostring(detail))
	local config, shapes = Codec.decode_with_shapes(bytes or "")
	return M.resolve(config), { status = status, content = bytes }, config, shapes
end

--- Reads one declared boolean without creating a file or caching a refusal.
--- @param path string Canonical manifest path.
--- @param require_valid_type boolean|nil Reject malformed source instead of its neutral default.
--- @return boolean|nil value Nil means unknown when strict source admission is requested.
function M.get(path, require_valid_type)
	local key = owned(path)
	local values, _, config, shapes = M.snapshot()
	if require_valid_type == true then
		local metrics = config.metrics
		if metrics ~= nil and (type(metrics) ~= "table" or shapes.arrays[metrics]) then return nil end
		local value = metrics and metrics[key]
		if value ~= nil and type(value) ~= "boolean" then return nil end
	end
	return values[path]
end

--- Reads one declared list of strings without creating a file.
--- @param path string Canonical manifest path.
--- @return table value A detached copy.
function M.get_list(path)
	owned_as(path, "array")
	return M.snapshot()[path]
end

--- Publishes one sparse choice while preserving unknown configuration.
--- @param path string Canonical manifest path.
--- @param value boolean|number|table New preference: a boolean, a number, or a list of strings for a list path.
--- @return boolean committed
function M.set(path, value)
	if not M.admit() then return false end
	local called, committed, detail = pcall(function()
		if type(value) == "table" then
			owned_as(path, "array")
			assert(string_list(value), "metrics list preferences require strings")
		elseif type(value) == "number" then
			owned_as(path, "number")
			assert(number_of(path, value), "metrics number preferences require one of their values")
		else
			owned(path)
			assert(type(value) == "boolean", "metrics preferences require boolean or list values")
		end
		local _, source = M.snapshot()
		local operation = Manifest.sparse_operation(path, value)
		return Writer.batch_write(ConfigPaths.config("config.toml"), { operation }, nil, source)
	end)
	if not called or committed ~= true then
		Logger.error(LOG, "Metrics preference '%s' was not persisted: %s.", tostring(path), tostring(called and detail or committed))
		return false
	end
	Logger.debug(LOG, "Metrics preference '%s' persisted as %s.", path,
		type(value) == "table" and (#value .. " entries") or tostring(value))
	return true
end

return M
