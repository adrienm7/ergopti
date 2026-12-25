--- tests/support/platform/system_session.lua

--- ==============================================================================
--- MODULE: Scripted Desktop Session
--- DESCRIPTION:
--- What a platform/system adapter sees of the session it runs in: its
--- environment variables, the programs the trusted resolver finds and what each
--- command answers. Every seam is put back, whatever the case under it does.
--- ==============================================================================

local M = {}

local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")

local LOGGER = "core.logger.engine.shim"

--- Loads a private copy of a module and leaves the cache as it found it.
--- @param name string Dotted module name.
--- @return any module
local function private_copy(name)
	local cached = package.loaded[name]
	package.loaded[name] = nil
	local ok, module = pcall(require, name)
	package.loaded[name] = cached
	if not ok then error(module, 0) end
	return module
end

--- Loads a private copy of a module whose log lines are recorded.
--- @param name string Dotted module name.
--- @return any module
--- @return table log The recorded lines { level, text }; log.levels() joins their levels in order.
function M.load_with_log(name)
	-- A first copy binds the module's dependencies to the real logger, so the
	-- recorder reaches this module alone.
	private_copy(name)
	local lines, recorder = {}, {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		recorder[level] = function(tag, wording, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(wording, ...) }
		end
	end
	function lines.levels()
		local levels = {}
		for index, line in ipairs(lines) do levels[index] = line.level end
		return table.concat(levels, ",")
	end
	local logger = package.loaded[LOGGER]
	package.loaded[LOGGER] = recorder
	local ok, module = pcall(private_copy, name)
	package.loaded[LOGGER] = logger
	if not ok then error(module, 0) end
	return module, lines
end

--- Runs a body, then its cleanup, and raises what the body raised.
--- @param body function
--- @param cleanup function
--- @param ... any Arguments of the body.
local function guarded(body, cleanup, ...)
	local outcome = { xpcall(body, debug.traceback, ...) }
	cleanup()
	if not outcome[1] then error(outcome[2], 0) end
end

--- Runs a body under an environment whose named variables are the given ones.
--- @param variables table name -> string, or false for a variable that is not set.
--- @param body function
function M.with_environment(variables, body)
	local original = os.getenv
	os.getenv = function(name)
		local value = variables[name]
		if value == nil then return original(name) end
		return value or nil
	end
	guarded(body, function() os.getenv = original end)
end

--- Runs a body on a machine that has only the given programs.
--- @param programs table List of program names.
--- @param answer function (command) -> output string, or nil and a reason for a command that fails.
--- @param body function Receives the list of the commands run, in order.
function M.with_programs(programs, answer, body)
	local present, commands = {}, {}
	for _, name in ipairs(programs) do present[name] = true end
	SystemCommands._set_available(function(name, question)
		if question == "has" then return present[name] == true end
		return nil
	end)
	Shell._set_runner(function(command)
		commands[#commands + 1] = command
		local output, reason = answer(command)
		return { ok = output ~= nil, output = output or "", error = reason }
	end)
	guarded(body, function()
		Shell._reset_runner()
		SystemCommands._set_available(nil)
	end, commands)
end

return M
