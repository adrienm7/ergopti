--- tests/unit/shortcuts/manager/writer_double.lua

--- ==============================================================================
--- MODULE: Configuration Writer Double
--- DESCRIPTION:
--- A copy of the real TOML writer whose reads and writes a case can override,
--- installed before the manager loads so the manager captures it.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"

--- A prepare hook for the manager fixture.
--- @param world table world.on_read(path) and world.on_write(path, rows) override
---   the real calls when they return something.
function M.prepare(world)
	local real = require(WRITER)
	local double = {}
	for name, value in pairs(real) do double[name] = value end
	double.read_classified = function(path, ...)
		if world.on_read then
			local content, status = world.on_read(path)
			if status then return content, status end
		end
		return real.read_classified(path, ...)
	end
	double.batch_write = function(path, rows, ...)
		if world.on_write then return world.on_write(path, rows) end
		return real.batch_write(path, rows, ...)
	end
	world.writer = double
	package.loaded[WRITER] = double
end

--- A prepare hook under which the writer cannot be loaded at all.
function M.absent()
	package.loaded[WRITER] = nil
	package.preload[WRITER] = function() error("no writer in this build") end
end

return M
