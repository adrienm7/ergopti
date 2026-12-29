--- tests/unit/metrics/engine/aggregation/test_system_ownership.lua

--- ==============================================================================
--- MODULE: Whose Figures The Machine's Days Are
--- DESCRIPTION:
--- A day of machine figures belongs to one database and one device, is retired
--- only once written, and takes transitions only while recording is allowed.
--- These cases fix each hand-over and what a wrong one is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Machine = require("tests.support.metrics.system_machine")

local STEP = 30000
local DAY_MS = 24 * 3600 * 1000
local UNMEASURED = "platform_reason.desktop_changes_need_workspace_interface"

local function accept() return nil, true end

helpers.describe("system ownership: what is refused", function()
	helpers.it("system-refused: each wrong hand-over names what is missing", function()
		Machine.with(function(metrics)
			local policy = "no recording-policy authority"
			local cases = {
				{ "recording-policy authority", function() metrics.bind_event_capture() end },
				{ "database identity", function() metrics.bind("", "device", accept) end },
				{ "database identity", function() metrics.bind(7, "device", accept) end },
				{ "device identity", function() metrics.bind("database", "", accept) end },
				{ "device identity", function() metrics.bind("database", 7, accept) end },
				{ "checked day loader", function() metrics.bind("database", "device") end },
				{ "must return a boolean", function()
					metrics.bind_event_capture(function() return "yes" end)
					metrics.sample()
				end },
				{ policy, function() metrics._reset(); metrics.sample() end },
				{ policy, function() metrics.record_awake_session(1) end },
				{ policy, function()
					local desktop = 0
					metrics.bind_desktop_source(function() desktop = desktop + 1; return desktop end)
					metrics.observe_desktop()
					metrics.observe_desktop()
				end },
				{ "desktop source is a function", function() metrics.bind_desktop_source("sway") end },
				{ "needs its duration", function() metrics.record_awake_session() end },
				{ "needs its duration", function() metrics.record_awake_session("5") end },
				{ "needs its duration", function() metrics.record_awake_session(-1) end },
				{ "need two paths", function() metrics._set_proc_paths("/stat") end },
				{ "need two paths", function() metrics._set_proc_paths(nil, "/meminfo") end },
				{ "needs a path", function() metrics._set_wireless_path("") end },
				{ "needs a path", function() metrics._set_wireless_path(7) end },
			}
			for index, case in ipairs(cases) do
				local reason = Machine.refusal(case[2])
				helpers.assert_true(reason:find(case[1], 1, true) ~= nil, index .. ": " .. reason)
			end
		end)
	end)

	helpers.it("system-refused: a wrong path is blamed on the line that gave it", function()
		Machine.with(function(metrics)
			helpers.assert_contains(Machine.refusal(function() metrics._set_wireless_path("") end),
				"test_system_ownership.lua:")
		end)
	end)
end)

helpers.describe("system ownership: the first database", function()
	helpers.it("system-bind: figures taken before it join its own, extremes and missing fields included", function()
		local cases = {
			{ { battery_min = 30, battery_max = 80 }, 30, 90 },
			{ { battery_min = 70, battery_max = 95 }, 50, 95 },
			{ {}, 50, 90 },
		}
		for _, case in ipairs(cases) do
			Machine.with(function(metrics, machine)
				for _, charge in ipairs({ "50", "90" }) do
					machine.answer("battery", charge)
					metrics.sample()
					machine.run(STEP)
				end
				metrics.bind("database", "device", function() return case[1], true end)
				local day = metrics.current()
				helpers.assert_eq({ day.battery_min, day.battery_max }, { case[2], case[3] })
				helpers.assert_eq(day.battery_count, 2, "a field the stored row lacks starts at nothing")
			end)
		end
	end)

	helpers.it("system-bind: a refused baseline is logged with its day and blamed on the binder", function()
		Machine.with(function(metrics, _, lines)
			metrics.sample()
			local reason = Machine.refusal(function() metrics.bind("database", "device", function() return nil, false end) end)
			helpers.assert_contains(reason, "System baseline refused before initial binding")
			helpers.assert_contains(reason, "test_system_ownership.lua:")
			helpers.assert_contains(World.said(lines, "error"), "2026-08-06")
		end)
	end)
end)

