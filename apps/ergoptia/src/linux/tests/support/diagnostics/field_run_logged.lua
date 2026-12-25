--- tests/support/diagnostics/field_run_logged.lua

--- ==============================================================================
--- MODULE: Logged Field Run (Linux diagnostics)
--- DESCRIPTION:
--- A field run module loaded over a recording logger, the in-memory sessions it
--- drives and the daemon stop a port can trigger in the middle of a write.
--- ==============================================================================

local Doubles = require("tests.support.diagnostics.module_doubles")
local World = require("tests.support.diagnostics.field_run_world")

local M = {}

M.NAME = "diagnostics.engine.field_run.field_run"

--- Loads a fresh module whose every log line is kept as "level tag: message".
--- @return table module, table lines
function M.load()
	local lines, logger, module = {}, {}, nil
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence" }) do
		logger[level] = function(tag, format, ...)
			lines[#lines + 1] = level .. " " .. tag .. ": " .. string.format(format, ...)
		end
	end
	Doubles.with({ ["core.logger.engine.shim"] = logger }, { M.NAME }, function() module = require(M.NAME) end)
	return module, lines
end

--- How many times the module logged this message at this level.
function M.count(lines, level, message)
	local wanted, found = level .. " " .. M.NAME .. ": " .. message, 0
	for _, line in ipairs(lines) do
		if line == wanted then found = found + 1 end
	end
	return found
end

--- A started session over an in-memory world.
--- @param options table|nil World options.
--- @return table session, table world, table lines, table module
function M.started(options)
	local module, lines = M.load()
	local w = World.world(options)
	local session = module.new({ spec = World.shipped(), folder = World.FOLDER, pid = 1, ports = w.ports })
	session:start()
	return session, w, lines, module
end

--- Stops the daemon inside the first write of a path holding the fragment.
function M.stop_on_write(session, w, fragment)
	local write, stopped = w.ports.write, false
	w.ports.write = function(path, text)
		local written = write(path, text)
		if not stopped and path:find(fragment, 1, true) then
			stopped = true
			session:stop()
		end
		return written
	end
end

return M
