--- tests/unit/core/logger/engine/keys/test_key_event_health_edges.lua

--- ==============================================================================
--- MODULE: key_event_health Bounds and Classification Tests
--- DESCRIPTION:
--- test_key_event_health.lua replays the field reports. This file pins what the
--- counters promise at and around each bound (late, long, stuck, asleep, too
--- many keys), the exact line each finding writes, and the class every lease
--- failure falls in: a report whose figures are off by one bound names the wrong
--- cause for a swallowed key.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = {
	"core.logger.engine.key_event_health", "core.logger.engine.logger",
	"core.events.timer_scheduler", "core.events.clock",
}
local MS = 1000000
-- Uptime of one hour: a wrong stamp scale then reads as an implausible age.
local ORIGIN_MS = 3600000

--- Loads the real module and the real event clock over injected clocks.
--- @param callback function Receives the fixture.
local function with_health(callback)
	helpers.with_fresh_modules(OWNERS, function()
		local previous_hs = rawget(_G, "hs")
		local fixture = { awake_ms = ORIGIN_MS, slept_ms = 0, lines = {} }
		local function log(level)
			return function(tag, fmt, ...)
				fixture.lines[#fixture.lines + 1] = { level = level, tag = tag, text = string.format(fmt, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = { info = log("info"), warn = log("warn") }
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function() return fixture.awake_ms * MS end,
			now = function()
				if fixture.wall_error then error("wall clock unavailable") end
				if fixture.wall_text then return fixture.wall_text end
				return (fixture.awake_ms + fixture.slept_ms) / 1000
			end,
		}
		_G.hs = { timer = { absoluteTime = function() return fixture.awake_ms * MS end } }
		local ok, err = xpcall(function()
			fixture.health = require("core.logger.engine.key_event_health")
			fixture.clock = require("core.events.clock")
			function fixture.down(key, options)
				options = options or {}
				fixture.health.observe("down", key, options.autorepeat, options.character ~= false,
					options.late, options.stamp)
			end
			function fixture.up(key, options)
				options = options or {}
				fixture.health.observe("up", key, false, true, options.late, options.stamp)
			end
			-- Lines without the session totals, which have their own case.
			function fixture.flushed()
				fixture.lines = {}
				fixture.health.flush()
				local out = {}
				for index, line in ipairs(fixture.lines) do
					out[index] = line.level .. ": " .. line.text:match("^(.-); session totals")
				end
				return out
			end
			callback(fixture)
		end, debug.traceback)
		_G.hs = previous_hs
		if not ok then error(err, 0) end
	end)
end

--- The complete counter table with some values replaced, so a case also proves
--- which counters did not move.
local function counts(changed)
	local expected = {
		downs = 0, ups = 0, repeats = 0, ups_without_down = 0, downs_without_up = 0, stuck = 0,
		long_holds = 0, long_holds_across_transition = 0, late_downs = 0, late_ups = 0,
		max_late_ms = 0, unclocked = 0, stale_passed = 0, held_across_sleep = 0,
		ups_after_sleep = 0, lease = {},
	}
	for name, value in pairs(changed or {}) do
		assert(expected[name] ~= nil, "unknown counter " .. name)
		expected[name] = value
	end
	return expected
end

local ORPHAN_UP = "warn: A key-up reached the keymap taps with no key-down before it: "
	.. "that key-down was lost or consumed upstream"
local LATE = "warn: Key events reached the keymap taps 250 ms or more late: the main thread held them"
local SLEPT = "info: Keys held when the Mac slept were released while the keymap taps could not see it"

