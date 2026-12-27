--- tests/unit/keyboard/engine/lease_controller/test_controller_protocol.lua

--- ==============================================================================
--- MODULE: Lease Controller Watchdog Protocol
--- DESCRIPTION:
--- How the worker's output is cut into lines, which lines end the generation, and
--- what is reported of a worker that exits or answers too late.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

--- Lists what the outside sees of a live generation that fails.
--- @param reason string Failure reason.
--- @param before string[]|nil Events before the fence.
--- @return string[] expected
local function live_failure(reason, before)
	local expected = {}
	for _, line in ipairs(before or {}) do expected[#expected + 1] = line end
	for _, line in ipairs({
		"cancel 5s", "lease.phase -> phase fencing A", "error | A | " .. reason,
		"exposure a Karabiner lease fence that switched Ergopti's rules off",
		"counted " .. reason, "memory of it", "warn | A | " .. reason,
		"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A", "close 1",
	}) do expected[#expected + 1] = line end
	return expected
end





helpers.describe("lease controller output lines", function()
	helpers.it("reads lines however the pipe cuts them", function()
		for _, chunks in ipairs({
			{ "READY\n" }, { "REA", "DY", "\n" }, { "READY\r\n" }, { "\nREADY\n" }, { "\r\n", "READY\n\n" },
			{ "", "READY\n", "" }, { "READY\nREADY\n" }, { "READY\n", "READY\n" },
		}) do
			Rig.run_ready(function(rig, controller)
				controller.start()
				rig:forget()
				for _, chunk in ipairs(chunks) do rig.tasks[1].out(chunk) end
				rig:expect("READY sent as " .. table.concat(chunks, "|"):gsub("%c", "."), {
					"cancel 11.5s", "every 5s", "lease.phase -> phase active A", "info | A | active",
				})
			end)
		end
	end)

	helpers.it("ignores a chunk that is not text", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			for _, chunk in ipairs({ false, 12, {} }) do rig.tasks[1].out(chunk or nil) end
			rig:expect("no output, no event", {})
		end)
	end)

	helpers.it("ends the generation at any line outside the protocol", function()
		for _, case in ipairs({
			{ "HELLO", "unknown watchdog protocol line: HELLO" },
			{ " READY", "unknown watchdog protocol line:  READY" },
			{ "PONG 0", "unknown watchdog protocol line: PONG 0" },
			{ "PONG 01", "unknown watchdog protocol line: PONG 01" },
			{ "PONG 1 ", "unknown watchdog protocol line: PONG 1 " },
			{ "PONG 2147483648", "unknown watchdog protocol line: PONG 2147483648" },
			{ "PONG 99999999999999999999", "unknown watchdog protocol line: PONG 99999999999999999999" },
			{ "PING_FAILED x", "unknown watchdog protocol line: PING_FAILED x" },
			{ "PONG 2147483647", "unexpected or stale PONG 2147483647" },
			{ "PONG 1", "unexpected or stale PONG 1" },
			{ "PING_FAILED 1", "unexpected or stale PING_FAILED 1" },
			{ "PAUSED", "unexpected PAUSED acknowledgement" },
			{ "RESUMED", "unexpected RESUMED acknowledgement" },
			{ "STOPPED", "unexpected STOPPED acknowledgement" },
		}) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig:forget()
				rig.tasks[1].out(case[1] .. "\nREADY\n")
				rig:expect(case[1] .. " ends the generation once", live_failure(case[2]))
			end)
		end
	end)
end)





helpers.describe("lease controller output bounds", function()
	helpers.it("bounds only the line that is still unfinished", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig.tasks[1].out(string.rep("READY\n", 30))
			rig.tasks[1].out(string.rep("x", 63))
			rig.tasks[1].out("x")
			rig:expect("64 unfinished bytes are still a line", {})
			rig.tasks[1].out("x")
			rig:expect("65 are not", live_failure("watchdog protocol line exceeded 64 bytes"))
		end)
	end)

	helpers.it("refuses a READY it did not wait for", function()
		Rig.run_ready(function(rig)
			rig.shape_handle = function(_, task) if task.id == 1 then task.out("READY\n") end end
			rig:call("start", rig:client("started"))
			rig:expect("a READY before the launch is no acknowledgment", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"start | A",
				"lease.phase -> phase starting A",
				"spawn 1 /helper --karabiner-lease-worker /cli ergopti_mode_A ergopti_revoked_A 1 5",
				"lease.phase -> phase fencing A",
				"error | A | unexpected READY acknowledgement",
				"counted unexpected READY acknowledgement",
				"memory of it",
				"warn | A | unexpected READY acknowledgement",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"after 11.5s",
				"start = false",
			})
		end)
	end)
