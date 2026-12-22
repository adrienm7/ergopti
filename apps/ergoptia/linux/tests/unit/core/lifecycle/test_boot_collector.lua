--- tests/unit/core/lifecycle/test_boot_collector.lua

--- ==============================================================================
--- MODULE: Garbage Collector While the Modules Load
--- DESCRIPTION:
--- The daemon's entry point stops the collector while it loads its modules: most
--- of what loading allocates is kept, so collecting on the way was work for
--- almost nothing. A daemon that kept it stopped would grow without end, so
--- these cases pin the only places it is stopped and started again.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The position of a text in the entry point, which must hold it once.
--- @param source string
--- @param text string
--- @return integer
local function once(source, text)
	local at = assert(source:find(text, 1, true), "the entry point no longer holds: " .. text)
	helpers.assert_nil(source:find(text, at + 1, true), "written twice: " .. text)
	return at
end

helpers.describe("garbage collector while the modules load (boot-collector)", function()
	helpers.it("(boot-collector) stops for the guarded load and starts again before main does anything", function()
		local source = assert(helpers.read_driver_unit("local boot_guard = ..."))
		local stopped = once(source, 'collectgarbage("stop")')
		local booted = once(source, "EntryGuard.run(entry")
		helpers.assert_true(stopped < booted, "stopped before the modules load")
		local main = once(source, "\nlocal function main()\n")
		local first = source:sub(main):gsub("^\nlocal function main%(%)\n", ""):gsub("^%s*%-%-[^\n]*\n", "")
		helpers.assert_eq(first:match("^%s*([^\n]+)"), 'collectgarbage("restart")',
			"main() waits and runs for days: its first statement turns the collector on")
	end)

	helpers.it("(boot-collector) gives it back when a module refuses to load", function()
		local source = assert(helpers.read_driver_unit("local boot_guard = ..."))
		local booted = once(source, "EntryGuard.run(entry")
		local restarted = assert(source:find('collectgarbage("restart")', booted, true))
		helpers.assert_true(restarted < once(source, "if booted then return end"),
			"the failure report runs with the collector on")
	end)
end)