helpers.describe("key_event_health counters", function()
	helpers.it("starts at zero with nothing to write", function()
		with_health(function(f)
			helpers.assert_eq(f.health.counts(), counts())
			helpers.assert_eq(f.flushed(), {})
			helpers.assert_eq(f.health.now_ms(), ORIGIN_MS)
			helpers.assert_eq({ f.health.LATE_CALLBACK_MS, f.health.LONG_HOLD_MS, f.health.STUCK_MS,
				f.health.MAX_HELD, f.health.SLEEP_CLOCK_DRIFT_MS }, { 250, 500, 3000, 32, 5000 })
		end)
	end)

	helpers.it("counts the two late phases from 250 ms on and keeps the largest delay", function()
		with_health(function(f)
			f.down("a", { late = 249 })
			f.up("a", { late = 249 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 1, ups = 1 }))
			helpers.assert_eq(f.flushed(), {})
			f.down("a", { late = 900 })
			f.up("a", { late = 250 })
			f.up("b", { late = 300 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 2, ups = 3, late_downs = 1, late_ups = 2,
				max_late_ms = 900, ups_without_down = 1 }))
			helpers.assert_eq(f.flushed(), { LATE .. " (3 times)", ORPHAN_UP })
		end)
	end)

	helpers.it("counts an event without a proven lateness as unclocked, never as late", function()
		with_health(function(f)
			f.down("a")
			f.up("a")
			f.up("a", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 1, ups = 2, unclocked = 2, ups_without_down = 1 }))
		end)
	end)

	helpers.it("ignores an event without a key and refuses an unknown phase", function()
		with_health(function(f)
			helpers.assert_eq(f.health.note("down", nil, false, true, 0), true)
			helpers.assert_eq(f.health.note("held", "a", false, true, 0), false)
			local ok, err = pcall(f.health.observe, "held", "a", false, true, 0)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "phase must be 'down' or 'up'")
			helpers.assert_eq(f.health.counts(), counts())
		end)
	end)
end)

helpers.describe("key_event_health held keys", function()
	helpers.it("counts the autorepeat of a key it never saw go down without holding it", function()
		with_health(function(f)
			f.down("a", { autorepeat = true, late = 0 })
			f.up("a", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ repeats = 1, ups = 1, ups_without_down = 1 }))
		end)
	end)

	helpers.it("names the class of a key pressed again without its key-up", function()
		for _, case in ipairs({ { true, "character key" }, { false, "non-character key" } }) do
			with_health(function(f)
				f.down("a", { character = case[1], late = 0 })
				f.down("a", { character = case[1], late = 0 })
				helpers.assert_eq(f.health.counts(), counts({ downs = 2, downs_without_up = 1 }))
				helpers.assert_eq(f.flushed(), { "warn: A " .. case[2] .. " was pressed again while its previous "
					.. "key-down had no key-up: that key-up was lost before the keymap taps" })
				-- One key is one held slot, however often it was pressed.
				f.up("a", { late = 0 })
				f.up("a", { late = 0 })
				helpers.assert_eq(f.health.counts().ups_without_down, 1)
			end)
		end
	end)

	helpers.it("holds 32 keys, ignores the next one and frees a slot on release", function()
		with_health(function(f)
			for key = 101, 105 do f.down(key, { late = 0 }) end
			f.health.reset()
			for key = 1, 33 do f.down(key, { late = 0 }) end
			f.up(33, { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 33, ups = 1, ups_without_down = 1 }))
			f.up(32, { late = 0 })
			helpers.assert_eq(f.health.counts().ups_without_down, 1, "the 32nd key was held")
			f.down(40, { late = 0 })
			f.down(41, { late = 0 })
			f.up(40, { late = 0 })
			helpers.assert_eq(f.health.counts().ups_without_down, 1, "the released slot holds a new key")
			f.up(41, { late = 0 })
			helpers.assert_eq(f.health.counts().ups_without_down, 2, "one release frees one slot only")
		end)
	end)
end)

