--- tests/unit/keyboard/engine/lease_controller/test_controller_guardian.lua

--- ==============================================================================
--- MODULE: Lease Controller Guardian Observation
--- DESCRIPTION:
--- Which answers of the native guardian probe and registration are believed, how
--- each failure is told to the caller, and which observation wins.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")





helpers.describe("lease controller guardian probe", function()
	helpers.it("believes exactly one canonical line of a clean exit", function()
		for _, case in ipairs({
			{ 0, "ready\n", "ready nil" }, { 0, "requires_approval\n", "requires_approval nil" },
			{ 0, "unavailable\n", "unavailable nil" }, { 0, "ready", nil }, { 0, "ready\n\n", nil },
			{ 0, " ready\n", nil }, { 0, "opened\n", nil }, { 0, "READY\n", nil }, { 1, "ready\n", nil },
			{ 0, "", nil }, { 0, nil, nil }, { 0, "ready\ndeveloper_adhoc_reset_refused\n", nil },
			{ 0, "ready\nready\n", nil },
		}) do
			Rig.run_ready(function(rig, controller)
				rig:call("probe_guardian_status", rig:client("observed"))
				rig.tasks[1].exit(case[1], case[2], "detail")
				rig:expect("the answer " .. tostring(case[2]), {
					"spawn 1 /helper --remap-guardian-status", "probe_guardian_status = handle nil",
					"guardian status probe -> observed "
						.. (case[3] or "nil guardian status probe failed (exit " .. case[1] .. "): detail"),
				})
				local _, snapshot = controller.status()
				helpers.assert_eq(snapshot.guardian_status, case[3] and case[3]:match("^%S+"), "the cached status")
				helpers.assert_eq(controller.guardian_registration_required(), true, "a probe registers nothing")
			end)
		end
	end)

	helpers.it("settles once and keeps the last known status over a failure", function()
		Rig.run_ready(function(rig)
			rig:call("probe_guardian_status", rig:client("first"))
			rig.tasks[1].exit(0, "ready\n", "")
			rig.tasks[1].exit(0, "unavailable\n", "")
			rig:expect("one answer", {
				"spawn 1 /helper --remap-guardian-status",
				"probe_guardian_status = handle nil",
				"guardian status probe -> first ready nil",
			})
			rig:call("probe_guardian_status", rig:client("second"))
			rig.tasks[2].exit(9, "", "crashed")
			rig:status()
			rig:expect("a failure is told, not cached", {
				"spawn 2 /helper --remap-guardian-status",
				"probe_guardian_status = handle nil",
				"guardian status probe -> second nil guardian status probe failed (exit 9): crashed",
				"status idle guardian_status=ready phase=idle",
			})
		end)
	end)

	helpers.it("lets only the newest observation answer", function()
		Rig.run_ready(function(rig)
			rig:call("probe_guardian_status", rig:client("older"))
			rig:call("probe_guardian_status", rig:client("newer"))
			rig.tasks[2].exit(0, "ready\n", "")
			rig.tasks[1].exit(0, "unavailable\n", "")
			rig:status()
			rig:expect("the older answer is dropped", {
				"spawn 1 /helper --remap-guardian-status",
				"probe_guardian_status = handle nil",
				"spawn 2 /helper --remap-guardian-status",
				"probe_guardian_status = handle nil",
				"guardian status probe -> newer ready nil",
				"status idle guardian_status=ready phase=idle",
			})
		end)
	end)
end)





