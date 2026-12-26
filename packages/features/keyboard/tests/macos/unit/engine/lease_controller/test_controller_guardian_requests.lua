--- tests/unit/keyboard/engine/lease_controller/test_controller_guardian_requests.lua

--- ==============================================================================
--- MODULE: Lease Controller Guardian Requests
--- DESCRIPTION:
--- Removing the guardian ends only with the native process that removes it, and
--- opening its settings pane is one request however often it is asked for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")

--- Leads a controller to a guardian that waits for the user's approval.
--- @param rig table
--- @param controller table
local function requires_approval(rig, controller)
	controller.probe_guardian_status(function() end)
	rig.tasks[1].exit(0, "requires_approval\n", "")
	rig:forget()
end





helpers.describe("lease controller guardian removal", function()
	helpers.it("answers every caller after the native exit, whichever signal comes first", function()
		for _, order in ipairs({ "exit first", "settled first", "settled inside the exit" }) do
			Rig.run_ready(function(rig)
				rig:call("unregister_guardian", rig:client("first"))
				rig:call("unregister_guardian", rig:client("second"))
				rig:call("unregister_guardian")
				rig:status()
				rig:expect("one removal: " .. order, {
					"spawn 1 /helper --unregister-remap-guardian", "unregister_guardian = true",
					"unregister_guardian = true", "unregister_guardian = true", "status unregistering phase=unregistering",
				})
				local task = rig.tasks[1]
				if order == "settled inside the exit" then
					task.settled = true
					task.exit(0, "unregistered\n", "")
				else
					local steps = { function() task.exit(0, "unregistered\n", "") end, function() task.settle() end }
					if order == "settled first" then steps = { steps[2], steps[1] } end
					steps[1]()
					rig:expect("one signal alone is not the end: " .. order, {})
					steps[2]()
				end
				rig:expect("both callers hear the end: " .. order, {
					"lease.unregister_guardian -> first true unregistered",
					"lease.unregister_guardian -> second true unregistered",
				})
				task.settle()
				task.exit(1, "", "")
				rig:status()
				rig:expect("a repeated signal says nothing: " .. order, { "status idle phase=idle" })
			end)
		end
	end)

	helpers.it("tells a refused removal with its exit code and detail", function()
		for _, case in ipairs({
			{ 1, "unregistered\n" }, { 0, "unregistered" }, { 0, "unregistered\nunregistered\n" }, { 0, nil },
		}) do
			Rig.run_ready(function(rig)
				rig:call("unregister_guardian", rig:client("removed"))
				rig:forget()
				rig.tasks[1].settled = true
				rig.tasks[1].exit(case[1], case[2], "not allowed")
				rig:expect("exit " .. case[1] .. " " .. tostring(case[2]), {
					"lease.unregister_guardian -> removed false guardian unregistration refused (exit "
						.. case[1] .. "): not allowed",
				})
			end)
		end
	end)
end)





helpers.describe("lease controller guardian removal and other work", function()
	helpers.it("forgets what it knew of the guardian and makes its registration due again", function()
		Rig.run_ready(function(rig, controller)
			controller.register_guardian(function() end)
			rig.tasks[1].exit(0, "ready\ndeveloper_adhoc_legacy_only\n", "")
			controller.probe_guardian_status(rig:client("probe"))
			rig:forget()
			rig:call("unregister_guardian")
			rig:call("guardian_registration_note")
			rig:call("guardian_registration_required")
			rig.tasks[2].exit(0, "ready\n", "")
			rig:status()
			rig:expect("an observation from before the removal is void", {
				"spawn 3 /helper --unregister-remap-guardian",
				"unregister_guardian = true",
				"guardian_registration_note = nil nil",
				"guardian_registration_required = true",
				"status unregistering phase=unregistering",
			})
		end)
	end)

	helpers.it("blocks observations and leases until it ends", function()
		Rig.run_ready(function(rig)
			rig:call("unregister_guardian")
			rig:forget()
			rig:call("probe_guardian_status", rig:client("probe"))
			rig:call("register_guardian", rig:client("registered"))
			rig:call("token")
			rig:call("start", rig:client("started"))
			rig:expect("nothing starts meanwhile", {
				"probe_guardian_status = nil guardian-unregistration-in-progress",
				"info | Registering the remap guardian for this Ergopti",
				"register_guardian = nil guardian-unregistration-in-progress",
				"token = nil",
				"lease.start -> started false token-allocation-failed",
				"start = false",
			})
		end)
	end)

	helpers.it("waits for every lease to be fenced", function()
		Rig.run_ready(function(rig, controller)
			rig:ready()
			rig:forget()
			rig:call("unregister_guardian", rig:client("live"))
			controller.stop()
			rig:forget()
			rig:call("unregister_guardian", rig:client("stopping"))
			rig.tasks[1].out("STOPPED\n")
			rig:call("unregister_guardian", rig:client("stopped"))
			rig:expect("only the fenced controller removes it", {
				"lease.unregister_guardian -> stopping false guardian-owner-busy",
				"unregister_guardian = false",
				"cancel 7s",
				"close 1",
				"lease.phase -> phase idle nil",
				"spawn 2 /helper --unregister-remap-guardian",
				"unregister_guardian = true",
			})
		end)
	end)
end)





