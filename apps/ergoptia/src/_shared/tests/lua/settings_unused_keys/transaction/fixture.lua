--- _shared/tests/lua/settings_unused_keys/transaction/fixture.lua

--- ==============================================================================
--- MODULE: Unused Configuration Keys Transaction Fixture
--- DESCRIPTION:
--- The recording logger, the virtual files and the shared requests of the
--- transaction contract parts.
--- ==============================================================================

local M = {}

local MODULE = "settings.engine.migration.unused_keys"
local LOGGER = "core.logger.engine.logger"
local SHIM = "core.logger.engine.shim"
local PATH = "/virtual/unused_keys_mutation/config.toml"
local BACKUP = "/virtual/unused_keys_mutation/config.backup-S.toml"
local LOST = "the whole-root preview lost its exact source, record or unread ownership"
local SOURCE = "[a]\nx = 1\ny = 2\n"
local CLEANED = "[a]\ny = 2\n"
local STARTED = "start config_unused_keys: Removing 1 unused key(s) from '" .. PATH .. "'…"
local SILENT = { warn = function() end }

--- Loads the engine with a recording logger.
--- @param own_logger any What the driver's own logger module answers; nil raises.
--- @return table engine
--- @return table lines Every log line, "level tag: text".
local function load_engine(own_logger)
	local lines, logger = {}, {}
	for _, level in ipairs({ "start", "success", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			lines[#lines + 1] = level .. " " .. tag .. ": " .. string.format(format, ...)
		end
	end
	local saved = { [MODULE] = package.loaded[MODULE], [LOGGER] = package.loaded[LOGGER], [SHIM] = package.loaded[SHIM] }
	local preload = package.preload[LOGGER]
	package.loaded[MODULE] = nil
	if own_logger == "recording" then
		package.loaded[LOGGER] = logger
	else
		package.loaded[LOGGER], package.loaded[SHIM] = own_logger, logger
		if own_logger == nil then package.preload[LOGGER] = function() error("this driver has no logger of its own") end end
	end
	local ok, module = pcall(require, MODULE)
	package.preload[LOGGER] = preload
	for _, name in ipairs({ MODULE, LOGGER, SHIM }) do package.loaded[name] = saved[name] end
	assert(ok, module)
	return module, lines
end

--- Virtual files behind the engine's three seams, every request recorded.
--- @param source string|nil Initial bytes of the configuration.
--- @return table disk `{ files, calls, seams }`.
local function new_disk(source)
	local disk = { files = { [PATH] = source }, calls = {} }
	disk.seams = {
		path = PATH, stamp = "S",
		read = function(path)
			disk.calls[#disk.calls + 1] = "read " .. path
			local content = disk.files[path]
			if content == nil then return nil, "absent", "no such file" end
			return content, "ok"
		end,
		create_backup = function(path, content)
			disk.calls[#disk.calls + 1] = "backup " .. path
			if disk.files[path] then return false, "occupied" end
			disk.files[path] = content
			if disk.after_backup then disk.after_backup() end
			return true
		end,
		publish = function(path, content, expected)
			disk.calls[#disk.calls + 1] = "publish " .. path
			if disk.files[path] ~= expected.content or expected.status ~= "ok" then return false, "source changed" end
			disk.files[path] = content
			return true
		end,
	}
	return disk
end

--- Runs one removal over a disk with changed or added options.
local function remove(engine, disk, keys, changes)
	local options = { keys = keys }
	for name, value in pairs(disk.seams) do options[name] = value end
	for name, value in pairs(changes or {}) do options[name] = value end
	return engine.remove(options), options
end

local function key_x() return { section = "a", key = "x", value = "1", kind = "leaf", path = { "a", "x" } } end

local function refused(status, detail)
	return "error config_unused_keys: Unused-key cleanup of '" .. PATH .. "' refused (" .. status .. ": " .. detail
		.. "); the file was not changed."
end

--- The text of an error raised at a line of one contract part.
local function raised_here(helpers, part, action)
	local message = tostring(helpers.assert_throws(action))
	local text = message:match("transaction/" .. part .. "%.lua:%d+: (.*)$")
	helpers.assert_not_nil(text, "the error names the caller: " .. message)
	return text
end

M.PATH = PATH
M.BACKUP = BACKUP
M.LOST = LOST
M.SOURCE = SOURCE
M.CLEANED = CLEANED
M.STARTED = STARTED
M.SILENT = SILENT
M.load_engine = load_engine
M.new_disk = new_disk
M.remove = remove
M.key_x = key_x
M.refused = refused
M.raised_here = raised_here

return M