helpers.describe("key_event_health stuck keys", function()
	-- Every kind of event sweeps, so a stuck key is found whatever is typed next.
	local sweeping_events = {
		{ "another key-down", function(f) f.down("z", { late = 0 }) end },
		{ "an autorepeat", function(f) f.down("z", { late = 0, autorepeat = true }) end },
		{ "an orphan key-up", function(f) f.up("z", { late = 0 }) end },
		{ "the key-up of another key", function(f) f.up("other", { late = 0 }) end,
			function(f) f.awake_ms = f.awake_ms + 2000; f.down("other", { late = 0 }); f.awake_ms = f.awake_ms - 2000 end },
		{ "a key-down past the held bound", function(f) f.down("z", { late = 0 }) end,
			function(f) for key = 1, 31 do f.down(key, { late = 0 }) end end, 32 },
	}
	for _, case in ipairs(sweeping_events) do
		helpers.it("reports a key silent for exactly 3 s on " .. case[1], function()
			with_health(function(f)
				f.down("a", { late = 0 })
				if case[3] then case[3](f) end
				f.awake_ms = ORIGIN_MS + 2999
				f.down("a", { late = 0, autorepeat = true })
				f.awake_ms = f.awake_ms + 3000
				case[2](f)
				helpers.assert_eq(f.health.counts().stuck, case[4] or 1)
				helpers.assert_contains(table.concat(f.flushed(), "\n"), "warn: A character key stayed down 6.0 s with no "
					.. "further event: its key-up was lost before the keymap taps")
			end)
		end)
	end

	helpers.it("measures a long silence in seconds", function()
		with_health(function(f)
			f.down("a", { late = 0 })
			f.awake_ms = ORIGIN_MS + 2000000
			f.down("b", { late = 0 })
			helpers.assert_contains(f.flushed()[1], "stayed down 2000.0 s")
		end)
	end)

	helpers.it("waits the whole 3 s, measured from the last event, and reports once", function()
		with_health(function(f)
			f.down("a", { late = 0, character = false })
			f.awake_ms = ORIGIN_MS + 1000
			f.down("a", { late = 0, autorepeat = true })
			f.awake_ms = ORIGIN_MS + 3999
			f.down("b", { late = 0 })
			helpers.assert_eq(f.health.counts().stuck, 0)
			f.awake_ms = ORIGIN_MS + 4000
			f.up("b", { late = 0 })
			f.awake_ms = ORIGIN_MS + 4200
			f.up("none", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 2, ups = 2, repeats = 1, stuck = 1,
				ups_without_down = 1 }))
			helpers.assert_eq(f.flushed(), { "warn: A non-character key stayed down 4.0 s with no further event: "
				.. "its key-up was lost before the keymap taps", ORPHAN_UP })
		end)
	end)
end)

helpers.describe("key_event_health long holds", function()
	local POPUP = "): long enough for the press-and-hold popup"

	helpers.it("logs a character key held 500 ms, not one held 499 ms or a non-character key", function()
		with_health(function(f)
			f.down("a", { late = 0 })
			f.awake_ms = ORIGIN_MS + 499
			f.up("a", { late = 0 })
			f.down("shift", { late = 0, character = false })
			f.awake_ms = ORIGIN_MS + 1499
			f.up("shift", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 2, ups = 2 }))
			f.down("a", { late = 0 })
			f.awake_ms = ORIGIN_MS + 1999
			f.up("a", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 3, ups = 3, long_holds = 1 }))
			helpers.assert_eq(f.flushed(), { "info: A character key stayed down 500 ms for macOS "
				.. "(0 autorepeat(s); its key-up reached the taps 0 ms late" .. POPUP })
		end)
	end)

	helpers.it("measures with the event stamps, and says when the key-up delay is unknown", function()
		with_health(function(f)
			-- A real event teaches the clock its scale: 1 ns per stamp unit here.
			local stamp = f.awake_ms * MS
			f.clock.lateness_ms({ timestamp = function() return stamp end })
			f.down("a", { late = 0, stamp = stamp })
			f.awake_ms = ORIGIN_MS + 100
			f.down("a", { late = 0, autorepeat = true })
			f.down("a", { late = 0, autorepeat = true })
			f.health.note_transition("a tap outage")
			f.up("a", { stamp = stamp + 700 * MS })
			helpers.assert_eq(f.health.counts(), counts({ downs = 1, ups = 1, repeats = 2, unclocked = 1,
				long_holds = 1, long_holds_across_transition = 1 }))
			helpers.assert_eq(f.flushed(), { "info: A character key stayed down 700 ms for macOS "
				.. "(2 autorepeat(s), across a tap outage; its key-up reached the taps at an unknown delay" .. POPUP })
		end)
	end)

	helpers.it("retains at most 32 distinct lines between two flushes", function()
		with_health(function(f)
			for index = 1, 33 do
				f.down("a", { late = 0 })
				f.awake_ms = f.awake_ms + 500 + index
				f.up("a", { late = 0 })
			end
			local lines = f.flushed()
			helpers.assert_eq(#lines, 32)
			helpers.assert_contains(lines[32], "stayed down 532 ms")
			helpers.assert_eq(f.flushed(), {}, "a flushed line is written once")
		end)
	end)
end)

