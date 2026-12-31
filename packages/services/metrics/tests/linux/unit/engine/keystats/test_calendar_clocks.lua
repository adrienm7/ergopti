--- tests/unit/metrics/engine/keystats/test_calendar_clocks.lua

--- ==============================================================================
--- MODULE: The Clocks Behind The Statistics' Days
--- DESCRIPTION:
--- Every figure is filed under a local day. These cases fix what the clocks
--- answer when the native ones are there, missing or refusing, and where a day
--- is cut when the calendar moves under the daemon.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local CALENDAR = "metrics.engine.calendar"

--- Runs a body with package entries replaced, and puts them back.
--- @param modules table Name to module, or false for a require that fails.
--- @param body function
local function with_modules(modules, body)
	local loaded, preload = {}, {}
	for name, module in pairs(modules) do
		loaded[name], preload[name] = package.loaded[name], package.preload[name]
		package.loaded[name] = nil
		package.preload[name] = function()
			if module == false then error("absent: " .. name) end
			return module
		end
	end
	local ok, reason = xpcall(body, debug.traceback)
	for name in pairs(modules) do
		package.loaded[name], package.preload[name] = loaded[name], preload[name]
	end
	if not ok then error(reason, 0) end
end

--- Counts the warnings a body logs.
local function warnings(body)
	local Logger = require("core.logger.engine.shim")
	local saved, count = Logger.warn, 0
	Logger.warn = function() count = count + 1 end
	local ok, reason = xpcall(body, debug.traceback)
	Logger.warn = saved
	if not ok then error(reason, 0) end
	return count
end

--- A foreign function interface whose clock answers what the case says.
local function fake_ffi(clock)
	return {
		cdef = clock.cdef or function() end,
		new = clock.new or function() return { [0] = { tv_sec = 0, tv_nsec = 0 } } end,
		C = { clock_gettime = function(_, out)
			out[0].tv_sec, out[0].tv_nsec = clock.seconds, clock.nanoseconds
			return clock.status or 0
		end },
	}
end

--- Epoch milliseconds of a local date and time.
local function at(day, hour, min)
	return os.time({ year = 2026, month = 10, day = day, hour = hour, min = min or 0, sec = 0 }) * 1000
end

--- A capture observation at a wall instant, with its own monotonic reading.
local function observed(wall_ms, mono_ms)
	return { wall_ms = wall_ms, mono_ms = mono_ms, date = os.date("%Y-%m-%d", math.floor(wall_ms / 1000)) }
end