helpers.describe("lease controller guardian probe launch", function()
	helpers.it("refuses an observation nobody listens to", function()
		Rig.run_ready(function(rig)
			rig:call("probe_guardian_status")
			rig:call("register_guardian", "not a function")
			rig:expect("nothing is spawned", {
				"error | guardian status probe",
				"probe_guardian_status = nil invalid-callback",
				"info | Registering the remap guardian for this Ergopti",
				"error | guardian registration",
				"register_guardian = nil invalid-callback",
			})
		end)
	end)

	helpers.it("answers why the probe did not start", function()
		for _, case in ipairs({
			{ function(rig) rig.helper_error = "inode changed" end, "inode changed" },
			{ function(rig) rig.spawn_answers = { false } end, "helper-unavailable" },
			{ function(rig) rig.start_answers = { false } end, "helper-start-failed" },
			{ function(rig) rig.start_answers = { "nothing" } end, "helper-start-failed" },
			{ function(rig) rig.start_answers = { "raise" } end, "helper-start-raised: port raised" },
		}) do
			Rig.run_ready(function(rig, controller)
				controller.probe_guardian_status(rig:client("older"))
				case[1](rig)
				local handle, reason = controller.probe_guardian_status(rig:client("refused"))
				helpers.assert_nil(handle)
				helpers.assert_eq(reason, case[2])
				rig:forget()
				if rig.tasks[2] and rig.tasks[2].exit then rig.tasks[2].exit(0, "ready\n", "") end
				rig.tasks[1].exit(0, "ready\n", "")
				rig:status()
				rig:expect("neither the refused nor the older probe answers: " .. case[2], { "status idle phase=idle" })
			end)
		end
	end)

	helpers.it("answers a probe that completes inside its start", function()
		Rig.run_ready(function(rig)
			rig.start_answers = { function() rig.tasks[1].exit(0, "ready\n", ""); return false end }
			rig:call("probe_guardian_status", rig:client("observed"))
			rig:expect("the completion is the truth", {
				"spawn 1 /helper --remap-guardian-status",
				"guardian status probe -> observed ready nil",
				"probe_guardian_status = handle nil",
			})
		end)
	end)
end)





helpers.describe("lease controller guardian probe cancellation", function()
	helpers.it("retries the native termination until it is accepted", function()
		Rig.run_ready(function(rig, controller)
			local handle = controller.probe_guardian_status(rig:client("observed"))
			rig.terminate_answers = { false, "nothing", "pending" }
			rig:forget()
			for _ = 1, 3 do helpers.assert_eq(handle.terminate(), false) end
			rig:expect("each refused attempt is retried", { "terminate 1", "terminate 1", "terminate 1" })
			helpers.assert_eq(handle.terminate(), true)
			helpers.assert_eq(handle.terminate(), true)
			rig:expect("an accepted one is not", { "terminate 1" })
			rig.tasks[1].exit(0, "ready\n", "")
			rig:status()
			rig:expect("a canceled probe never answers", { "status idle phase=idle" })
		end)
	end)

	helpers.it("answers whether a probe can be canceled at all", function()
		Rig.run_ready(function(rig, controller)
			rig.shape_handle = function(handle) handle.terminate = nil end
			helpers.assert_eq(controller.probe_guardian_status(function() end).terminate(), false)
		end)
		Rig.run_ready(function(rig, controller)
			local handle = controller.probe_guardian_status(function() end)
			rig.tasks[1].exit(0, "ready\n", "")
			rig:forget()
			helpers.assert_eq(handle.terminate(), true)
			rig:expect("a settled probe has nothing to terminate", {})
		end)
	end)

	helpers.it("invalidates only its own observation, once", function()
		Rig.run_ready(function(rig, controller)
			local older = controller.probe_guardian_status(rig:client("older"))
			controller.probe_guardian_status(rig:client("newer"))
			older.terminate()
			rig:forget()
			rig.tasks[2].exit(0, "ready\n", "")
			rig:expect("the newer one still answers", {
				"guardian status probe -> newer ready nil",
			})
		end)
		Rig.run_ready(function(rig, controller)
			local canceled = controller.probe_guardian_status(rig:client("canceled"))
			rig.terminate_answers = { false }
			canceled.terminate()
			controller.probe_guardian_status(rig:client("next"))
			canceled.terminate()
			rig:forget()
			rig.tasks[2].exit(0, "ready\n", "")
			rig:expect("a retried cancellation spares the next observation", {
				"guardian status probe -> next ready nil",
			})
		end)
	end)
end)