helpers.describe("key_event_health sleep", function()
	helpers.it("retires held keys once the wall clock ran exactly 5 s further than the awake clock", function()
		with_health(function(f)
			f.down("a", { late = 0 })
			f.down("b", { late = 0 })
			f.slept_ms = 4875
			f.down("c", { late = 0 })
			helpers.assert_eq(f.health.counts().held_across_sleep, 0)
			f.slept_ms = 9875
			f.up("a", { late = 0 })
			f.awake_ms = ORIGIN_MS + 2999
			f.up("b", { late = 0 })
			f.awake_ms = ORIGIN_MS + 3000
			f.up("c", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 3, ups = 3, held_across_sleep = 3,
				ups_after_sleep = 2, ups_without_down = 1 }))
			helpers.assert_eq(f.flushed(), { SLEPT, ORPHAN_UP })
		end)
	end)

	helpers.it("frees every slot of the keys it retired", function()
		with_health(function(f)
			for key = 1, 32 do f.down(key, { late = 0 }) end
			f.slept_ms = 6000
			for key = 101, 132 do f.down(key, { late = 0 }) end
			for key = 101, 132 do f.up(key, { late = 0 }) end
			helpers.assert_eq(f.health.counts(), counts({ downs = 64, ups = 32, held_across_sleep = 32 }))
		end)
	end)

	helpers.it("does not count a key already reported stuck, nor a sleep with no key held", function()
		with_health(function(f)
			f.down("a", { late = 0 })
			f.awake_ms = ORIGIN_MS + 3000
			f.down("b", { late = 0 })
			f.up("b", { late = 0 })
			f.flushed()
			f.slept_ms = 60000
			f.down("c", { late = 0 })
			f.up("c", { late = 0 })
			f.slept_ms = 120000
			f.down("d", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 4, ups = 2, stuck = 1 }))
			helpers.assert_eq(f.flushed(), {})
		end)
	end)

	helpers.it("does not mistake two idle hours for a sleep", function()
		with_health(function(f)
			f.down("a", { late = 0 })
			f.up("a", { late = 0 })
			f.awake_ms = ORIGIN_MS + 7200000
			f.up("a", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ downs = 1, ups = 2, ups_without_down = 1 }))
		end)
	end)

	helpers.it("still records the event when the wall clock cannot be read", function()
		for _, broken in ipairs({ "wall_error", "wall_text" }) do
			with_health(function(f)
				f[broken] = "not a number"
				f.down("a", { late = 0 })
				f.up("a", { late = 0 })
				helpers.assert_eq(f.health.counts(), counts({ downs = 1, ups = 1 }))
			end)
		end
	end)
end)

