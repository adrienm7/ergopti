--- tests/unit/core/timing/test_host_zone.lua

--- ==============================================================================
--- MODULE: Host Time Zone Conversions
--- DESCRIPTION:
--- Reads the host zone adapter in child processes that run in a fixed POSIX
--- zone (Paris rules), so the expected fields are known whatever the zone of
--- the machine running the suite: winter, summer, a year boundary, and local
--- calendar fields back to their instant.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("core.text.engine.utils_core")

-- Paris, without the zoneinfo files a minimal host may lack
local PARIS = "CET-1CEST,M3.5.0/2,M10.5.0/3"

-- Instants computed with GNU date: date -u -d '2026-07-14 07:08:07' +%s
local READINGS = {
	{ name = "a summer day", seconds = 1784012887, fields = "2026-7-14 9:8:7" },
	{ name = "a winter day", seconds = 1768517998, fields = "2026-1-15 23:59:58" },
	{ name = "a new year already begun", seconds = 1798759805, fields = "2027-1-1 0:30:5" },
}

--- Runs a Lua chunk in the Paris zone, with the adapter as `Zone`.
--- @param chunk string
--- @return string output
local function in_paris(chunk)
	local source = "package.path = " .. string.format("%q", package.path)
		.. "; local Zone = require('core.timing.host_zone'); " .. chunk
	local pipe = assert(io.popen("TZ=" .. Shell.shell_quote(PARIS) .. " " .. Shell.shell_quote(assert(arg and arg[-1]))
		.. " -e " .. Shell.shell_quote(source) .. " 2>&1"))
	local output = pipe:read("*a")
	pipe:close()
	return output
end

helpers.describe("the host time zone adapter", function()
	for _, reading in ipairs(READINGS) do
		helpers.it("reads the local calendar of " .. reading.name, function()
			helpers.assert_eq(in_paris("local f = Zone.local_fields(" .. reading.seconds .. ");"
				.. "io.write(string.format('%d-%d-%d %d:%d:%d', f.year, f.month, f.day, f.hour, f.min, f.sec))"),
				reading.fields)
		end)

		helpers.it("finds the instant of " .. reading.name, function()
			local year, month, day, hour, min, sec = reading.fields:match("(%d+)-(%d+)-(%d+) (%d+):(%d+):(%d+)")
			helpers.assert_eq(in_paris(string.format("io.write(string.format('%%d', Zone.local_epoch({ "
				.. "year = %s, month = %s, day = %s, hour = %s, min = %s, sec = %s })))",
				year, month, day, hour, min, sec)), tostring(reading.seconds))
		end)
	end

	helpers.it("gives an instant back from its fields in this machine's own zone", function()
		local Zone = require("core.timing.host_zone")
		for _, reading in ipairs(READINGS) do
			helpers.assert_eq(Zone.local_epoch(Zone.local_fields(reading.seconds)), reading.seconds, reading.name)
		end
	end)

	helpers.it("ignores a daylight-saving flag left in the fields", function()
		-- os.date's own table says isdst; in winter a true flag would shift the hour
		helpers.assert_eq(in_paris("io.write(string.format('%d', Zone.local_epoch({ year = 2026, month = 1,"
			.. " day = 15, hour = 23, min = 59, sec = 58, isdst = true })))"), "1768517998")
	end)
end)
