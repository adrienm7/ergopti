--- tests/support/platform/atspi_watch/entry.lua

--- ==============================================================================
--- MODULE: Worker File Entry Points
--- DESCRIPTION:
--- Loads one of the accessibility workers as the interpreter does when the
--- daemon starts its file: with its own arguments and environment. The process
--- calls it may make (exit, standard output, module paths) are recorded instead
--- of reaching the test's process.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local Scope = require("tests.support.platform.atspi_watch.scope")

local LOADER = "core.lifecycle.engine.literal_module_loader"

--- The path of a driver module's file.
--- @param name string Dotted module name.
--- @return string path
function M.file_of(name)
	return helpers.driver_root() .. "/" .. name:gsub("%.", "/") .. ".lua"
end

--- Records what a process would do to its surroundings.
local function recorder()
	local seen = { output = "", errors = "", loaded_files = {}, installs = {}, prepends = {} }
	function seen.exit(code)
		seen.exit_code = code
		error("the process exited", 0)
	end
	--- The packaged application's module loader, as its file defines it.
	function seen.loadfile(path)
		seen.loaded_files[#seen.loaded_files + 1] = path
		return function()
			return { install = function(...)
				seen.installs[#seen.installs + 1] = { ... }
				package.loaded[LOADER] = { prepend = function(entries) seen.prepends[#seen.prepends + 1] = entries end }
			end }
		end
	end
	return seen
end

--- Loads a worker's file as a process of its own.
--- @param options table { module, file?, arguments? (nil when only required), arg0? (false for none), environment?, modules?, use? = fn(worker) }
--- @return table seen { exit_code, output, errors, installs, prepends, loaded_files, failure, path }
function M.load(options)
	local seen = recorder()
	local environment = options.environment or {}
	local arguments = options.arguments
	if arguments and options.arg0 == nil then arguments[0] = M.file_of(options.module) end
	if arguments and options.arg0 then arguments[0] = options.arg0 end
	local modules = { [LOADER] = false }
	for name, value in pairs(options.modules or {}) do modules[name] = value end
	local compiled = assert(loadfile(options.file or M.file_of(options.module)))
	Scope.run({ modules = modules, fields = {
		{ _G, "arg", arguments },
		{ _G, "loadfile", seen.loadfile },
		{ os, "getenv", function(name) return environment[name] end },
		{ os, "exit", seen.exit },
		{ io, "write", function(text) seen.output = seen.output .. text end },
		{ io, "stderr", { write = function(_, text) seen.errors = seen.errors .. text end } },
		{ package, "path", package.path },
	} }, function()
		local ok, result = pcall(compiled)
		if ok and options.use then ok, result = pcall(options.use, result) end
		seen.worker = ok and result or nil
		if not ok then seen.failure = result end
		seen.path = package.path
	end)
	return seen
end

return M
