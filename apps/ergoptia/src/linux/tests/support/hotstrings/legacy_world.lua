--- tests/support/hotstrings/legacy_world.lua

--- ==============================================================================
--- MODULE: Legacy Hotstring Import World
--- DESCRIPTION:
--- A storage.json adapter in memory, a private config.toml and the words of one
--- import, shared by the tests of the legacy hotstring import.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codec = require("core.text.engine.toml_codec")

local M = {}

--- An in-memory storage adapter.
--- @param values table Initial keys.
--- @return table adapter
local function storage(values)
	local adapter = { values = values, refuse_delete = false }
	function adapter.has(key) return adapter.values[key] ~= nil end
	function adapter.get(key, default)
		local value = adapter.values[key]
		if value == nil then return default end
		return value
	end
	function adapter.delete(key)
		if adapter.refuse_delete then return false end
		adapter.values[key] = nil
		return true
	end
	return adapter
end

local function read(path)
	local handle = io.open(path, "r")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Runs body with the import and the preference owner routed to a private file.
--- @param content string|nil Initial config.toml bytes; nil is an absent file.
--- @param body function body(Import, path, Preferences)
local function with_config(content, body)
	local previous = {}
	for _, name in ipairs({ "hotstrings.engine.matcher.preferences", "hotstrings.engine.matcher.terminator_settings",
		"hotstrings.engine.legacy_hotstring_storage" }) do
		previous[name] = package.loaded[name] or false
		package.loaded[name] = nil
	end
	local path = string.format("%s/ergopti_legacy_hotstrings_%d_%d/config.toml",
		(os.getenv("TMPDIR") or "/tmp"):gsub("/+$", ""), os.time(), math.random(100000, 999999))
	local directory = path:match("^(.*)/[^/]+$")
	if content then
		assert(os.execute("mkdir -p '" .. directory .. "'"))
		local handle = assert(io.open(path, "w"))
		handle:write(content)
		handle:close()
	end
	local ok, err = pcall(function()
		local Preferences = require("hotstrings.engine.matcher.preferences")
		assert(Preferences._set_file_for_test(path))
		body(require("hotstrings.engine.legacy_hotstring_storage"), path, Preferences)
	end)
	for name, value in pairs(previous) do package.loaded[name] = value or nil end
	os.remove(path)
	os.remove(path .. ".tmp")
	os.remove(directory)
	if not ok then error(err, 0) end
end

--- Runs one import over a config.toml and a storage, and reports what it said.
--- @return string result « true », « false » or the refusal raised.
local function imported(content, values, families, body)
	local logs = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error", "info", "start", "success" }) do
		logger[level] = function(source, format, ...)
			logs[#logs + 1] = level .. " " .. source .. " " .. format:format(...)
		end
	end
	local shim = package.loaded["core.logger.engine.shim"]
	package.loaded["core.logger.engine.shim"] = logger
	local ok, problem = pcall(with_config, content, function(Import, path, Preferences)
		local adapter = storage(values)
		local result = Import.import({ path = path, storage = adapter, families = families })
		local text = read(path)
		local document = text and Codec.decode(text)
		body(tostring(result), document and document.hotstrings or {}, table.concat(logs, "\n"), adapter,
			Preferences, path)
	end)
	package.loaded["core.logger.engine.shim"] = shim
	if not ok then error(problem, 0) end
end

M.storage, M.read, M.with_config, M.imported = storage, read, with_config, imported

return M
