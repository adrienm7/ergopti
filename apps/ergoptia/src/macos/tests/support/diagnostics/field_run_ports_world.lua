--- tests/support/diagnostics/field_run_ports_world.lua

--- ==============================================================================
--- MODULE: Field Run Ports Test World
--- DESCRIPTION:
--- Builds diagnostics/adapters/field_run_ports.lua over module doubles for its
--- behaviour tests, with a file system and a preference store over tables.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "diagnostics.adapters.field_run_ports"

local BASE_MODULES = {
	MODULE, "core.logger.engine.logger", "core.fs.adapters.file_system", "core.process.adapters.shell_runner",
	"core.events.timer_scheduler", "diagnostics.adapters.field_check_ports",
}

--- Doubles of the owners every step goes through.
local function install_base(world, run)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(...) run.logs[#run.logs + 1] = { level, ... } end
	end
	run.logger = logger
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.adapters.file_system"] = {}
	package.loaded["core.process.adapters.shell_runner"] = { exec = function(command)
		run.shell[#run.shell + 1] = command
	end }
	package.loaded["core.events.timer_scheduler"] = {
		after = function(seconds, fn)
			run.timers[#run.timers + 1] = seconds
			fn()
			return "handle"
		end,
		cancel = function() end,
	}
	package.loaded["diagnostics.adapters.field_check_ports"] = {
		smallest_model = function(backend, installed)
			run.smallest[#run.smallest + 1] = backend
			run.installed_filter = installed
			return world.model
		end,
		new = function() return "check-ports" end,
	}
end

--- Builds the ports over doubles, then runs the body.
--- @param world table { modules, hs, globals, files }
--- @param body function fn(ports, run, Module)
--- @return table run Recorded calls.
function M.with_ports(world, body)
	local run = { logs = {}, shell = {}, timers = {}, smallest = {} }
	local names = {}
	for _, name in ipairs(BASE_MODULES) do names[#names + 1] = name end
	for name in pairs(world.modules or {}) do
		local known = false
		for _, base in ipairs(BASE_MODULES) do known = known or base == name end
		if not known then names[#names + 1] = name end
	end
	helpers.with_stub_scope(names, function()
		install_base(world, run)
		for name, double in pairs(world.modules or {}) do package.loaded[name] = double end
		_G.hs = world.hs or { processInfo = { processID = 4321 } }
		local swaps = {}
		for _, entry in ipairs(world.globals or {}) do
			swaps[#swaps + 1] = { entry[1], entry[2], rawget(entry[1], entry[2]) }
			rawset(entry[1], entry[2], entry[3])
		end
		local ok, err = xpcall(function()
			package.loaded[MODULE] = nil
			local Module = require(MODULE)
			body(Module.new("/repo"), run, Module)
		end, debug.traceback)
		for index = #swaps, 1, -1 do rawset(swaps[index][1], swaps[index][2], swaps[index][3]) end
		if not ok then error(err, 0) end
	end)
	return run
end

--- A file system double over a table of files.
function M.file_system(files, script)
	script = script or {}
	local double = { calls = {} }
	double.read = function(path) return files[path] end
	double.read_with_status = function(path)
		if script.status and script.status[path] then return nil, script.status[path] end
		if files[path] == nil then return nil, "absent" end
		return files[path], "ok"
	end
	double.write = function(path, text)
		double.calls[#double.calls + 1] = { "write", path, text }
		if script.write ~= nil then return script.write end
		files[path] = text
		return true
	end
	double.delete = function(path)
		double.calls[#double.calls + 1] = { "delete", path }
		if script.delete ~= nil then return script.delete end
		files[path] = nil
		return true
	end
	double.exists = function(path) return script.exists and script.exists[path] end
	return double
end

--- A preference store over a table.
function M.storage(settings, script)
	script = script or {}
	return {
		keys = function()
			local keys = {}
			for key in pairs(settings) do keys[#keys + 1] = key end
			table.sort(keys)
			return keys
		end,
		get = function(key) return settings[key] end,
		set = function(key, value)
			if script.set ~= nil then return script.set end
			settings[key] = value
			return true
		end,
		delete = function(key)
			if script.delete ~= nil then return script.delete end
			settings[key] = nil
			return true
		end,
	}
end

--- Runs one step and returns its single answer.
function M.step(world, declaration)
	local answers = {}
	local run = M.with_ports(world, function(ports)
		ports.run_step(declaration, function(verdict, codes, report)
			answers[#answers + 1] = { verdict = verdict, codes = codes, report = report }
		end)
	end)
	helpers.assert_eq(#answers, 1, "the step finishes exactly once")
	return answers[1], run
end

return M
