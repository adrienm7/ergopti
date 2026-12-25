--- tests/unit/core/logger/test_monotonic_backends.lua

--- ==============================================================================
--- MODULE: Monotonic Clock Backends
--- DESCRIPTION:
--- The millisecond clock under each runtime: libuv's nanosecond counter when it
--- is there, whole seconds of the wall clock when it is not, and the resolution
--- each one admits.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.logger.engine.monotonic"

--- Runs one case with a chosen luv and wall clock.
--- @param luv any A luv double, or "missing" for a runtime without it.
--- @param body function Receives the freshly loaded clock.
local function with_clock(luv, body)
	local loaded, preload = package.loaded.luv, package.preload.luv
	local previous, time = package.loaded[MODULE], os.time
	if luv == "missing" then
		package.loaded.luv = nil
		package.preload.luv = function() error("no luv on this runtime") end
	else
		package.loaded.luv = luv
	end
	package.loaded[MODULE] = nil
	os.time = function() return 1700000000 end
	local ok, err = xpcall(function() body(require(MODULE)) end, debug.traceback)
	os.time = time
	package.loaded.luv, package.preload.luv = loaded, preload
	package.loaded[MODULE] = previous
	if not ok then error(err, 0) end
end

helpers.describe("linux-monotonic-backends", function()
	helpers.it("converts libuv's nanoseconds to milliseconds and seconds", function()
		with_clock({ hrtime = function() return 2500000000 end }, function(Clock)
			helpers.assert_eq(Clock.now_ms(), 2500)
			helpers.assert_eq(Clock.now_sec(), 2.5)
			helpers.assert_eq(Clock.backend(), "luv.hrtime")
			helpers.assert_eq(Clock.has_hires(), true)
			helpers.assert_eq(Clock.resolution_ms(), 0)
		end)
	end)

	helpers.it("without libuv, or without its counter, counts whole seconds and admits it", function()
		for label, luv in pairs({ ["no luv"] = "missing", ["no hrtime"] = {} }) do
			with_clock(luv, function(Clock)
				helpers.assert_eq(Clock.now_ms(), 1700000000000, label)
				helpers.assert_eq(Clock.now_sec(), 1700000000, label)
				helpers.assert_eq(Clock.backend(), "os.time", label)
				helpers.assert_eq(Clock.has_hires(), false, label)
				helpers.assert_eq(Clock.resolution_ms(), 1000, label)
			end)
		end
	end)
end)
