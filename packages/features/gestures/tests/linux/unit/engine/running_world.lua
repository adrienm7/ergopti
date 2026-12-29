--- tests/unit/gestures/engine/running_world.lua

--- ==============================================================================
--- MODULE: A Gestures Manager Over Recorded Ports
--- DESCRIPTION:
--- Loads a fresh gestures manager with every native port recorded: the virtual
--- keyboard, the shell, the background command owner, the logger and whatever
--- modules a case declares. The whole module cache is put back afterwards, so
--- no double outlives its case.
---
--- FEATURES & RATIONALE:
--- 1. Not a test file: the running tests of this folder load it by path.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MANAGER = "gestures.engine.manager"
local LEVELS = { "trace", "done", "debug", "info", "warn", "error", "start", "success" }

--- A logger that keeps every formatted line with its level.
--- @param lines table
--- @return table logger
local function recording_logger(lines)
	local logger = { set_level = function() end, set_sink = function() end,
		ring_buffer_snapshot = function() return {} end }
	for _, level in ipairs(LEVELS) do
		logger[level] = function(_, fmt, ...)
			local formatted, text = pcall(string.format, fmt, ...)
			lines[#lines + 1] = level .. " " .. (formatted and text or tostring(fmt))
		end
	end
	return logger
end

--- The ports every case shares.
--- @param world table
--- @param options table
--- @return table modules
local function default_ports(world, options)
	return {
		["core.logger.engine.shim"] = recording_logger(world.lines),
		["gestures.engine.combo_emitter"] = {
			press = function(combo)
				world.pressed[#world.pressed + 1] = combo
				if world.press_result == "unknown" then return nil end
				return world.press_result ~= false, world.press_receipt
			end,
			can_fallback = function() return world.fallback == true end,
			modifier_codes = {},
		},
		["gestures.engine.background_commands"] = {
			run = function(command, label, private)
				world.background[#world.background + 1] = { command = command, label = label, private = private }
				return true
			end,
		},
		["core.process.adapters.shell_runner"] = setmetatable({
			run = function(command)
				world.shell[#world.shell + 1] = command
				return world.shell_succeeds == true
			end,
		}, { __index = options.real_shell }),
	}
end

--- Runs a case over a fresh manager.
--- @param options table { modules?, late?, init?, no_init? } `modules` are
---   installed before the manager loads, `late` after it initialized.
--- @param body function(world)
function M.run(options, body)
	local snapshot = {}
	for name, value in pairs(package.loaded) do snapshot[name] = value end
	local real_execute = os.execute
	local world = { lines = {}, pressed = {}, background = {}, shell = {}, executed = {} }
	local ok, failure = xpcall(function()
		options.real_shell = require("core.process.adapters.shell_runner")
		local modules = default_ports(world, options)
		for name, value in pairs(options.modules or {}) do modules[name] = value end
		for name, value in pairs(modules) do package.loaded[name] = value end
		package.loaded["gestures.engine.media_actions"] = nil
		os.execute = function(command)
			world.executed[#world.executed + 1] = command
			if world.execute_result ~= nil then return world.execute_result end
			return 0
		end
		world.M = helpers.load_module(MANAGER)
		if not options.no_init then
			local init = { enabled = false, persist = false }
			for name, value in pairs(options.init or {}) do init[name] = value end
			world.M.init(init)
		end
		-- Lazy dependencies, installed after init so it loads the real ones.
		for name, value in pairs(options.late or {}) do package.loaded[name] = value end
		body(world)
	end, debug.traceback)
	os.execute = real_execute
	for name in pairs(package.loaded) do
		if snapshot[name] == nil then package.loaded[name] = nil end
	end
	for name, value in pairs(snapshot) do package.loaded[name] = value end
	if not ok then error(failure, 0) end
end

--- How many recorded log lines start with the level and hold the text.
--- @param world table
--- @param level string
--- @param needle string
--- @return integer
function M.count(world, level, needle)
	local count = 0
	for _, line in ipairs(world.lines) do
		if line:sub(1, #level + 1) == level .. " " and line:find(needle, 1, true) then count = count + 1 end
	end
	return count
end

--- Fails when anything was warned about or reported as an error.
--- @param world table
function M.assert_quiet(world)
	for _, line in ipairs(world.lines) do
		helpers.assert_true(not line:match("^warn ") and not line:match("^error "), line)
	end
end

return M
