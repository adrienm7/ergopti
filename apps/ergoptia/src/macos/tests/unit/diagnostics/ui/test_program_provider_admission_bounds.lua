--- tests/unit/diagnostics/ui/test_program_provider_admission_bounds.lua

--- ==============================================================================
--- MODULE: Program Provider Fixture Admission Bounds
--- DESCRIPTION:
--- Three ways the full program provider fixture could report a proof it did not
--- make: a wrapper environment that only looks like a table, a file opener that
--- is not a function, and a missing folder refused for its bound instead of its
--- path. Each must fail its own case at its own check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Run = require("tests.support.diagnostics.program_provider_runs")
local Directories = require("core.fs.engine.dir")
local fails = Run.fails

--- Returns a userdata answering the two globals the official wrapper reads.
local function userdata_environment()
	local value = assert(io.tmpfile()); assert(value:close())
	debug.setmetatable(value, { __index = { table = table, type = type } })
	return value
end

--- Asks the production reader about a folder that a broken runtime lists as empty.
local function listed_as_empty(world, path, limit)
	if path ~= world.input.nonexistent then return nil end
	local saved = _G.hs
	_G.hs = { fs = { dir = function() return function() return nil end end } }
	local ok, listing, reason = pcall(Directories.collect_private, path, limit)
	_G.hs = saved
	assert(ok, listing)
	return { listing, reason }
end

helpers.describe("program provider fixture admission bounds", function()
	helpers.it("refuses a wrapper environment that is not a plain table", function()
		fails("fixture", "actual_native_runtime", 4,
			{ wrapper = function(_, spec) spec.environment = userdata_environment() end })
	end)

	helpers.it("refuses a file opener that is not a function at the origin check", function()
		fails("fixture", "actual_native_runtime", 4, { environment = function(world)
			local open = world.env.io.open
			world.env.io.open = setmetatable({}, { __call = function(_, ...) return open(...) end })
		end })
	end)

	helpers.it("refuses a runtime that lists a missing folder, within the reader's bound", function()
		fails("fixture", "native_listing_failure_is_private", 1, { listing = listed_as_empty })
	end)
end)
