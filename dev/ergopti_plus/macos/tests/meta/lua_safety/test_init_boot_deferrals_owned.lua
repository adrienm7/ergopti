--- tests/meta/lua_safety/test_init_boot_deferrals_owned.lua

--- ==============================================================================
--- MODULE: Boot Deferrals Are Owned Timers
--- DESCRIPTION:
--- The input-source probe cleanup never logged a line in three builds (field
--- report 2026-12-20): init.lua scheduled it, the WebKit warm-up and the unused
--- configuration check with a raw hs.timer.doAfter whose handle nobody kept,
--- and Hammerspoon finalizes such a timer before it fires. Every boot deferral
--- goes through TimerScheduler.after, which holds the timer until it runs.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The boot entry point without its comments, so prose naming the API is not
--- counted. It is found by the deferral owner it defines, not by a file path.
--- @return string code
local function init_code()
	local source = helpers.read_driver_source("local function schedule_boot_deferral")
	helpers.assert_true(source ~= nil, "the boot entry point must define schedule_boot_deferral")
	source = source:gsub("%-%-%[(=*)%[.-%]%1%]", "")
	return (source:gsub("%-%-[^\n]*", ""))
end

helpers.describe("boot deferrals are owned (init-boot-deferrals-owned)", function()
	helpers.it("discards no hs.timer.doAfter handle in init.lua", function()
		local code = init_code()
		local raw, returned = 0, 0
		for prefix in code:gmatch("([^\n]-)hs%.timer%.doAfter%(") do
			raw = raw + 1
			-- A returned handle reaches an owner that keeps it.
			if prefix:match("return%s*$") then returned = returned + 1 end
		end
		helpers.assert_true(raw >= 1, "the scan must see init.lua's timer calls")
		helpers.assert_eq(raw - returned, 0, "a discarded hs.timer.doAfter handle is collected before it fires")
	end)

	helpers.it("schedules the probe cleanup and layout checks through the scheduler", function()
		local code = init_code()
		helpers.assert_true(code:find("TimerScheduler%.after%(") ~= nil, "boot deferrals use TimerScheduler.after")
		helpers.assert_true(code:find('schedule_boot_deferral%("keyboard layout checks", require%("core%.timing%.engine%.timings"%)%.sec%("ui", "pending_layout_activation_delay_ms"%)') ~= nil,
			"the probe cleanup runs from an owned deferral")
	end)

	helpers.it("compares the whole hotstring catalogue after the boot, never during it (hs-perf-boot-collisions)", function()
		local code = init_code()
		local _, calls = code:gsub("collision_report[^_]", "")
		helpers.assert_eq(calls, 1, "the report must have one caller")
		local deferral = code:find('schedule_boot_deferral("hotstring collision report"', 1, true)
		helpers.assert_true(deferral ~= nil, "the report must run from an owned deferral")
		helpers.assert_true(code:find("xpcall(keymap.collision_report, debug.traceback)", deferral, true) ~= nil,
			"a failure must reach the log with its traceback")
	end)
end)
