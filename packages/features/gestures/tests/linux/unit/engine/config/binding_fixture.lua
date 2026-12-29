--- tests/unit/gestures/engine/config/binding_fixture.lua

--- ==============================================================================
--- MODULE: Gesture Binding Fixture
--- DESCRIPTION:
--- Loads a private gesture manager with chosen doubles and a recording logger,
--- and puts the module cache back afterwards, for the tests of its bindings and
--- configuration.
---
--- FEATURES & RATIONALE:
--- 1. Not a test file: the binding tests of this folder load it by path.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local MANAGER = "gestures.engine.manager"
local LOGGER = "core.logger.engine.shim"

--- Runs a body against a fresh manager.
--- @param options table { stubs = { [module] = double }, init = table|false,
---   stored_master = true to let the file or the manifest choose the master }
--- @param body function body(manager, logs): logs is a list of { level, text }.
function M.with_manager(options, body)
	local stubs = {}
	for name, double in pairs(options.stubs or {}) do stubs[name] = double end
	local logs = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(_, message, ...)
			logs[#logs + 1] = { level = level, text = select("#", ...) > 0 and string.format(message, ...) or message }
		end
	end
	stubs[LOGGER] = logger

	local saved, names = {}, { MANAGER }
	for name in pairs(stubs) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	for name, double in pairs(stubs) do package.loaded[name] = double end
	package.loaded[MANAGER] = nil

	local ok, failure = xpcall(function()
		local manager = require(MANAGER)
		if options.init ~= false then
			local init = options.init or {}
			if init.enabled == nil and not options.stored_master then init.enabled = false end
			manager.init(init)
		end
		body(manager, logs)
	end, debug.traceback)

	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

--- Runs a body against a temporary configuration file, removed afterwards.
--- @param content string|nil Nil leaves the file absent.
--- @param body function body(path, read)
function M.with_config(content, body)
	local path = os.tmpname()
	if content == nil then
		os.remove(path)
	else
		local file = assert(io.open(path, "wb"))
		assert(file:write(content))
		assert(file:close())
	end
	local function read()
		local file = io.open(path, "rb")
		if not file then return nil end
		local text = file:read("*a")
		file:close()
		return text
	end
	local ok, failure = xpcall(function() body(path, read) end, debug.traceback)
	os.remove(path)
	if not ok then error(failure, 0) end
end

--- Whether one record of a level holds a plain fragment.
--- @return boolean
function M.logged(logs, level, fragment)
	for _, record in ipairs(logs) do
		if record.level == level and record.text:find(fragment, 1, true) then return true end
	end
	return false
end

return M
