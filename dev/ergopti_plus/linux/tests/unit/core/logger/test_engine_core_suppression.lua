--- tests/unit/core/logger/test_engine_core_suppression.lua

--- ==============================================================================
--- MODULE: Logger Core Suppression Layers (Linux)
--- DESCRIPTION:
--- Pins the boundaries of the shared logger's consecutive dedup (spec § 4.1),
--- its repeat collapser (spec § 4.2) and the evidence records that skip both
--- (spec § 4.3): windows of 5 s and 600 s, a capacity of 64 streaks, and the
--- exact summary lines.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORE_PATH = helpers.driver_root() .. "/../_shared/core/logger/engine/init.lua"
local ARROW = "\u{2191}"

--- A fresh core whose clock and calendar stamp the test drives.
local function fresh(armed)
	local core = dofile(CORE_PATH)
	local state = { now = 0, date = "2026-03-04", time = "05:06:07:000", lines = {}, variants = {} }
	core.clock_fn = function() return state.now end
	core.timestamp_fn = function() return state.date .. " " .. state.time end
	core.set_sink(function(line, variant)
		state.lines[#state.lines + 1] = line
		state.variants[#state.variants + 1] = variant
	end)
	if armed then core.enable_repeat_collapsing() end
	return core, state
end

--- The line at time `time` of the fixture date.
local function line(time, label, module_name, body)
	return "2026-03-04 " .. time .. " [" .. label .. "] [" .. module_name .. "] " .. body
end

--- Repeat summaries delivered so far.
local function summaries(state)
	local found = {}
	for _, text in ipairs(state.lines) do
		if text:find("repeated", 1, true) then found[#found + 1] = text:match("\"(.-)\" repeated") end
	end
	return found
end

--- Logs one template twice, with another line between, so a streak holds a count.
local function streak(core, template)
	core.info("m", template)
	core.info("m", "between " .. template)
	core.info("m", template)
end





-- ====================================
-- ====================================
-- ======= 1/ Consecutive Dedup =======
-- ====================================
-- ====================================

helpers.describe("logger core: a new session", function()
	helpers.it("has lost no line before it has a sink", function()
		helpers.assert_eq({ dofile(CORE_PATH).sink_refusals() }, { 0 })
	end)

	helpers.it("closes a streak when any part of the date changes, a corrected clock included", function()
		for _, date in ipairs({ "1026-03-04", "2027-03-04", "2026-04-04", "2026-03-05" }) do
			local core, state = fresh(true)
			streak(core, "a")
			state.date = date
			core.info("m", "next")
			helpers.assert_eq(summaries(state), { "a" }, date)
		end
	end)
end)

helpers.describe("logger core: consecutive dedup", function()
	helpers.it("swallows an identical line for under five seconds, whatever the stamp", function()
		local core, state = fresh()
		helpers.assert_true(core.info("m", "a") ~= nil)
		state.now, state.time = 4.999, "05:06:11:999"
		helpers.assert_eq(core.info("m", "a"), nil)
		helpers.assert_eq(core.dedup_suppressed_count(), 1)
		helpers.assert_eq(core.volume().suppressed, 1)
		state.now = 5
		helpers.assert_true(core.info("m", "a") ~= nil, "the window is over at exactly five seconds")
		helpers.assert_eq(state.lines, {
			line("05:06:07:000", "INFO", "m", "a"),
			"2026-03-04 05:06:11:999 [INFO] [logger] " .. ARROW .. " 1 identical line suppressed",
			line("05:06:11:999", "INFO", "m", "a"),
		})
		helpers.assert_eq(core.dedup_suppressed_count(), 0)
		state.now = 9
		helpers.assert_eq(core.info("m", "a"), nil, "the window restarts with the line it let through")
	end)

	helpers.it("closes a streak with a plural summary at the swallowed variant", function()
		local core, state = fresh()
		core.error("m", "boom"); core.error("m", "boom"); core.error("m", "boom")
		core.info("m", "next")
		helpers.assert_eq(state.lines[2],
			"2026-03-04 05:06:07:000 [ERROR] [logger] " .. ARROW .. " 2 identical lines suppressed")
		helpers.assert_eq(state.variants, { "error", "error", "info" })
		core.info("m", "last")
		helpers.assert_eq(#state.lines, 4, "a closed streak is summarised once")
	end)

	helpers.it("labels a swallowed warning streak WARNING", function()
		local core, state = fresh()
		core.warn("m", "w"); core.warn("m", "w")
		core.info("m", "next")
		helpers.assert_eq(state.lines[2],
			"2026-03-04 05:06:07:000 [WARNING] [logger] " .. ARROW .. " 1 identical line suppressed")
	end)

	helpers.it("tells lines apart by label, module and body", function()
		local core, state = fresh()
		core.info("m", "a"); core.success("m", "a"); core.success("n", "a"); core.success("n", "b")
		helpers.assert_eq(state.lines, {
			line("05:06:07:000", "INFO", "m", "a"), line("05:06:07:000", "SUCCESS", "m", "a"),
			line("05:06:07:000", "SUCCESS", "n", "a"), line("05:06:07:000", "SUCCESS", "n", "b"),
		})
	end)

	helpers.it("forgets the streak on reset without a summary", function()
		local core, state = fresh()
		core.info("m", "a"); core.info("m", "a")
		core.reset_dedup()
		helpers.assert_eq(core.dedup_suppressed_count(), 0)
		helpers.assert_true(core.info("m", "a") ~= nil)
		helpers.assert_eq(#state.lines, 2)
	end)

	helpers.it("never withholds an evidence record, which ends the open streak", function()
		local core, state = fresh(true)
		core.info("m", "a"); core.info("m", "a")
		helpers.assert_eq(core.evidence("m", "a"), line("05:06:07:000", "INFO", "m", "a"))
		helpers.assert_eq(core.evidence("m", "a"), line("05:06:07:000", "INFO", "m", "a"))
		core.evidence("m", "n=%d", 1)
		core.info("m", "x")
		core.evidence("m", "n=%d", 2)
		helpers.assert_eq(state.lines[2],
			"2026-03-04 05:06:07:000 [INFO] [logger] " .. ARROW .. " 1 identical line suppressed")
		helpers.assert_eq(#state.lines, 7)
		helpers.assert_eq({ core.volume().suppressed, core.volume().collapsed }, { 1, 0 })
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Repeat Collapsing =======
-- ====================================
-- ====================================

helpers.describe("logger core: repeat arming", function()
	helpers.it("is disarmed until armed, arms once and can be disarmed", function()
		local core, state = fresh()
		helpers.assert_true(not core.repeat_collapsing_enabled())
		streak(core, "a")
		helpers.assert_eq(#state.lines, 3, "disarmed: nothing is collapsed")
		core.enable_repeat_collapsing()
		helpers.assert_true(core.repeat_collapsing_enabled())
		local ok, err = pcall(function() core.enable_repeat_collapsing() end)
		helpers.assert_true(not ok)
		helpers.assert_true(err:find("test_engine_core_suppression.lua", 1, true) ~= nil, err)
		helpers.assert_true(err:find("logger: repeat collapsing is already enabled", 1, true) ~= nil, err)
		streak(core, "b")
		helpers.assert_eq(core.volume().collapsed, 1)
		core.disable_repeat_collapsing()
		helpers.assert_true(not core.repeat_collapsing_enabled())
		core.flush_repeats(true)
		helpers.assert_eq(summaries(state), {}, "disarming forgets the streaks")
	end)
end)

helpers.describe("logger core: repeat keys and summaries", function()
	helpers.it("keys debug and info on the template and names the last body", function()
		for _, variant in ipairs({ "debug", "info" }) do
			local core, state = fresh(true)
			core[variant]("m", "n=%d", 1)
			core.success("m", "x")
			state.time = "05:06:08:000"
			helpers.assert_eq(core[variant]("m", "n=%d", 2), nil, variant)
			core.success("m", "y")
			state.time = "05:06:09:000"
			helpers.assert_eq(core[variant]("m", "n=%d", 3), nil, variant)
			state.time = "05:06:10:000"
			core.flush_repeats(true)
			helpers.assert_eq(state.lines[#state.lines], line("05:06:10:000", variant:upper(), "m",
				ARROW .. " \"n=%d\" repeated 2 more times between 05:06:08:000 and 05:06:09:000 (last: n=3).")
				:gsub("between 05", "between 2026-03-04 05"):gsub("and 05", "and 2026-03-04 05"))
			helpers.assert_eq(state.variants[#state.variants], variant)
		end
	end)

	helpers.it("keys warn and error on the body, one time, without a last body", function()
		for _, case in ipairs({ { "warn", "WARNING" }, { "error", "ERROR" } }) do
			local core, state = fresh(true)
			core[case[1]]("m", "n=%d", 1)
			helpers.assert_true(core[case[1]]("m", "n=%d", 2) ~= nil, "another body is news")
			core[case[1]]("m", "n=%d", 1)
			core.flush_repeats(true)
			helpers.assert_eq(state.lines[#state.lines], line("05:06:07:000", case[2], "m", ARROW
				.. " \"n=1\" repeated 1 more time between 2026-03-04 05:06:07:000 and 2026-03-04 05:06:07:000."))
			helpers.assert_eq(#state.lines, 3)
		end
	end)

	helpers.it("names no last body when a non-string message never changed", function()
		local core, state = fresh(true)
		core.info("m", 42); core.success("m", "x"); core.info("m", 42)
		core.flush_repeats(true)
		helpers.assert_eq(state.lines[#state.lines], line("05:06:07:000", "INFO", "m", ARROW
			.. " \"42\" repeated 1 more time between 2026-03-04 05:06:07:000 and 2026-03-04 05:06:07:000."))
	end)

end)

helpers.describe("logger core: what a streak is", function()
	helpers.it("never collapses a lifecycle half", function()
		local core, state = fresh(true)
		for _, variant in ipairs({ "trace", "done", "start", "success" }) do
			core[variant]("m", "s"); core.info("m", "between " .. variant)
			helpers.assert_true(core[variant]("m", "s") ~= nil, variant)
		end
		helpers.assert_eq(core.volume().collapsed, 0)
		helpers.assert_eq(#state.lines, 12)
	end)

	helpers.it("keeps variants and modules apart, without gluing module to template", function()
		local core = fresh(true)
		core.info("ab", "c")
		helpers.assert_true(core.info("a", "bc") ~= nil, "module and template are separate key parts")
		helpers.assert_true(core.info("z", "c") ~= nil, "another module")
		helpers.assert_true(core.debug("ab", "c") ~= nil, "another variant")
	end)

	helpers.it("closes an open dedup streak before a repeat summary", function()
		local core, state = fresh(true)
		streak(core, "a")
		core.warn("m", "w"); core.warn("m", "w")
		core.flush_repeats(true)
		helpers.assert_true(state.lines[#state.lines - 1]:find("1 identical line suppressed", 1, true) ~= nil,
			table.concat(state.lines, "\n"))
		helpers.assert_eq(summaries(state), { "a" })
	end)

	helpers.it("closes the dedup streak before a summary the tick finds due", function()
		local core, state = fresh(true)
		streak(core, "a")
		core.success("m", "s"); core.success("m", "s")
		state.now = 600
		core.flush_repeats(false)
		helpers.assert_true(state.lines[#state.lines - 1]:find("1 identical line suppressed", 1, true) ~= nil,
			table.concat(state.lines, "\n"))
		helpers.assert_eq(summaries(state), { "a" })
	end)

end)

helpers.describe("logger core: repeat summary order", function()
	helpers.it("summarises in the order the streaks were opened", function()
		local core, state = fresh(true)
		local names = { "a", "b", "c", "d", "e", "f", "g", "h" }
		for _, name in ipairs(names) do streak(core, name) end
		core.flush_repeats(true)
		helpers.assert_eq(summaries(state), names)
		core.flush_repeats(true)
		helpers.assert_eq(summaries(state), names, "a closed streak is gone")
	end)

	helpers.it("says nothing about a streak that never repeated", function()
		local core, state = fresh(true)
		core.info("m", "alone")
		core.flush_repeats(true)
		helpers.assert_eq(#state.lines, 1)
	end)
end)

helpers.describe("logger core: repeat window and day", function()
	helpers.it("closes each streak 600 s after it opened, on the tick", function()
		local core, state = fresh(true)
		streak(core, "a")
		state.now = 100; streak(core, "b")
		state.now = 200; streak(core, "c")
		state.now = 599.999; core.flush_repeats(false)
		helpers.assert_eq(summaries(state), {})
		state.now = 600; core.flush_repeats(false)
		helpers.assert_eq(summaries(state), { "a" })
		state.now = 700; core.flush_repeats(false)
		helpers.assert_eq(summaries(state), { "a", "b" })
		state.now = 800; core.flush_repeats(false)
		helpers.assert_eq(summaries(state), { "a", "b", "c" })
		state.now = 801
		helpers.assert_true(core.info("m", "a") ~= nil, "a closed template opens a new streak")
	end)

	helpers.it("finds the earliest start even when the clock stepped back", function()
		local core, state = fresh(true)
		state.now = 100; streak(core, "late")
		state.now = 50; streak(core, "early")
		state.now = 650; core.flush_repeats(false)
		helpers.assert_eq(summaries(state), { "early" })
	end)

	helpers.it("puts a due summary before the line that found it due", function()
		local core, state = fresh(true)
		streak(core, "a")
		state.now = 600
		helpers.assert_true(core.info("m", "a") ~= nil)
		helpers.assert_true(state.lines[#state.lines - 1]:find("\"a\" repeated 1 more time", 1, true) ~= nil)
		helpers.assert_eq(state.lines[#state.lines], line("05:06:07:000", "INFO", "m", "a"))
	end)

end)

helpers.describe("logger core: repeat day and terminal flush", function()
	helpers.it("closes every streak when the date changes, once", function()
		local core, state = fresh(true)
		streak(core, "a")
		state.date = "2026-03-05"
		core.flush_repeats(false)
		helpers.assert_eq(summaries(state), { "a" })
		streak(core, "b")
		helpers.assert_eq(summaries(state), { "a" }, "the new day keeps its own streaks")
		helpers.assert_eq(core.volume().collapsed, 2)
	end)

	helpers.it("ticks a lone streak closed", function()
		local core, state = fresh(true)
		core.info("m", "n=%d", 1); core.success("m", "x"); core.info("m", "n=%d", 2)
		state.now = 600
		core.flush_repeats(false)
		helpers.assert_eq(summaries(state), { "n=%d" })
	end)

	helpers.it("keeps the streak opened by the line that found the day changed", function()
		local core, state = fresh(true)
		streak(core, "a")
		state.date = "2026-03-05"
		core.info("m", "b")
		core.success("m", "x")
		helpers.assert_eq(core.info("m", "b"), nil, "b is still tracked")
		helpers.assert_eq(summaries(state), { "a" })
	end)

	helpers.it("leaves the open dedup streak to the terminal flush", function()
		local core, state = fresh(true)
		streak(core, "a")
		core.warn("m", "w"); core.warn("m", "w")
		core.flush_repeats(false)
		helpers.assert_eq(core.dedup_suppressed_count(), 1)
		local disarmed, other = fresh()
		disarmed.info("m", "d"); disarmed.info("m", "d")
		disarmed.flush_repeats(false)
		helpers.assert_eq(#other.lines, 1)
		disarmed.flush_repeats(true)
		helpers.assert_eq(#other.lines, 2, "the terminal flush closes dedup even when disarmed")
		helpers.assert_eq(#summaries(state), 0)
	end)

	helpers.it("frees the slots of the streaks it closes", function()
		local core, state = fresh(true)
		for i = 1, 64 do core.info("m", "old" .. i) end
		core.flush_repeats(true)
		streak(core, "kept")
		for i = 1, 62 do core.info("m", "new" .. i) end
		helpers.assert_eq(summaries(state), {}, "64 live streaks fit again after a close")
	end)
end)

helpers.describe("logger core: repeat capacity", function()
	helpers.it("tracks 64 streaks, then evicts the least recently used with its summary first", function()
		local core, state = fresh(true)
		-- 64 streaks, each counted once: s1 .. s64 (the filler between is s64 itself).
		for i = 1, 63 do core.info("m", "s" .. i) end
		core.info("m", "s64")
		state.now = 10
		for i = 1, 64 do core.info("m", "s" .. i) end
		helpers.assert_eq(summaries(state), {}, "64 streaks fit")
		-- s1 is touched again, so s2 is now the least recently used.
		core.info("m", "s1")
		core.info("m", "s65")
		helpers.assert_eq(summaries(state), { "s2" })
		helpers.assert_eq(state.lines[#state.lines], line("05:06:07:000", "INFO", "m", "s65"))
		helpers.assert_true(state.lines[#state.lines - 1]:find("\"s2\" repeated", 1, true) ~= nil)
		core.info("m", "s66")
		helpers.assert_eq(summaries(state), { "s2", "s3" })
	end)

	helpers.it("counts an evicted streak out of the capacity", function()
		local core, state = fresh(true)
		for i = 1, 70 do core.info("m", "old" .. i) end
		core.flush_repeats(true)
		streak(core, "kept")
		for i = 1, 62 do core.info("m", "new" .. i) end
		helpers.assert_eq(summaries(state), {}, "64 live streaks fit again")
	end)

	helpers.it("evicts a streak that never repeated without a summary", function()
		local core, state = fresh(true)
		for i = 1, 70 do core.info("m", "s" .. i) end
		helpers.assert_eq(#state.lines, 70)
		helpers.assert_true(core.info("m", "s1") ~= nil, "s1 was evicted")
		helpers.assert_eq(core.info("m", "s70"), nil, "s70 is still tracked")
	end)
end)
