--- tests/unit/updater/engine/check/test_schedule_edges.lua

--- ==============================================================================
--- MODULE: Update Schedule Edges
--- DESCRIPTION:
--- A broken timing table is refused with its first problem, a saved interval
--- snaps to a preset, and the next check is due when the record says so.
--- ==============================================================================

local helpers = require("tests.helpers")
local Schedule = helpers.load_module("updater.engine.schedule")

local function timing(change)
	local value = { check_interval_presets = { { code = "a1", seconds = 1 }, { code = "h", seconds = 100 },
		{ code = "d", seconds = 400 }, { code = "never", seconds = 0 } },
		default_check_interval_sec = 100, boot_check_delay_sec = 0, jitter_percent = 100, jitter_max_sec = 0,
		failure_backoff_sec = { 1, 50 }, reevaluate_sec = 1, stale_success_sec = 1 }
	if change then change(value, value.check_interval_presets) end
	return value
end

local ORDER = "presets must be ordered from the shortest to the longest"
local BACKOFF = "failure_backoff_sec must list positive whole seconds"

helpers.describe("update timing table", function()
	helpers.it("(update-timing) accepts the limits of each value", function()
		helpers.assert_eq({ Schedule.validate_timing(timing()) }, { true })
		helpers.assert_eq({ Schedule.validate_timing(timing(function(t, p)
			t.check_interval_presets = { p[2], p[4] }
			t.jitter_percent = 0
		end)) }, { true })
	end)

	helpers.it("(update-timing) names the first problem", function()
		local cases = {
			{ function(t) t.check_interval_presets = 7 end, "check_interval_presets needs at least two presets" },
			{ function(t, p) t.check_interval_presets = { p[4] } end, "check_interval_presets needs at least two presets" },
			{ function(_, p) p[2] = 7 end, "preset 2 has no valid code" },
			{ function(_, p) p[2].code = 7 end, "preset 2 has no valid code" },
			{ function(_, p) p[2].code = "H 1" end, "preset 2 has no valid code" },
			{ function(_, p) p[2].code = "a1" end, "preset code a1 is declared twice" },
			{ function(_, p) p[2].seconds = 1.5 end, "preset h must be a whole number of seconds" },
			{ function(_, p) p[2].seconds = math.huge end, "preset h must be a whole number of seconds" },
			{ function(_, p) p[2].code = "never" end, "the never preset must be the last one" },
			{ function(_, p) p[4].code = "z" end, "the never preset must be the last one" },
			{ function(_, p) p[4].seconds = 5 end, "only the last preset may be 0 seconds" },
			{ function(_, p) p[2].seconds = 0 end, "only the last preset may be 0 seconds" },
			{ function(_, p) p[2].seconds = 1 end, ORDER },
			{ function(_, p) p[3].seconds = 99 end, ORDER },
			{ function(t) t.default_check_interval_sec = 101 end, "default_check_interval_sec must be one of the presets" },
			{ function(t) t.boot_check_delay_sec = -1 end, "boot_check_delay_sec must be a whole number of seconds" },
			{ function(t) t.jitter_percent = 101 end, "jitter_percent must be 0 to 100" },
			{ function(t) t.jitter_percent = "1" end, "jitter_percent must be 0 to 100" },
			{ function(t) t.jitter_max_sec = -1 end, "jitter_max_sec must be a whole number of seconds" },
			{ function(t) t.failure_backoff_sec = 7 end, BACKOFF },
			{ function(t) t.failure_backoff_sec = {} end, BACKOFF },
			{ function(t) t.failure_backoff_sec = { 1, 0 } end, BACKOFF },
			{ function(t) t.failure_backoff_sec = { 1.5 } end, BACKOFF },
			{ function(t) t.reevaluate_sec = 0 end, "reevaluate_sec must be positive" },
			{ function(t) t.reevaluate_sec = -1 end, "reevaluate_sec must be positive" },
			{ function(t) t.stale_success_sec = 0 end, "stale_success_sec must be positive" },
			{ function(t) t.stale_success_sec = "1" end, "stale_success_sec must be positive" },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq({ Schedule.validate_timing(timing(case[1])) }, { nil, case[2] }, "case " .. index)
		end
		helpers.assert_eq({ Schedule.validate_timing(7) }, { nil, "timing must be a table" })
	end)
end)

helpers.describe("saved check interval", function()
	helpers.it("(update-interval) has its preset only when one matches exactly", function()
		helpers.assert_eq(Schedule.preset_for(100, timing()), { code = "h", seconds = 100 })
		helpers.assert_eq(Schedule.preset_for(1, timing()), { code = "a1", seconds = 1 })
		helpers.assert_nil(Schedule.preset_for(99, timing()))
		helpers.assert_nil(Schedule.preset_for(101, timing()))
	end)

	helpers.it("(update-interval) snaps by ratio, a tie taking the longer preset", function()
		for _, case in ipairs({ { 0, { 0, "never", false } }, { 1, { 1, "a1", false } }, { 9, { 1, "a1", true } },
			{ 10, { 100, "h", true } }, { 199, { 100, "h", true } }, { 200, { 400, "d", true } },
			{ 400, { 400, "d", false } }, { 9000, { 400, "d", true } } }) do
			helpers.assert_eq({ Schedule.snap_interval(case[1], timing()) }, case[2], tostring(case[1]))
		end
		local longer = timing(function(_, p) p[1].seconds = 50 end)
		helpers.assert_eq({ Schedule.snap_interval(7, longer) }, { 50, "a1", true })
		local function call() Schedule.snap_interval(-1, timing()) end
		local ok, reason = pcall(call)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, ":" .. debug.getinfo(call, "S").linedefined .. ": an interval must be a whole")
	end)
end)