helpers.describe("key_event_health reports", function()
	helpers.it("renders every session total, and lease kinds in a stable order", function()
		with_health(function(f)
			helpers.assert_eq(f.health.summary(), "session totals: 0 key-down(s), 0 key-up(s), 0 key-up(s) without "
				.. "key-down, 0 key-down(s) without key-up, 0 key(s) stuck over 3.0 s, 0 character key(s) held 500 ms "
				.. "or more (0 across a rule switch), 0 key-down(s) and 0 key-up(s) seen 250 ms or more late (max 0 ms), "
				.. "0 late key event(s) passed untouched, 0 key(s) held across a sleep (0 released after it), "
				.. "0 Karabiner lease failure(s)")
			f.health.note_lease_failure("PONG timed out")
			helpers.assert_eq(f.health.summary():match("%), ([^,]*lease failure.*)$"),
				"1 Karabiner lease failure(s) (pong=1)")
			f.health.note_lease_failure("heartbeat lost")
			f.health.note_lease_failure("PONG timed out")
			helpers.assert_eq(f.health.counts().lease, { pong = 2, heartbeat = 1 })
			helpers.assert_eq(f.health.summary():match("%), ([^,]*lease failure.*)$"),
				"3 Karabiner lease failure(s) (heartbeat=1, pong=2)")
			local copy = f.health.counts()
			copy.lease.pong, copy.downs = 9, 9
			helpers.assert_eq(f.health.counts(), counts({ lease = { pong = 2, heartbeat = 1 } }),
				"a caller owns its copy only")
		end)
	end)

	helpers.it("writes a lease failure at once and marks the keys held across it", function()
		with_health(function(f)
			f.down("a", { late = 0 })
			f.health.note_lease_failure("worker exited with 1")
			helpers.assert_eq(#f.lines, 1)
			helpers.assert_eq(f.lines[1].level, "warn")
			helpers.assert_eq(f.lines[1].tag, "key_event_health")
			helpers.assert_eq(f.lines[1].text, "A Karabiner lease failed (worker_exit); " .. f.health.summary() .. ".")
			f.awake_ms = ORIGIN_MS + 600
			f.up("a", { late = 12 })
			helpers.assert_eq(f.flushed(), { "info: A character key stayed down 600 ms for macOS (0 autorepeat(s), "
				.. "across a Karabiner lease fence; its key-up reached the taps 12 ms late): long enough for the "
				.. "press-and-hold popup" })
		end)
	end)

	helpers.it("classifies a lease failure by its first matching cause", function()
		with_health(function(f)
			for _, case in ipairs({
				{ "PONG timed out", "pong" }, { "no PONG", "pong" }, { "PONG after READY", "pong" },
				{ "READY timed out", "ready" }, { "READY before PAUSED", "ready" },
				{ "PAUSED refused", "mode" }, { "RESUMED refused", "mode" }, { "PAUSED after the worker exited", "mode" },
				{ "exited early", "worker_exit" }, { "exit 3", "worker_exit" }, { "exited without heartbeat", "worker_exit" },
				{ "heartbeat lost", "heartbeat" }, { "no exit3", "other" }, { nil, "other" }, { 17, "other" },
			}) do
				helpers.assert_eq(f.health.lease_kind(case[1]), case[2], tostring(case[1]))
			end
		end)
	end)
end)

helpers.describe("key_event_health late events and reset", function()
	helpers.it("lets a tap pass only an event proven late, and counts each one", function()
		with_health(function(f)
			local function event(age_ms)
				local stamp = math.floor((f.awake_ms - age_ms) * MS)
				return { timestamp = function() return stamp end }
			end
			helpers.assert_eq(f.health.passes_late_event(event(0)), false)
			helpers.assert_eq(f.health.passes_late_event(event(499)), false)
			helpers.assert_eq(f.health.passes_late_event(17), false, "an unreadable event is never judged late")
			helpers.assert_eq(f.health.counts(), counts())
			helpers.assert_eq(f.health.passes_late_event(event(500)), true)
			helpers.assert_eq(f.health.passes_late_event(event(900)), true)
			helpers.assert_eq(f.health.counts(), counts({ stale_passed = 2 }))
			helpers.assert_eq(f.flushed(), { "warn: Key events that waited behind the main thread passed untouched: "
				.. "no replay, no expansion (2 times)" })
		end)
	end)

	helpers.it("refuses a transition without a cause", function()
		with_health(function(f)
			for _, cause in ipairs({ "", 5, false }) do
				local ok, err = pcall(f.health.note_transition, cause)
				helpers.assert_eq(ok, false, tostring(cause))
				helpers.assert_contains(err, "cause must be non-empty")
			end
		end)
	end)

	helpers.it("forgets everything on reset, including queued lines and the last wake", function()
		with_health(function(f)
			f.down("a", { late = 900 })
			f.slept_ms = 6000
			f.down("b", { late = 0 })
			f.health.note_lease_failure("PONG")
			f.down("b", { late = 0 })
			f.health.reset()
			helpers.assert_eq(f.health.counts(), counts())
			helpers.assert_eq(f.flushed(), {})
			f.slept_ms = 12000
			f.up("b", { late = 0 })
			helpers.assert_eq(f.health.counts(), counts({ ups = 1, ups_without_down = 1 }),
				"neither the held key nor the clocks survive a reset")
		end)
	end)
end)

return true