helpers.describe("lease controller guardian registration", function()
	helpers.it("settles the registration with its status and note", function()
		for _, case in ipairs({
			{ "ready\n", "ready", nil }, { "requires_approval\n", "requires_approval", nil },
			{ "ready\ndeveloper_adhoc_legacy_only\n", "ready", "developer_adhoc_legacy_only" },
			{ "unavailable\ndeveloper_adhoc_reset_deferred\n", "unavailable", "developer_adhoc_reset_deferred" },
			{ "requires_approval\ndeveloper_adhoc_reset_refused\n", "requires_approval",
				"developer_adhoc_reset_refused" },
		}) do
			Rig.run_ready(function(rig, controller)
				rig:call("register_guardian", rig:client("registered"))
				rig.tasks[1].exit(0, case[1], "")
				rig:expect("registration answered " .. case[1], {
					"info | Registering", "spawn 1 /helper --register-remap-guardian", "register_guardian = handle nil",
					case[3] and "info | " .. case[2] .. " | (" .. case[3] .. ")" or "info | answered '" .. case[2] .. "'.",
					"guardian registration -> registered " .. case[2] .. " nil",
				})
				rig:call("guardian_registration_note")
				rig:call("guardian_registration_required")
				rig:expect("the lifecycle remembers " .. case[1], {
					"guardian_registration_note = " .. tostring(case[3]) .. " " .. case[2],
					"guardian_registration_required = false",
				})
				controller.probe_guardian_status(function() end)
				rig.tasks[2].exit(0, "unavailable\n", "")
				local _, status = controller.guardian_registration_note()
				helpers.assert_eq(status, case[2], "a later probe does not rewrite the registration's answer")
			end)
		end
	end)

	helpers.it("leaves the registration due after an answer it does not know", function()
		local longest = "requires_approval\ndeveloper_adhoc_reset_deferred\n"
		for _, stdout in ipairs({
			"ready\nunknown_note\n", "opened\ndeveloper_adhoc_legacy_only\n", "ready\ndeveloper_adhoc_legacy_only",
			"ready\nready\n", "opened\n", string.rep("x", 64) .. "\n", longest .. string.rep("x", 40),
		}) do
			Rig.run_ready(function(rig)
				rig:call("register_guardian", rig:client("registered"))
				rig:forget()
				rig.tasks[1].exit(0, stdout, "why")
				rig:call("guardian_registration_note")
				rig:call("guardian_registration_required")
				rig:status()
				rig:expect("no registration from " .. stdout, {
					"guardian registration -> registered nil guardian registration failed (exit 0): why",
					"guardian_registration_note = nil nil", "guardian_registration_required = true",
					"status idle phase=idle",
				})
			end)
		end
	end)
end)





helpers.describe("lease controller guardian registration ownership", function()
	helpers.it("refuses an unregistration until every registration process is gone", function()
		for _, case in ipairs({
			{ "running", function() end, true }, { "canceled", function(_, handle) handle.terminate() end, true },
			{ "exited", function(rig) rig.tasks[1].exit(9, "", "") end, false },
			{ "reported gone", function(rig) rig.tasks[1].settle() end, false },
		}) do
			Rig.run_ready(function(rig, controller)
				local handle = controller.register_guardian(function() end)
				case[2](rig, handle)
				rig:forget()
				rig:call("unregister_guardian", rig:client("removed"))
				rig:expect("a registration that is " .. case[1], case[3] and {
					"lease.unregister_guardian -> removed false guardian-owner-busy", "unregister_guardian = false",
				} or { "spawn 2 /helper --unregister-remap-guardian", "unregister_guardian = true" })
			end)
		end
	end)

	helpers.it("keeps a registration that did not start only while its process may exist", function()
		for _, case in ipairs({
			{ "refused by the helper", function(rig) rig.helper_error = "inode changed" end, false },
			{ "refused and gone", function(rig)
				rig.start_answers = { function() rig.tasks[1].settled = true; return false end }
			end, false },
			{ "refused but not gone", function(rig) rig.start_answers = { false } end, true },
			{ "refused by a task that cannot tell", function(rig)
				rig.shape_handle = function(handle) handle.isSettled, handle.onSettled = nil, nil end
				rig.start_answers = { false }
			end, true },
		}) do
			Rig.run_ready(function(rig, controller)
				case[2](rig)
				helpers.assert_nil((controller.register_guardian(function() end)))
				rig.helper_error, rig.shape_handle = nil, nil
				rig:forget()
				rig:call("unregister_guardian", rig:client("removed"))
				helpers.assert_eq(rig.trace[1].text, case[3]
					and "lease.unregister_guardian -> removed false guardian-owner-busy"
					or "spawn " .. #rig.tasks .. " /helper --unregister-remap-guardian", "a registration " .. case[1])
			end)
		end
	end)
end)