end)





helpers.describe("lease controller late answers", function()
	helpers.it("names the first answer read after the verdict, once", function()
		for _, case in ipairs({
			{ "READY\n", "READY" }, { "PONG 12\n", "PONG 12" }, { "PAUSED\n", "PAUSED" }, { "RESUMED\n", "RESUMED" },
		}) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig.tasks[1].out("HELLO\n")
				rig:forget()
				rig.tasks[1].out("noise\n")
				rig:expect("noise is no answer", {})
				rig.tasks[1].out(case[1])
				rig.tasks[1].out(case[1])
				rig:expect("late " .. case[2], { "info | A | " .. case[2] })
			end)
		end
	end)

	helpers.it("reports the worker's error output, trimmed, without ending the lease", function()
		Rig.run_ready(function(rig)
			rig:ready()
			rig:forget()
			rig.tasks[1].out("", "slow pipe \n\n")
			rig.tasks[1].out("", "")
			rig.tasks[1].out("", nil)
			rig.tasks[1].out("", 5)
			rig:expect("one warning", { "warn | A | slow pipe" })
			helpers.assert_true(rig.controller.refresh_liveness())
		end)
	end)
end)





helpers.describe("lease controller worker exit", function()
	helpers.it("ends the generation with the exit code and the best error detail", function()
		for _, case in ipairs({
			{ 73, "broken pipe \n", nil, "(exit 73): broken pipe" },
			{ 73, "", "early words\n", "(exit 73): early words" },
			{ 73, nil, "early words\n", "(exit 73): early words" },
			{ 73, " \n", nil, "(exit 73): " },
			{ 0, "last words", "early words\n", "(exit 0): last words" },
		}) do
			Rig.run_ready(function(rig)
				rig:ready()
				if case[3] then rig.tasks[1].out("", case[3]) end
				rig:forget()
				rig.tasks[1].exit(case[1], "STOPPED\n", case[2])
				rig:expect("exit " .. case[4], live_failure("watchdog exited unexpectedly " .. case[4]))
			end)
		end
	end)

	helpers.it("never activates on a READY delivered with the exit", function()
		Rig.run_ready(function(rig, controller)
			controller.start(rig:client("started"))
			rig:forget()
			rig.tasks[1].exit(0, "READY\n", "")
			rig:expect("the exit is authoritative", {
				"cancel 11.5s",
				"lease.phase -> phase fencing A",
				"error | A | watchdog exited unexpectedly (exit 0): ",
				"counted watchdog exited unexpectedly (exit 0): ",
				"memory of it",
				"warn | A | watchdog exited unexpectedly (exit 0): ",
				"spawn 2 /helper --karabiner-lease-revoke /cli ergopti_mode_A ergopti_revoked_A",
				"close 1",
			})
			rig.tasks[2].exit(0, "", "")
			rig:expect("the caller hears the failure once the fence is proven", {
				"info | A",
				"lease.phase -> phase failed A",
				"lease.start -> started false watchdog exited unexpectedly (exit 0):",
			})
		end)
	end)

	helpers.it("reports how a worker the driver had failed ended", function()
		for _, case in ipairs({ { "", "." }, { "no inner\n", ": no inner" } }) do
			Rig.run_ready(function(rig)
				rig:ready()
				rig.tasks[1].out("HELLO\n")
				rig:forget()
				rig.tasks[1].exit(73, "READY\n", case[1])
				rig:expect("one line, no second failure", { "info | A | exit 73 | failed it" .. case[2] })
			end)
		end
	end)
end)