helpers.describe("stored check record", function()
	helpers.it("(update-record) a list is no record", function()
		helpers.assert_eq({ Schedule.sanitize_state({ 5 }) }, { {}, { "check_state" } })
		helpers.assert_eq({ Schedule.sanitize_state("x") }, { {}, { "check_state" } })
		helpers.assert_eq({ Schedule.sanitize_state(nil) }, { {}, {} })
		helpers.assert_eq({ Schedule.sanitize_state({ last_notified_tag = 7, seed = "" }) },
			{ {}, { "seed", "last_notified_tag" } })
		helpers.assert_eq({ Schedule.sanitize_state({ last_notified_tag = "v1" }) }, { { last_notified_tag = "v1" }, {} })
	end)
end)

helpers.describe("next automatic check", function()
	local function due(state, interval, change, now, started)
		return { Schedule.next_due({ now = now or 1000, started_at = started or 0, interval = interval, state = state,
			timing = timing(change) }) }
	end

	helpers.it("(update-due) follows the record", function()
		helpers.assert_eq(due({}, 0), { nil, "never" })
		helpers.assert_eq(due({}, "100"), { nil, "never" })
		helpers.assert_eq(due({}, 1), { 0, "first_check" })
		local spread = function(t) t.jitter_max_sec = 50 end
		helpers.assert_eq(due({ last_check_at = 1000 }, 100, spread), due({ last_check_at = 1000, seed = "" }, 100, spread))
		helpers.assert_eq(due({}, 100, function(t) t.boot_check_delay_sec = 5 end, 1000, 10), { 15, "first_check" })
		helpers.assert_eq(due({ last_check_at = 1001 }, 100), { 0, "clock_moved_back" })
		helpers.assert_eq(due({ last_check_at = 1000 }, 100), { 1100, "scheduled" })
		helpers.assert_eq(due({ last_check_at = 1000, failures = 0 }, 100), { 1100, "scheduled" })
		helpers.assert_eq(due({ last_check_at = 1000, failures = 1 }, 100), { 1001, "retry_after_failure" })
		helpers.assert_eq(due({ last_check_at = 1000, failures = 9 }, 100), { 1050, "retry_after_failure" })
		helpers.assert_eq(due({ last_check_at = 1000, failures = 2 }, 10), { 1010, "retry_after_failure" })
		helpers.assert_eq(due({ last_check_at = 900 }, 100, nil, 1000, 1000), { 1000, "scheduled" })
		helpers.assert_eq(due({ last_check_at = 899 }, 100, nil, 1000, 1000), { 1000, "catch_up" })
	end)

	helpers.it("(update-jitter) spreads installs within the span", function()
		local spread = timing(function(t) t.jitter_percent, t.jitter_max_sec = 1, 9 end)
		helpers.assert_eq(Schedule.jitter_seconds("seed", 0, 99, spread), 0)
		local seen = {}
		for index = 1, 40 do
			local jitter = Schedule.jitter_seconds("seed" .. index, 0, 100, spread)
			seen[jitter] = true
		end
		helpers.assert_eq(seen, { [0] = true, [1] = true })
		local record = { last_check_at = 1000, seed = "s" }
		local jittered = timing(function(t) t.jitter_max_sec = 50 end)
		local expected = 1100 + Schedule.jitter_seconds("s", 1000, 100, jittered)
		helpers.assert_eq({ Schedule.next_due({ now = 1000, started_at = 0, interval = 100, state = record,
			timing = jittered }) }, { expected, "scheduled" })
	end)

	helpers.it("(update-health) is stale only after a week and one interval without success", function()
		local function stale(state, now) return Schedule.check_health(state, now, 10, timing()).stale end
		helpers.assert_eq({ stale({ failures = 1, last_success_at = 100 }, 100), stale({ failures = 1, last_success_at = 100 }, 111),
			stale({ failures = 1, last_success_at = 100 }, 110), stale({ failures = 1, last_success_at = 100 }, 0),
			stale({ failures = 1 }, 0), stale({ last_success_at = 0 }, 1000) },
			{ false, true, false, false, true, false })
	end)
end)
