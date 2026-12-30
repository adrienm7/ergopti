--- tests/unit/diagnostics/engine/field_check/test_setup_check_behaviour.lua

--- ==============================================================================
--- MODULE: Session Setup Check Behaviour (Linux)
--- DESCRIPTION:
--- The closed code of each access refusal, the node names that count, the
--- commands' exact argv and each way their answer can arrive.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("diagnostics.engine.field_check.setup_check")
local Report = require("diagnostics.engine.field_check.report")

local UNIT = require("updater.engine.restarter").UNIT

local function run(world)
	local report = Report.new_report("setup")
	local calls, finished = {}, 0
	local ports = {
		access = function(path, mode)
			calls[#calls + 1] = mode .. " " .. path
			local answer = (world.access or {})[path]
			if answer == nil then return true end
			if answer == true then return false end
			return false, answer
		end,
		list_dir = function(dir)
			world.listed = dir
			return world.nodes
		end,
		run = world.run or function(argv, done)
			calls[#calls + 1] = table.concat(argv, "|")
			done(0)
			return {}
		end,
		focus_status = function() return world.focus end,
	}
	Check.run(ports, report, function() finished = finished + 1 end)
	local by_id, order = {}, {}
	for _, step in ipairs(report.result().steps) do
		by_id[step.id] = { step.state, step.value }
		order[#order + 1] = step.id
	end
	return by_id, order, finished, calls
end

helpers.describe("setup check behaviour", function()
	helpers.it("names its paths, unit and polkit pattern", function()
		helpers.assert_eq(Check.UINPUT_PATH, "/dev/uinput")
		helpers.assert_eq(Check.INPUT_DIR, "/dev/input")
		helpers.assert_eq(Check.UNIT, UNIT)
		helpers.assert_eq(Check.POLKIT_PATTERN, "polkit.*agent|polkit-gnome|polkit-kde|lxpolkit|mate-polkit")
	end)

	helpers.it("records the five steps in order and finishes once", function()
		local world = { nodes = { "event0" }, focus = "ready" }
		local steps, order, finished, calls = run(world)
		helpers.assert_eq(order, { "uinput_writable", "evdev_readable", "focus_listening", "unit_enabled", "polkit_agent" })
		helpers.assert_eq(finished, 1)
		helpers.assert_eq(world.listed, "/dev/input")
		helpers.assert_eq(steps.uinput_writable, { "pass" })
		helpers.assert_eq(steps.focus_listening, { "pass" })
		helpers.assert_eq(calls, { "W /dev/uinput", "R /dev/input/event0",
			"systemctl|--user|is-enabled|--quiet|" .. UNIT, "pgrep|-f|" .. Check.POLKIT_PATTERN })
	end)

	helpers.it("closes each access refusal to denied, missing or error", function()
		for code, value in pairs({ EACCES = "denied", EPERM = "denied", ENOENT = "missing", EIO = "error",
			[true] = "error" }) do
			local steps = run({ nodes = { "event1" }, access = { ["/dev/uinput"] = code, ["/dev/input/event1"] = code } })
			helpers.assert_eq(steps.uinput_writable, { "fail", value }, tostring(code))
			helpers.assert_eq(steps.evdev_readable, { "fail", value }, tostring(code))
		end
	end)

	helpers.it("counts only event<digits> nodes and stops at the first readable", function()
		local _, _, _, calls = run({ nodes = { "xevent1", "event1x", "event", "event2", "event5" },
			access = { ["/dev/input/event2"] = "EACCES" } })
		helpers.assert_eq({ calls[2], calls[3], calls[4]:sub(1, 6) }, { "R /dev/input/event2", "R /dev/input/event5", "system" })
		local steps = run({ nodes = { "event2", "event5" }, access = { ["/dev/input/event2"] = "EACCES" } })
		helpers.assert_eq(steps.evdev_readable, { "pass" })
		steps = run({ nodes = { "event2", "event5" }, access = { ["/dev/input/event2"] = "EACCES",
			["/dev/input/event5"] = "ENOENT" } })
		helpers.assert_eq(steps.evdev_readable, { "fail", "missing" }, "the last refusal names it")
		steps = run({ nodes = { "mice" } })
		helpers.assert_eq(steps.evdev_readable, { "fail", "no_device" })
		steps = run({})
		helpers.assert_eq(steps.evdev_readable, { "fail", "no_device" })
	end)

	helpers.it("reports the focus source's own status", function()
		helpers.assert_eq(run({}).focus_listening, { "skip", "no_compositor_source" })
		helpers.assert_eq(run({ focus = "waiting" }).focus_listening, { "fail", "waiting" })
	end)

end)

helpers.describe("setup check command answers behaviour", function()
	helpers.it("maps each command answer to its code", function()
		local function answering(exit_code, why)
			return function(_, done) done(exit_code, why); return {} end
		end
		local cases = {
			{ 0, nil, { "pass" }, { "pass" } },
			{ 2, nil, { "fail", "not_enabled" }, { "fail", "not_running" } },
			{ nil, "not_found", { "skip", "no_systemd" }, { "fail", "no_pgrep" } },
			{ nil, "timeout", { "fail", "timeout" }, { "fail", "timeout" } },
			{ nil, "error", { "fail", "error" }, { "fail", "error" } },
		}
		for _, case in ipairs(cases) do
			local steps, _, finished = run({ run = answering(case[1], case[2]) })
			helpers.assert_eq(steps.unit_enabled, case[3], tostring(case[2] or case[1]))
			helpers.assert_eq(steps.polkit_agent, case[4])
			helpers.assert_eq(finished, 1)
		end
	end)

	helpers.it("answers a refused start as not_found or error", function()
		for refusal, expected in pairs({ not_found = { "skip", "no_systemd" }, busy = { "fail", "error" } }) do
			local steps, _, finished = run({ run = function() return nil, refusal end })
			helpers.assert_eq(steps.unit_enabled, expected, refusal)
			helpers.assert_eq(finished, 1)
		end
	end)

	helpers.it("ignores a second answer of one command", function()
		local answers = {}
		local steps, order, finished = run({ run = function(_, done)
			answers[#answers + 1] = done
			done(0)
			done(1)
			return {}
		end })
		helpers.assert_eq(#answers, 2)
		helpers.assert_eq(steps.unit_enabled, { "pass" })
		helpers.assert_eq({ #order, finished }, { 5, 1 })
	end)
end)