--- The cuts the calendar reports between two observations.
local function cuts(Calendar, previous, current)
	local found = {}
	Calendar.boundaries(previous, current, function(mono, from, to, wall)
		found[#found + 1] = { mono, from, to, wall }
	end)
	return found
end

helpers.describe("metrics calendar: the wall clock", function()
	helpers.it("reads the native clock to the millisecond and warns of nothing", function()
		with_modules({ luv = { gettimeofday = function() return 10, 500000 end } }, function()
			local Calendar = helpers.fresh_module(CALENDAR)
			local answer
			helpers.assert_eq(warnings(function() answer = Calendar.wall_ms() end), 0)
			helpers.assert_eq(answer, 10500)
		end)
	end)

	helpers.it("files the coarse clock warning under the calendar's own tag", function()
		World.with({ luv = {} }, { CALENDAR }, function(lines)
			require(CALENDAR).wall_ms()
			helpers.assert_contains(World.said(lines, "warn"), "one-second resolution")
			World.assert_tag(lines, CALENDAR)
		end)
	end)

	helpers.it("dates one observation by the local day and stamps it in universal time", function()
		local seconds = os.time({ year = 2026, month = 10, day = 15, hour = 23, min = 59, sec = 30 })
		with_modules({ luv = { gettimeofday = function() return seconds, 250000 end,
			hrtime = function() return 5000000000 end } }, function()
			local seen = helpers.fresh_module(CALENDAR).capture()
			helpers.assert_eq(seen.wall_ms, seconds * 1000 + 250)
			helpers.assert_eq(seen.date, "2026-10-15")
			helpers.assert_eq(seen.ts, os.date("!%Y-%m-%d %H:%M:%S", seconds))
			helpers.assert_eq(#seen.ts, 19)
			helpers.assert_nil(seen.boot_ms, "the suspension clock is read only when asked")
		end)
	end)

	helpers.it("refuses a native clock that answers something else than numbers", function()
		for _, answer in ipairs({ { "10", 0 }, { 10, "0" } }) do
			with_modules({ luv = { gettimeofday = function() return answer[1], answer[2] end } }, function()
				local Calendar = helpers.fresh_module(CALENDAR)
				helpers.assert_eq(pcall(Calendar.wall_ms), false)
			end)
		end
	end)

	for label, uv in pairs({ ["no luv"] = false, ["a luv without gettimeofday"] = {} }) do
		helpers.it("falls back to whole seconds and says so once with " .. label, function()
			with_modules({ luv = uv }, function()
				local Calendar = helpers.fresh_module(CALENDAR)
				local first, second
				local before = os.time()
				local count = warnings(function() first, second = Calendar.wall_ms(), Calendar.wall_ms() end)
				local after = os.time()
				helpers.assert_eq(count, 1, "the coarse clock is announced once")
				for _, answer in ipairs({ first or false, second or false }) do
					helpers.assert_eq(type(answer), "number")
					helpers.assert_eq(answer % 1000, 0)
					helpers.assert_true(answer >= before * 1000 and answer <= after * 1000)
				end
			end)
		end)
	end
end)

helpers.describe("metrics calendar: the clock that counts suspension", function()
	local function boot(ffi)
		local answer, called
		with_modules({ ffi = ffi }, function()
			local Calendar = helpers.fresh_module(CALENDAR)
			called, answer = pcall(Calendar.boot_ms)
		end)
		helpers.assert_eq(called, true, "a missing clock never raises")
		return answer
	end

	helpers.it("answers seconds and whole milliseconds together", function()
		helpers.assert_eq(boot(fake_ffi({ seconds = 2, nanoseconds = 1000000 })), 2001)
		helpers.assert_eq(boot(fake_ffi({ seconds = 3, nanoseconds = 999999999 })), 3999)
	end)

	helpers.it("answers nothing without the interface, its declaration or its buffer", function()
		helpers.assert_nil(boot(false))
		helpers.assert_nil(boot(fake_ffi({ seconds = 1, nanoseconds = 0,
			cdef = function() error("refused declaration") end })))
		helpers.assert_nil(boot(fake_ffi({ seconds = 1, nanoseconds = 0,
			new = function() error("out of memory") end })))
	end)

	helpers.it("never hands the system call a buffer it could not prepare", function()
		for _, refused in ipairs({ "cdef", "new" }) do
			local asked = 0
			local interface = fake_ffi({ seconds = 1, nanoseconds = 0, [refused] = function() error("refused") end })
			interface.C.clock_gettime = function() asked = asked + 1; return 0 end
			helpers.assert_nil(boot(interface), refused)
			helpers.assert_eq(asked, 0, refused)
		end
	end)

	helpers.it("still dates the figures when the interface is refused without a reason", function()
		local loaded, preload = package.loaded.ffi, package.preload.ffi
		package.loaded.ffi, package.preload.ffi = nil, function() error() end
		local ok, seen = pcall(function() return helpers.fresh_module(CALENDAR).capture(true) end)
		package.loaded.ffi, package.preload.ffi = loaded, preload
		assert(ok, tostring(seen))
		helpers.assert_nil(seen.boot_ms)
		helpers.assert_eq(seen.date, os.date("%Y-%m-%d", math.floor(seen.wall_ms / 1000)))
	end)

	helpers.it("answers nothing when the system call refuses", function()
		helpers.assert_nil(boot(fake_ffi({ seconds = 1, nanoseconds = 0, status = -1 })))
	end)
end)

helpers.describe("metrics calendar: where a day is cut", function()
	local Calendar = helpers.fresh_module(CALENDAR)

	helpers.it("cuts at a midnight the observation falls exactly on", function()
		local midnight = at(16, 0)
		local found = cuts(Calendar, observed(midnight - 2000, 5000), observed(midnight, 7000))
		helpers.assert_eq(found, { { 7000, "2026-10-15", "2026-10-16", midnight } })
	end)

	helpers.it("places every midnight of a long gap on the monotonic clock", function()
		local found = cuts(Calendar, observed(at(15, 23), 0), observed(at(17, 1), 93600000))
		helpers.assert_eq(found, {
			{ 3600000, "2026-10-15", "2026-10-16", at(16, 0) },
			{ 90000000, "2026-10-16", "2026-10-17", at(17, 0) },
		})
	end)

	helpers.it("cuts nothing when the clock is set back within the same day", function()
		helpers.assert_eq(cuts(Calendar, observed(at(15, 12), 0), observed(at(15, 11), 1000)), {})
	end)

	helpers.it("closes at the new observation when the clock is set back a day", function()
		local back = at(14, 12)
		helpers.assert_eq(cuts(Calendar, observed(at(15, 12), 0), observed(back, 1000)),
			{ { 1000, "2026-10-15", "2026-10-14", back } })
	end)

	helpers.it("refuses observations whose date no midnight leads to", function()
		local current = observed(at(15, 13), 1000)
		current.date = "2026-10-20"
		helpers.assert_eq(pcall(cuts, Calendar, observed(at(15, 12), 0), current), false)
	end)

	helpers.it("refuses a day store without an application constructor", function()
		helpers.assert_eq(pcall(Calendar.new, nil), false)
	end)
end)
