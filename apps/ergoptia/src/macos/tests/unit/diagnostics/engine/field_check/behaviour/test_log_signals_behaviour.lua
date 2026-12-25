--- tests/unit/diagnostics/engine/field_check/behaviour/test_log_signals_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Named Log Signals Behaviour
--- DESCRIPTION:
--- The summary parser refuses a partial answer whichever line is missing, the
--- check names each failure, and the awk program counts exactly the named log
--- lines, level and tag included, when /usr/bin/awk exists.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Signals = require("diagnostics.engine.field_check.log_signals")

--- A complete awk summary as a list of lines, one name per line.
local function summary_lines()
	local lines = {}
	for _, list in ipairs({ Signals.ERROR_SIGNALS, Signals.COUNT_SIGNALS }) do
		for _, signal in ipairs(list) do lines[#lines + 1] = { signal.name, signal.name .. " 1" } end
	end
	lines[#lines + 1] = { "rejections", "rejections 2 tilt" }
	lines[#lines + 1] = { "held_key", "held_key 3" }
	lines[#lines + 1] = { "cancels", "cancels 4 none" }
	return lines
end

local function text_without(name)
	local kept = {}
	for _, line in ipairs(summary_lines()) do
		if line[1] ~= name then kept[#kept + 1] = line[2] end
	end
	return table.concat(kept, "\n")
end

local function run(path, code, output)
	local report, finished, call = Report.new_report("log_signals"), 0, {}
	Signals.log_signals({
		today_log_path = function() return path end,
		exec = function(executable, args, seconds, callback)
			call = { executable = executable, path = args[2], seconds = seconds }
			callback(code, output)
		end,
	}, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	return report.result().steps, call
end

helpers.describe("log signals: the summary parser", function()
	helpers.it("refuses a summary missing any one signal", function()
		helpers.assert_not_nil(Signals.parse_summary(text_without(nil)))
		for _, line in ipairs(summary_lines()) do
			helpers.assert_nil(Signals.parse_summary(text_without(line[1])), "accepted without " .. line[1])
		end
	end)

	helpers.it("refuses a named count that lost its name", function()
		for _, name in ipairs({ "rejections", "cancels" }) do
			helpers.assert_nil(Signals.parse_summary(text_without(name) .. "\n" .. name .. " 4"))
		end
	end)

	helpers.it("reads counts and named counts", function()
		local summary = Signals.parse_summary(text_without(nil))
		helpers.assert_eq(summary.held_key, 3)
		helpers.assert_eq(summary.rejections, { count = 2, top = "tilt" })
		helpers.assert_eq(summary.cancels, { count = 4, top = "none" })
		helpers.assert_eq(summary.boot, 1)
	end)
end)

helpers.describe("log signals: the check's refusals", function()
	helpers.it("fails without a log path and never runs awk", function()
		for _, path in ipairs({ "", false }) do
			local steps, call = run(path, 0, "")
			helpers.assert_eq(steps, { { id = "signals_log", state = "fail", value = "no_log" } })
			helpers.assert_eq(call, {})
		end
	end)

	helpers.it("names a timeout apart from an unreadable answer, a failed exit included", function()
		local complete = text_without(nil)
		for _, case in ipairs({ { nil, complete, "timeout" }, { 2, complete, "unreadable" }, { 0, "x", "unreadable" } }) do
			local steps, call = run("/l", case[1], case[2])
			helpers.assert_eq(steps, { { id = "signals_log", state = "fail", value = case[3] } })
			helpers.assert_eq(call, { executable = "/usr/bin/awk", path = "/l", seconds = 10 })
		end
	end)
end)

-- One line of each counted shape, `times` copies, so that two patterns swapped
-- or merged give different totals.
local AWK_CASES = {
	{ "capture_stamp", 1, "[ERROR] [gestures] Touch frame from device=1 has no capture timestamp" },
	{ "window_toggle", 2, "[ERROR] [window_toggle] cannot act" },
	{ "start_rollback", 3, "[ERROR] [dynamic] start rolled back after x" },
	{ "rotation_warning", 4, "[WARNING] [metrics] Midnight rotation stalled" },
	{ "digest_mismatch", 5, "[WARNING] [ollama] pull failed its digest check" },
	{ "switch_cancel", 6, "[DEBUG] [bridge] User activity (application or window switch) — pending prediction cancelled" },
	{ "toggle_open", 7, "[DEBUG] [w] Toggle 'metrics': closed, opening." },
	{ "toggle_raise", 8, "[DEBUG] [w] Toggle 'metrics': open but not focused, bringing to front." },
	{ "expansion", 9, "[DEBUG] [expander] Terminator-expand: x" },
	{ "boot", 10, "[INFO] [boot] Boot complete in 12 ms." },
	{ "api_key_absent", 11, "[WARNING] [ai] Keychain holds no key for entry 'e'; it needs its key again." },
	{ "api_key_reentered", 12, "[INFO] [ai] API entry key change staged (entry=e)" },
	{ "swipe_dispatch", 13, "[DEBUG] [gestures] Gesture dispatched: slot=swipe_3 x" },
	{ "scope_commit", 14, "[INFO] [menu] Scope a.b clear committed" },
	{ "tap_hold_reset", 15, "[DEBUG] [expander] Tap-hold command marker received (word reset: yes)" },
	{ "emulation_on", 16, "[INFO] [emu] Layout emulation of 'x' on (y)" },
	{ "number_row_apply", 17, "[INFO] [emu] Number-row options applied live " },
	{ "page_dark", 18, "[INFO] [builder] Webview 'x' rendered in the dark appearance" },
	{ "page_light", 19, "[INFO] [builder] Webview 'x' rendered in the light appearance" },
}

helpers.describe("log signals: the awk program", function()
	helpers.it("counts each named line, its level and the most frequent name", function()
		local awk = io.open("/usr/bin/awk", "rb")
		if not awk then
			print("    note: /usr/bin/awk absent, the program was not run here")
			return
		end
		awk:close()
		local log = {}
		for _, case in ipairs(AWK_CASES) do
			for _ = 1, case[2] do log[#log + 1] = "10:00 " .. case[3] end
		end
		-- Near misses that no counter may take
		log[#log + 1] = "10:00 [INFO] [window_toggle] cannot act"
		log[#log + 1] = "10:00 [INFO] [metrics] Midnight rotation stalled"
		log[#log + 1] = "10:00 [DEBUG] [gestures] Gesture dispatched: slot=swipe_4"
		log[#log + 1] = "10:00 [DEBUG] [expander] Tap-hold command marker received (word reset: no)"
		for _, gate in ipairs({ "tilt", "tilt", "speed" }) do
			log[#log + 1] = "10:00 [DEBUG] [g] Three-finger candidate rejected by " .. gate .. "."
		end
		log[#log + 1] = "10:00 [DEBUG] [e] Synthetic text moved off a held key"
		for _, kind in ipairs({ "mouseMoved", "scroll", "scroll" }) do
			log[#log + 1] = "10:00 [DEBUG] [bridge] User activity (" .. kind .. ") seen"
		end
		local path = os.tmpname()
		local program = os.tmpname()
		local handle = assert(io.open(path, "wb"))
		handle:write(table.concat(log, "\n") .. "\n")
		handle:close()
		handle = assert(io.open(program, "wb"))
		handle:write(Signals.LOG_SIGNALS_AWK)
		handle:close()
		local pipe = assert(io.popen("/usr/bin/awk -f '" .. program .. "' '" .. path .. "'"))
		local output = pipe:read("*a")
		pipe:close()
		os.remove(path)
		os.remove(program)
		local summary = assert(Signals.parse_summary(output), output)
		for _, case in ipairs(AWK_CASES) do helpers.assert_eq(summary[case[1]], case[2], case[1]) end
		helpers.assert_eq(summary.rejections, { count = 3, top = "tilt" })
		helpers.assert_eq(summary.cancels, { count = 3, top = "scroll" })
		helpers.assert_eq(summary.held_key, 1)
	end)
end)