helpers.describe("lease controller guardian removal that does not start", function()
	helpers.it("answers at once when no process was built", function()
		for _, case in ipairs({
			{ function(rig) rig.helper_error = "inode changed" end, "inode changed" },
			{ function(rig) rig.spawn_answers = { false } end, "helper-unavailable" },
		}) do
			Rig.run_ready(function(rig, controller)
				case[1](rig)
				local accepted = controller.unregister_guardian(rig:client("removed"))
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(rig.trace[#rig.trace].text, "lease.unregister_guardian -> removed false " .. case[2])
				helpers.assert_eq(controller.status(), "idle", case[2])
			end)
		end
	end)

	helpers.it("keeps the lease shut over a process whose end it cannot observe", function()
		for _, missing in ipairs({ "isSettled", "onSettled" }) do
			Rig.run_ready(function(rig)
				rig.shape_handle = function(handle)
					handle[missing] = nil
					handle.start = function() error("it must not be started", 0) end
				end
				rig:call("unregister_guardian", rig:client("removed"))
				rig:status()
				rig:expect("without " .. missing, {
					"spawn 1 /helper --unregister-remap-guardian", "unregister_guardian = true",
					"status unregistering phase=unregistering",
				})
			end)
		end
	end)

	helpers.it("ends with the process when the observer or the start is refused", function()
		for _, case in ipairs({
			{ "observer_answers", false, "helper-settlement-observer-refused" },
			{ "observer_answers", "raise", "helper-settlement-observer-refused" },
			{ "observer_answers", "yes", "helper-settlement-observer-refused" },
			{ "start_answers", false, "helper-start-failed" }, { "start_answers", "nothing", "helper-start-failed" },
			{ "start_answers", "raise", "helper-start-raised" },
		}) do
			for _, gone in ipairs({ true, false }) do
				Rig.run_ready(function(rig, controller)
					rig[case[1]] = { case[2] }
					rig.shape_handle = function(_, task) task.settled = gone end
					rig:call("unregister_guardian", rig:client("removed"))
					local answer = "lease.unregister_guardian -> removed false " .. case[3]
					local why = case[1] .. " " .. tostring(case[2]) .. ", gone " .. tostring(gone)
					rig:expect(why, gone and {
						"spawn 1 /helper --unregister-remap-guardian", answer, "unregister_guardian = false",
					} or { "spawn 1 /helper --unregister-remap-guardian", "unregister_guardian = true" })
					if not gone then
						helpers.assert_eq(controller.status(), "unregistering", why)
						rig.tasks[1].settle()
						rig:expect("the late end answers: " .. why, { answer })
					end
					helpers.assert_eq(controller.status(), "idle", why)
				end)
			end
		end
	end)
end)





helpers.describe("lease controller guardian removal re-entrance", function()
	helpers.it("answers a removal that completes inside its start", function()
		Rig.run_ready(function(rig)
			rig.start_answers = { function()
				rig.tasks[1].settled = true
				rig.tasks[1].exit(0, "unregistered\n", "")
				return false
			end }
			rig:call("unregister_guardian", rig:client("removed"))
			rig:status()
			rig:expect("the completion is the truth", {
				"spawn 1 /helper --unregister-remap-guardian",
				"lease.unregister_guardian -> removed true unregistered",
				"unregister_guardian = true",
				"status idle phase=idle",
			})
		end)
	end)

	helpers.it("accepts no second removal from the callback of a finished one as the same", function()
		Rig.run_ready(function(rig)
			rig:call("unregister_guardian", rig:client("removed", function()
				rig:call("unregister_guardian", rig:client("again"))
			end))
			rig:forget()
			rig.tasks[1].exit(0, "unregistered\n", "")
			rig.tasks[1].settle()
			rig:status()
			rig:expect("the second removal is its own process", {
				"lease.unregister_guardian -> removed true unregistered",
				"spawn 2 /helper --unregister-remap-guardian",
				"unregister_guardian = true",
				"status unregistering phase=unregistering",
			})
		end)
	end)
end)





helpers.describe("lease controller guardian settings", function()
	helpers.it("opens the pane only for a guardian that waits for approval", function()
		for _, status in ipairs({ "none", "ready", "unavailable" }) do
			Rig.run_ready(function(rig, controller)
				if status ~= "none" then
					controller.probe_guardian_status(function() end)
					rig.tasks[1].exit(0, status .. "\n", "")
				end
				rig:forget()
				rig:call("open_guardian_settings", rig:client("opened"))
				rig:expect("with status " .. status, {
					"lease.open_guardian_settings -> opened false approval-not-required", "open_guardian_settings = false",
				})
			end)
		end
	end)

	helpers.it("answers every click from one process", function()
		for _, case in ipairs({
			{ 0, "opened\n", "true opened", "requires_approval" }, { 0, "not_required\n", "true not_required", nil },
			{ 0, "ready\n", "false guardian settings helper failed (exit 0): why", "requires_approval" },
			{ 0, "opened", "false guardian settings helper failed (exit 0): why", "requires_approval" },
			{ 0, nil, "false guardian settings helper failed (exit 0): why", "requires_approval" },
			{ 7, "opened\n", "false guardian settings helper failed (exit 7): why", "requires_approval" },
		}) do
			Rig.run_ready(function(rig, controller)
				requires_approval(rig, controller)
				rig:call("open_guardian_settings", rig:client("first"))
				rig:call("open_guardian_settings", rig:client("second"))
				rig:call("open_guardian_settings", "not a function")
				rig.tasks[2].exit(case[1], case[2], "why")
				rig.tasks[2].exit(0, "opened\n", "")
				rig:expect("the helper answered " .. tostring(case[2]) .. " exit " .. case[1], {
					"spawn 2 /helper --open-remap-guardian-settings", "open_guardian_settings = true",
					"open_guardian_settings = true", "open_guardian_settings = true",
					"lease.open_guardian_settings -> first " .. case[3],
					"lease.open_guardian_settings -> second " .. case[3],
				})
				local _, snapshot = controller.status()
				helpers.assert_eq(snapshot.guardian_status, case[4])
				if case[4] then
					rig:call("open_guardian_settings")
					rig:expect("a later click is a new request", {
						"spawn 3 /helper --open-remap-guardian-settings", "open_guardian_settings = true",
					})
				end
			end)
		end
	end)
end)





helpers.describe("lease controller guardian settings launch", function()
	helpers.it("answers why the pane cannot be asked for", function()
		for _, case in ipairs({
			{ function(rig) rig.helper_error = "inode changed" end, "inode changed" },
			{ function(rig) rig.spawn_answers = { false } end, "helper-unavailable" },
			{ function(rig) rig.start_answers = { false } end, "helper-start-failed" },
			{ function(rig) rig.start_answers = { "nothing" } end, "helper-start-failed" },
			{ function(rig) rig.start_answers = { "raise" } end, "helper-start-raised: port raised" },
		}) do
			Rig.run_ready(function(rig, controller)
				requires_approval(rig, controller)
				case[1](rig)
				local accepted = controller.open_guardian_settings(rig:client("opened"))
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(rig.trace[#rig.trace].text,
					"lease.open_guardian_settings -> opened false " .. case[2])
				rig.helper_error = nil
				rig:forget()
				rig:call("open_guardian_settings", rig:client("again"))
				helpers.assert_eq(rig.trace[#rig.trace].text, "open_guardian_settings = true", "the next click may work")
			end)
		end
	end)

	helpers.it("answers a pane that opens inside the start", function()
		Rig.run_ready(function(rig, controller)
			requires_approval(rig, controller)
			rig.start_answers = { function() rig.tasks[2].exit(0, "opened\n", ""); return false end }
			rig:call("open_guardian_settings", rig:client("opened"))
			rig:expect("the answer already came", {
				"spawn 2 /helper --open-remap-guardian-settings",
				"lease.open_guardian_settings -> opened true opened",
				"open_guardian_settings = true",
			})
		end)
	end)

	helpers.it("clears the cached approval only for the newest observation", function()
		Rig.run_ready(function(rig, controller)
			requires_approval(rig, controller)
			controller.open_guardian_settings(rig:client("opened"))
			controller.probe_guardian_status(rig:client("probe"))
			rig:forget()
			rig.tasks[2].exit(0, "not_required\n", "")
			rig:status()
			rig:expect("a newer probe owns the status", {
				"lease.open_guardian_settings -> opened true not_required",
				"status idle guardian_status=requires_approval phase=idle",
			})
		end)
		Rig.run_ready(function(rig, controller)
			requires_approval(rig, controller)
			controller.probe_guardian_status(rig:client("older probe"))
			controller.open_guardian_settings(rig:client("opened"))
			rig:forget()
			rig.tasks[2].exit(0, "ready\n", "")
			rig.tasks[3].exit(0, "opened\n", "")
			rig:status()
			rig:expect("the request supersedes an older probe", {
				"lease.open_guardian_settings -> opened true opened",
				"status idle guardian_status=requires_approval phase=idle",
			})
		end)
	end)
end)