helpers.describe("system ownership: retiring a written day", function()
	helpers.it("system-retire: only a closed day that has not changed since goes", function()
		Machine.with(function(metrics, machine)
			metrics.sample()
			local today = metrics.snapshot()
			metrics.acknowledge(today)
			helpers.assert_eq(machine.dates(metrics), { "2026-08-06" }, "the current day stays")
			metrics.record_awake_session(1)
			machine.run(DAY_MS)
			metrics.sample()
			metrics.acknowledge(today)
			helpers.assert_eq(machine.dates(metrics), { "2026-08-06", "2026-08-07" }, "a day changed since stays")
			metrics.acknowledge(metrics.snapshot())
			helpers.assert_eq(machine.dates(metrics), { "2026-08-07" })
		end)
	end)

	helpers.it("system-retire: a written day goes even before the first sample", function()
		Machine.with(function(metrics, machine)
			metrics.record_awake_session(60000)
			metrics.acknowledge(metrics.snapshot())
			helpers.assert_eq(machine.dates(metrics), {})
		end)
	end)
end)

helpers.describe("system ownership: desktops and keep-awake sessions", function()
	helpers.it("system-desktop: the reason is told while no source is bound, and only then", function()
		Machine.with(function(metrics)
			local read = function() return 1 end
			local cases = {
				{ function() end, { measured = false, reason = UNMEASURED } },
				{ function() metrics.bind_desktop_source(nil, "platform_reason.other") end,
					{ measured = false, reason = "platform_reason.other" } },
				{ function() metrics.bind_desktop_source(nil) end, { measured = false, reason = UNMEASURED } },
				{ function() metrics.bind_desktop_source(read, "platform_reason.other") end, { measured = true } },
			}
			for index, case in ipairs(cases) do
				case[1]()
				helpers.assert_eq(metrics.space_change_availability(), case[2], tostring(index))
			end
		end)
	end)

	helpers.it("system-desktop: another source starts from its own first answer", function()
		Machine.with(function(metrics)
			metrics.bind_desktop_source(function() return 1 end)
			metrics.observe_desktop()
			metrics.bind_desktop_source(function() return "web" end)
			helpers.assert_eq(metrics.observe_desktop(), false)
		end)
	end)

	--- One desktop change and one keep-awake session, and what each answered.
	local function record(metrics)
		local desktop = 0
		metrics.bind_desktop_source(function() desktop = desktop + 1; return desktop end)
		metrics.observe_desktop()
		return { desktop = metrics.observe_desktop(), session = metrics.record_awake_session(0) }
	end

	helpers.it("system-events: a refused day records neither", function()
		Machine.with(function(metrics)
			metrics.bind("database", "device", function() return nil, false end)
			helpers.assert_eq(record(metrics), {})
			helpers.assert_eq(metrics.take_events(), {})
		end)
	end)

	helpers.it("system-events: while recording is not allowed the day counts and no event is kept", function()
		for _, allowed in ipairs({ true, false }) do
			Machine.with(function(metrics, machine)
				metrics.bind_event_capture(function() return allowed end)
				helpers.assert_eq(record(metrics), { desktop = true, session = true })
				local day = metrics.snapshot().values[machine.dates(metrics)[1]]
				helpers.assert_eq({ day.space_switches, day.passive_count }, { 1, 1 })
				helpers.assert_eq(#metrics.take_events(), allowed and 2 or 0)
			end)
		end
	end)
end)

helpers.describe("system ownership: forgetting everything", function()
	helpers.it("system-reset: nothing of the earlier machine is left", function()
		Machine.with(function(metrics, machine, lines)
			machine.answer("pactl", "Mute: no")
			machine.answer("loginctl", "yes")
			metrics._set_wireless_path("/nonexistent/wireless")
			metrics._set_proc_paths("/nonexistent/stat", "/nonexistent/meminfo")
			metrics.bind_desktop_source(function() return 1 end)
			metrics.record_awake_session(1)
			metrics.tick(function() return true end)
			machine.finish()
			machine.run(1)
			metrics._reset()
			helpers.assert_eq(metrics.take_events(), {})
			helpers.assert_eq(metrics.space_change_availability(), { measured = false, reason = UNMEASURED })
			metrics.bind_event_capture(function() return true end)
			metrics.tick(function() return true end)
			helpers.assert_eq(#machine.pending, 1, "the next reading starts at once")
			machine.finish()
			helpers.assert_eq(metrics.current().locked_ms, 0, "no time is credited from before")
			helpers.assert_eq(Machine.times(lines, "info", "pulseaudio"), 2, "the sound stack is told again")
			helpers.assert_eq({ machine.opened["/proc/net/wireless"], machine.opened["/proc/stat"],
				machine.opened["/proc/meminfo"] }, { true, true, true }, "the kernel's own files are read again")
		end)
	end)
end)
