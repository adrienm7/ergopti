--- common/tests/lua/metrics/typing/phase_stats_core_contract.lua

--- ==============================================================================
--- MODULE: Phase Stats Core Contract
--- DESCRIPTION:
--- The phase figures are what a slow-keyboard report is read from: which phase
--- held the thread, how often and how long. These cases pin the figures, the
--- attribution of a held callback and the summary lines a flush writes.
--- ==============================================================================

local M = {}

local Core = require("metrics.engine.perf.phase_stats_core")

local MS = 1e6

--- One instance on a hand-moved clock, its records kept as written.
--- @param options table|nil Fields that replace the default ports.
local function fresh(options)
	local world = { now = 0, lines = {}, info = true, notes = {} }
	local ports = {
		now_ns = function() return world.now end,
		info_enabled = function() return world.info end,
		evidence = function(format, ...) world.lines[#world.lines + 1] = string.format(format, ...) end,
		memory_note = function(interval)
			world.notes[#world.notes + 1] = interval
			return world.note
		end,
	}
	for key, value in pairs(options or {}) do ports[key] = value end
	return Core.new(ports), world
end

--- Figures, counters and clock.
local function figure_cases(helpers)
	helpers.describe("metrics.engine.perf.phase_stats_core: the figures of a phase", function()
		helpers.it("keeps the count, total and longest of each phase apart", function()
			local stats = fresh()
			stats.add("key.walk", 3 * MS)
			stats.add("key.walk", 1 * MS)
			stats.add_ms("key.write", 0.5)
			helpers.assert_eq(stats.figures("key.walk"), { n = 2, total_ms = 4, max_ms = 3 })
			helpers.assert_eq(stats.figures("key.write"), { n = 1, total_ms = 0.5, max_ms = 0.5 })
			helpers.assert_nil(stats.figures("key.other"))
		end)

		helpers.it("counts an occurrence whose duration is unknown as nothing spent", function()
			local stats = fresh()
			stats.add_ms("process.curl", nil)
			stats.add_ms("process.curl", "slow")
			stats.add_ms("process.curl", "2")
			helpers.assert_eq(stats.figures("process.curl"), { n = 3, total_ms = 2, max_ms = 2 })
		end)

		helpers.it("measures from the driver's clock, or from the one a test sets", function()
			local stats, world = fresh()
			world.now = 5 * MS
			local started = stats.now()
			world.now = 12 * MS
			helpers.assert_eq(stats.stop("boot.stage", started), 7)
			stats.use_clock(function() return 40 * MS end)
			helpers.assert_eq(stats.now(), 40 * MS)
			stats.use_clock(nil)
			helpers.assert_eq(stats.now(), 12 * MS)
		end)

		helpers.it("adds up counters and forgets everything on reset", function()
			local stats = fresh()
			helpers.assert_eq(stats.counter("process.timeouts"), 0)
			stats.count("process.timeouts")
			stats.count("process.timeouts", 4)
			stats.add("key.walk", 5 * MS)
			helpers.assert_eq(stats.counter("process.timeouts"), 5)
			stats.reset()
			helpers.assert_eq(stats.counter("process.timeouts"), 0)
			helpers.assert_nil(stats.figures("key.walk"))
			helpers.assert_nil(stats.recent_since(0))
		end)

		helpers.it("refuses to start without every port", function()
			for _, name in ipairs({ "now_ns", "info_enabled", "evidence", "memory_note" }) do
				local ok, why = pcall(fresh, { [name] = 1 })
				helpers.assert_true(not ok and tostring(why):find("option " .. name .. " must be a function", 1, true) ~= nil,
					tostring(why))
			end
			local ok, why = pcall(Core.new, nil)
			helpers.assert_true(not ok and tostring(why):find("options must be a table", 1, true) ~= nil, tostring(why))
		end)
	end)
end

--- Which phases a held callback is blamed on.
local function attribution_cases(helpers)
	helpers.describe("metrics.engine.perf.phase_stats_core: what held a callback", function()
		helpers.it("names the phases of two milliseconds or more, longest first", function()
			local stats, world = fresh()
			world.now = 100 * MS
			stats.add("key.short", 2 * MS - 1)
			helpers.assert_nil(stats.recent_since(0))
			stats.add("key.edge", 2 * MS)
			stats.add("key.walk", 12.34 * MS)
			helpers.assert_eq(stats.recent_since(100 * MS), "key.walk=12.3 ms, key.edge=2.0 ms")
			helpers.assert_nil(stats.recent_since(100 * MS + 1), "both ended before the callback began")
		end)

		helpers.it("names five at most, and only among the last thirty-two", function()
			local stats = fresh()
			for index = 1, 7 do stats.add("menu.p" .. index, (20 - index) * MS) end
			helpers.assert_eq(stats.recent_since(0),
				"menu.p1=19.0 ms, menu.p2=18.0 ms, menu.p3=17.0 ms, menu.p4=16.0 ms, menu.p5=15.0 ms")
			stats.reset()
			stats.add("boot.slowest", 900 * MS)
			for _ = 1, 31 do stats.add("key.walk", 3 * MS) end
			helpers.assert_contains(stats.recent_since(0), "boot.slowest=900.0 ms", "the thirty-second is kept")
			stats.add("key.walk", 3 * MS)
			helpers.assert_eq(stats.recent_since(0),
				"key.walk=3.0 ms, key.walk=3.0 ms, key.walk=3.0 ms, key.walk=3.0 ms, key.walk=3.0 ms")
		end)
	end)
end

--- The summary a flush writes.
local function flush_cases(helpers)
	helpers.describe("metrics.engine.perf.phase_stats_core: the interval summary", function()
		helpers.it("writes one line per family, the busiest phase first, then the memory line", function()
			local stats, world = fresh()
			stats.add("menu.small", 1 * MS)
			stats.add("menu.big", 3 * MS)
			stats.add("menu.big", 4 * MS)
			stats.count("menu.zeta")
			stats.count("menu.alpha", 2)
			stats.count("boot.done")
			stats.add("loose", 1 * MS)
			helpers.assert_eq(stats.flush(60.9), 4)
			helpers.assert_eq(world.lines[1], "Phase summary [boot] over 60 s: #done=1.")
			helpers.assert_eq(world.lines[2], "Phase summary [menu] over 60 s: big n=2 mean=3.50 max=4.00 total=7.0 ms"
				.. " | small n=1 mean=1.00 max=1.00 total=1.0 ms | #alpha=2 | #zeta=1.")
			helpers.assert_true(world.lines[3]:find("Phase summary [misc] over 60 s: ", 1, true) == 1, world.lines[3])
			helpers.assert_true(world.lines[4]:match("^Memory snapshot: lua=%d+ KB%.$") ~= nil, world.lines[4])
			helpers.assert_eq(world.notes, { 60.9 })
			helpers.assert_nil(stats.figures("menu.big"), "the next interval starts empty")
		end)

		helpers.it("lists phases that took the same time by name", function()
			for count = 2, 8 do
				local stats, world = fresh()
				local wanted, names = {}, {}
				for index = 1, count do
					wanted[index] = "p" .. index * 7 % 9
					stats.add("menu." .. wanted[index], 1 * MS)
				end
				table.sort(wanted)
				stats.flush(60)
				for name in world.lines[1]:gmatch("(p%d) n=") do names[#names + 1] = name end
				helpers.assert_eq(names, wanted, count .. " phases")
			end
		end)

		helpers.it("lists the counters of a family by name, however many", function()
			local stats, world = fresh()
			local expected = {}
			for index = 1, 24 do
				expected[index] = string.format("#c%02d=1", index)
				stats.count(string.format("menu.c%02d", index * 7 % 25))
			end
			stats.flush(60)
			helpers.assert_eq(world.lines[1], "Phase summary [menu] over 60 s: " .. table.concat(expected, " | ") .. ".")
		end)

		helpers.it("adds the driver's note and states the default interval", function()
			local stats, world = fresh()
			world.note = "rss=12 MB"
			helpers.assert_eq(stats.DEFAULT_INTERVAL_SEC, Core.DEFAULT_FLUSH_SECONDS)
			stats.count("key.seen")
			helpers.assert_eq(stats.flush(), 2)
			helpers.assert_eq(world.lines[1], "Phase summary [key] over 300 s: #seen=1.")
			helpers.assert_true(world.lines[2]:match("^Memory snapshot: lua=%d+ KB%. rss=12 MB$") ~= nil, world.lines[2])
			helpers.assert_eq(world.notes, { 300 })
		end)

		helpers.it("lists the twenty-four busiest phases of a family", function()
			local stats, world = fresh()
			for index = 1, 26 do stats.add("menu.p" .. index, index * MS) end
			stats.flush(1)
			local _, listed = world.lines[1]:gsub(" n=1 ", "")
			helpers.assert_eq(listed, 24)
			helpers.assert_contains(world.lines[1], "p3 n=1")
			helpers.assert_true(world.lines[1]:find(" p2 n=1", 1, true) == nil, "the two quickest are left out")
		end)

		helpers.it("writes nothing when the level hides it, and still starts the next interval", function()
			local stats, world = fresh()
			world.info = false
			stats.add("key.walk", 3 * MS)
			helpers.assert_eq(stats.flush(300), 0)
			helpers.assert_eq(#world.lines, 0)
			helpers.assert_nil(stats.figures("key.walk"))
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	figure_cases(helpers)
	attribution_cases(helpers)
	flush_cases(helpers)
end

return M
