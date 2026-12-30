--- tests/unit/core/logger/test_engine_core_lines.lua

--- ==============================================================================
--- MODULE: Logger Core Lines, Levels, Sink and Ring (Linux)
--- DESCRIPTION:
--- Pins the shared logger core's line format, the eight variants, the severity
--- threshold, the sink refusal report, the ERROR observer, the ring buffer and
--- the session and volume counters against expected values written out from
--- SPEC.md.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORE_PATH = helpers.driver_root() .. "/../_shared/core/logger/engine/init.lua"
local STAMP = "2026-03-04 05:06:07:000"

-- The eight variants: threshold and rendered label (spec §§ 3.2 and 4).
local VARIANTS = {
	{ "debug", 10, "DEBUG" }, { "trace", 10, "TRACE" }, { "done", 10, "DONE" },
	{ "info", 20, "INFO" }, { "start", 20, "START" }, { "success", 20, "SUCCESS" },
	{ "warn", 30, "WARNING" }, { "error", 40, "ERROR" },
}

--- A fresh core with a fixed timestamp, a driven clock and a capturing sink.
local function fresh()
	local core = dofile(CORE_PATH)
	local state = { now = 1000, lines = {}, variants = {} }
	core.clock_fn = function() return state.now end
	core.timestamp_fn = function() return STAMP end
	core.set_sink(function(line, variant)
		state.lines[#state.lines + 1] = line
		state.variants[#state.variants + 1] = variant
	end)
	return core, state
end

--- Asserts that fn raises with `text`, blamed on this file (the caller).
local function raises_at_caller(fn, text)
	local ok, err = pcall(fn)
	helpers.assert_true(not ok, "must raise")
	helpers.assert_true(tostring(err):find("test_engine_core_lines.lua", 1, true) ~= nil,
		"blamed on the caller: " .. tostring(err))
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "message: " .. tostring(err))
end





-- ========================================
-- ========================================
-- ======= 1/ Formatting and Levels =======
-- ========================================
-- ========================================

helpers.describe("logger core: variants and line format", function()
	helpers.it("renders, delivers and returns one line per variant", function()
		local core, state = fresh()
		for index, row in ipairs(VARIANTS) do
			local name, threshold, label = row[1], row[2], row[3]
			local line = core[name]("mod", "n=%d %s", index, "x")
			local expected = STAMP .. " [" .. label .. "] [mod] n=" .. index .. " x"
			helpers.assert_eq(line, expected, name)
			helpers.assert_eq(state.lines[index], expected, name .. " sink line")
			helpers.assert_eq(state.variants[index], name, name .. " sink variant")
			helpers.assert_eq(core.level_of(name), threshold, name .. " level")
			helpers.assert_eq(core.label_of(name), label, name .. " label")
		end
		helpers.assert_eq(core.level_of("nope"), nil)
		helpers.assert_eq(core.label_of("nope"), nil)
		helpers.assert_eq(core.LEVELS, { DEBUG = 10, INFO = 20, WARNING = 30, ERROR = 40 })
	end)

	helpers.it("keeps a lone template literal and stringifies module and message", function()
		local core = fresh()
		helpers.assert_eq(core.info("m", "100% done %d"), STAMP .. " [INFO] [m] 100% done %d")
		helpers.assert_eq(core.info(nil, 42), STAMP .. " [INFO] [nil] 42")
	end)

	helpers.it("keeps the line and names the failure when formatting fails", function()
		local core = fresh()
		local _, why = pcall(string.format, "a=%d", "z", 2)
		local line = core.info("m", "a=%d", "z", 2)
		helpers.assert_eq(line, STAMP .. " [INFO] [m] a=%d  [!! log format failed: " .. why
			.. " \u{2014} 2 arg(s) not substituted]")
	end)

	helpers.it("starts at DEBUG and drops only what is strictly below the threshold", function()
		local core, state = fresh()
		helpers.assert_eq(core.get_level(), 10)
		helpers.assert_true(core.debug("m", "d") ~= nil)
		core.set_level(30)
		helpers.assert_eq(core.get_level(), 30)
		helpers.assert_eq(core.info("m", "i"), nil)
		helpers.assert_true(core.warn("m", "w") ~= nil, "a line at the threshold is written")
		helpers.assert_true(core.error("m", "e") ~= nil)
		helpers.assert_eq(#state.lines, 3)
		helpers.assert_eq(core.volume().dropped, 1)
	end)

	helpers.it("accepts every level name in any case and refuses anything else", function()
		local core = fresh()
		for _, case in ipairs({ { "debug", 10 }, { "TRACE", 10 }, { "Done", 10 }, { "INFO", 20 },
			{ "start", 20 }, { "success", 20 }, { "warning", 30 }, { "WARNING", 30 }, { "warn", 30 },
			{ "error", 40 } }) do
			core.set_level(10)
			core.set_level(case[1])
			helpers.assert_eq(core.get_level(), case[2], case[1])
		end
		core.set_level(30)
		raises_at_caller(function() core.set_level("verbose") end, "logger: unknown log level \"verbose\"")
		raises_at_caller(function() core.set_level(nil) end, "logger: unknown log level \"nil\"")
		raises_at_caller(function() core.set_level(true) end, "unknown log level")
		helpers.assert_eq(core.get_level(), 30, "a refused value changes nothing")
	end)

	helpers.it("stamps with the local calendar time, seconds resolution", function()
		local core = dofile(CORE_PATH)
		helpers.assert_true(core.timestamp_fn == core.default_timestamp)
		helpers.assert_true(core.clock_fn == core.default_clock)
		local real_time = os.time
		local moment = real_time({ year = 2026, month = 1, day = 2, hour = 3, min = 4, sec = 5 })
		os.time = function(t) if t then return real_time(t) end return moment end
		local ok, stamp, clock = pcall(function() return core.default_timestamp(), core.default_clock() end)
		os.time = real_time
		helpers.assert_true(ok, tostring(stamp))
		helpers.assert_eq(stamp, "2026-01-02 03:04:05:000")
		helpers.assert_eq(clock, moment)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Sink and Observer =======
-- ====================================
-- ====================================

--- A core whose sink raises while `state.broken` is true.
local function flaky()
	local core, state = fresh()
	state.broken = false
	core.set_sink(function(line, variant)
		if state.broken then error("disk full", 0) end
		state.lines[#state.lines + 1] = line
		state.variants[#state.variants + 1] = variant
	end)
	return core, state
end

helpers.describe("logger core: sink refusals", function()
	helpers.it("survives a raising sink and counts the lost lines", function()
		local core, state = flaky()
		state.broken = true
		helpers.assert_true(core.info("m", "one") ~= nil)
		local count, last = core.sink_refusals()
		helpers.assert_eq({ count, last }, { 1, "disk full" })
		core.info("m", "two")
		helpers.assert_eq((core.sink_refusals()), 2)
		helpers.assert_eq(core.ring_buffer_size(), 2)
	end)

	helpers.it("reports them once, after the next accepted line, with that line's stamp", function()
		local core, state = flaky()
		local ticks = 0
		core.timestamp_fn = function()
			ticks = ticks + 1
			return string.format("2026-03-04 05:06:%02d:000", ticks)
		end
		state.broken = true
		core.info("m", "one")
		core.info("m", "two")
		state.broken = false
		core.info("m", "three")
		helpers.assert_eq(state.lines, {
			"2026-03-04 05:06:03:000 [INFO] [m] three",
			"2026-03-04 05:06:03:000 [WARNING] [logger] 2 lines were refused by the log sink before this one (last refusal: disk full).",
		})
		helpers.assert_eq(state.variants, { "info", "warn" })
		helpers.assert_eq(core.ring_buffer_snapshot()[4], state.lines[2])
		helpers.assert_eq(core.volume().warn, 1)
		helpers.assert_eq({ core.sink_refusals() }, { 0 })
		core.info("m", "four")
		helpers.assert_eq(#state.lines, 3, "nothing left to report")
		state.broken = true
		core.info("m", "five")
		state.broken = false
		core.info("m", "six")
		helpers.assert_true(state.lines[5]:find("] 1 line was refused", 1, true) ~= nil,
			"a second outage is reported too: " .. tostring(state.lines[5]))
	end)

end)

helpers.describe("logger core: sink report edges", function()
	helpers.it("falls back to the clock stamp for a line that carries none", function()
		local core, state = flaky()
		core.timestamp_fn = function() return "T" end
		state.broken = true
		core.info("m", "one")
		state.broken = false
		core.info("m", "two")
		helpers.assert_eq(state.lines[2],
			"T [WARNING] [logger] 1 line was refused by the log sink before this one (last refusal: disk full).")
	end)

	helpers.it("keeps the count when the report itself is refused", function()
		local core, state = fresh()
		local mode = "refuse"
		core.set_sink(function(line)
			if mode == "refuse" then error("first", 0) end
			if mode == "refuse_report" and line:find("[logger]", 1, true) then error("report", 0) end
			state.lines[#state.lines + 1] = line
		end)
		core.info("m", "one")
		mode = "refuse_report"
		core.info("m", "two")
		helpers.assert_eq((core.sink_refusals()), 1)
		mode = "accept"
		core.info("m", "three")
		helpers.assert_true(state.lines[#state.lines]:find("] 1 line was refused", 1, true) ~= nil)
		helpers.assert_eq((core.sink_refusals()), 0)
	end)

	helpers.it("starts a new sink clean and ignores a sink that is no function", function()
		local core, state = flaky()
		state.broken = true
		core.info("m", "one")
		local kept = {}
		core.set_sink(function(line) kept[#kept + 1] = line end)
		helpers.assert_eq({ core.sink_refusals() }, { 0 })
		core.info("m", "two")
		helpers.assert_eq(#kept, 1)
		core.set_sink("not a function")
		core.info("m", "three")
		helpers.assert_eq({ core.sink_refusals() }, { 0 })
		core.set_sink(nil)
		helpers.assert_true(core.info("m", "four") ~= nil)
		helpers.assert_eq(#kept, 1)
		helpers.assert_eq(core.ring_buffer_size(), 4)
	end)
end)

helpers.describe("logger core: ERROR observer", function()
	helpers.it("observes only ERROR lines, after the sink, with the unformatted template", function()
		local core, state = fresh()
		local seen = {}
		core.set_error_observer(function(module_name, template, body)
			seen[#seen + 1] = { module_name, template, body, #state.lines }
		end)
		core.warn("m", "w")
		core.info("m", "i")
		core.error(7, "code %d", 9)
		helpers.assert_eq(seen, { { "7", "code %d", "code 9", 3 } })
		core.error(7, "code %d", 9)
		helpers.assert_eq(#seen, 1, "a suppressed line is not observed")
		core.set_error_observer(nil)
		core.error("m", "other")
		core.set_error_observer("nope")
		helpers.assert_true(core.error("m", "third") ~= nil)
		helpers.assert_eq(#seen, 1)
	end)

	helpers.it("installs functions only, and hands a non-string message over as text", function()
		local core = fresh()
		local seen = {}
		core.set_error_observer(setmetatable({}, { __call = function() seen[#seen + 1] = "callable table" end }))
		core.error("m", "e")
		helpers.assert_eq(seen, {})
		core.set_error_observer(function(_, template, body) seen = { template, body } end)
		core.error("m", 42)
		helpers.assert_eq(seen, { "42", "42" })
	end)

	helpers.it("completes the call when the observer raises", function()
		local core = fresh()
		core.set_error_observer(function() error("observer broke") end)
		helpers.assert_eq(core.error("m", "e"), STAMP .. " [ERROR] [m] e")
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Ring and Counters =======
-- ====================================
-- ====================================

helpers.describe("logger core: ring buffer", function()
	--- Writes lines first..last and returns the snapshot bodies.
	local function write(core, first, last)
		for i = first, last do core.info("m", "l%d", i) end
		local bodies = {}
		for index, line in ipairs(core.ring_buffer_snapshot()) do bodies[index] = line:match("l(%d+)$") end
		return bodies
	end

	helpers.it("returns the lines oldest first and keeps the last 200", function()
		for _, total in ipairs({ 1, 3, 200, 250, 401 }) do
			local core = fresh()
			helpers.assert_eq(core.ring_buffer_snapshot(), {})
			local bodies = write(core, 1, total)
			local kept = math.min(total, 200)
			helpers.assert_eq(#bodies, kept, "size for " .. total)
			helpers.assert_eq(core.ring_buffer_size(), kept)
			for index = 1, kept do
				helpers.assert_eq(bodies[index], tostring(total - kept + index), total .. " #" .. index)
			end
		end
	end)

	helpers.it("starts over after a clear", function()
		local core = fresh()
		write(core, 1, 3)
		core.ring_buffer_clear()
		helpers.assert_eq(core.ring_buffer_size(), 0)
		helpers.assert_eq(core.ring_buffer_snapshot(), {})
		helpers.assert_eq(write(core, 4, 5), { "4", "5" })
	end)
end)

helpers.describe("logger core: session and volume counters", function()
	helpers.it("counts warnings and errors, keeps the last error and returns copies", function()
		local core = fresh()
		helpers.assert_eq(core.session_issues(), { warn_count = 0, err_count = 0 })
		core.debug("m", "d"); core.trace("m", "t"); core.done("m", "o")
		core.info("m", "i"); core.start("m", "s"); core.success("m", "u")
		core.warn("m", "w1"); core.warn("m", "w2"); core.warn("m", "w3")
		core.error("m", "e1"); core.error("m", "e2")
		local issues = core.session_issues()
		helpers.assert_eq(issues, { warn_count = 3, err_count = 2, last_error = STAMP .. " [ERROR] [m] e2" })
		issues.warn_count = 99
		helpers.assert_eq(core.session_issues().warn_count, 3)
		core.reset_session_issues()
		helpers.assert_eq(core.session_issues(), { warn_count = 0, err_count = 0 })
	end)

	helpers.it("counts each line under its level, and a driver-side refusal as dropped", function()
		local core = fresh()
		for _, row in ipairs(VARIANTS) do core[row[1]]("m", row[1]) end
		core.note_dropped()
		core.note_dropped()
		local volume = core.volume()
		helpers.assert_eq({ volume.debug, volume.info, volume.warn, volume.error, volume.dropped },
			{ 3, 3, 1, 1, 2 })
	end)

	helpers.it("has counted the line before the sink receives it", function()
		local core = fresh()
		local seen = {}
		core.set_sink(function() seen[#seen + 1] = core.session_issues() end)
		core.warn("m", "w")
		core.error("m", "e")
		helpers.assert_eq(seen[1].warn_count, 1)
		helpers.assert_eq(seen[2].err_count, 1)
		helpers.assert_true(seen[2].last_error ~= nil)
	end)

	helpers.it("reports each interval once and zeroes totals and marks on reset", function()
		local core = fresh()
		local zero = { debug = 0, info = 0, warn = 0, error = 0, dropped = 0, suppressed = 0, collapsed = 0 }
		helpers.assert_eq(core.volume(), zero)
		helpers.assert_eq(core.volume_interval(), zero)
		core.info("m", "a"); core.error("m", "b")
		local first = core.volume_interval()
		helpers.assert_eq({ first.info, first.error }, { 1, 1 })
		core.warn("m", "c")
		local second = core.volume_interval()
		helpers.assert_eq({ second.info, second.warn, second.error }, { 0, 1, 0 })
		local totals = core.volume()
		totals.info = 50
		helpers.assert_eq(core.volume().info, 1)
		core.reset_volume()
		helpers.assert_eq(core.volume(), zero)
		helpers.assert_eq(core.volume_interval(), zero)
	end)
end)
