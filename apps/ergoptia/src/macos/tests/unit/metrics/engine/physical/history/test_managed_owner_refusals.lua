--- tests/unit/metrics/engine/physical/history/test_managed_owner_refusals.lua

--- How the managed owner prepares, starts, denies and reports a refusal once.
local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

--- Starts the manager with acceptable options and fails loudly otherwise.
local function start(manager)
	helpers.assert_eq(manager.start(world.options()), true)
end

helpers.describe("managed history preparation", function()
	helpers.it("names why the capture owner or its binding refused", function()
		for _, case in ipairs({
			{ { init = false }, "physical_history_capture_already_initialized" },
			{ { init_raises = true }, "physical_history_capture_initialization_failed" },
		}) do
			world.managed(function(w, manager)
				helpers.assert_eq(manager, nil)
				helpers.assert_eq(w.reason, case[2])
			end, function(w) for name, value in pairs(case[1]) do w.answers[name] = value end end)
		end
		world.managed(function(w, manager)
			helpers.assert_eq(manager, nil)
			helpers.assert_eq(w.reason, "physical_history_managed_binding_refused")
		end, function(w) w.source = nil end)
	end)

	helpers.it("refuses prepared media ports it does not know", function()
		local ports = { resolve = print, is_known = print, emit = print, emit_release = print, extra = print }
		world.run(function(w)
			w.answers.media = ports
			local manager, reason = w.adapter.prepare_managed_metrics(32, w.refused)
			helpers.assert_eq(manager, nil)
			helpers.assert_eq(reason, "physical_history_media_preparation_failed")
			ports.extra = nil
			helpers.assert_eq(type(w.adapter.prepare_managed_metrics(32, w.refused)), "table")
			helpers.assert_true(rawequal(w.ports.media.emit, print))
		end)
	end)
end)

helpers.describe("managed history start", function()
	helpers.it("hands the source its own copy of every start option", function()
		world.managed(function(w, manager)
			local options = world.options()
			helpers.assert_eq(manager.start(options), true)
			helpers.assert_eq(w.starts[1], options)
			helpers.assert_eq(rawequal(w.starts[1].arguments, options.arguments), false)
			helpers.assert_eq(w.refusals, {})
		end)
	end)

	helpers.it("refuses options carrying behaviour, and says so once", function()
		for index, options in ipairs({ setmetatable(world.options(), {}), "options",
			{ executable = "/owned/capture" } }) do
			world.managed(function(w, manager)
				helpers.assert_eq(manager.start(options), false, tostring(index))
				helpers.assert_eq(#w.starts, 0)
				helpers.assert_eq(w.refusals, { "physical_history_policy_refused" }, tostring(index))
				helpers.assert_eq(manager.status().state, "retired")
			end)
		end
	end)

	helpers.it("reports a source that refused to start", function()
		world.managed(function(w, manager)
			w.answers.start = false
			local accepted, reason = manager.start(world.options())
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "physical_history_managed_start_refused")
			helpers.assert_eq(w.refusals, { "physical_history_managed_start_refused" })
			helpers.assert_eq(manager.status().reason, "physical_history_managed_start_refused")
		end)
	end)

	helpers.it("refuses a second start and a start after stop", function()
		world.managed(function(w, manager)
			start(manager)
			helpers.assert_eq(manager.start(world.options()), false)
			manager.stop()
			local accepted, reason = manager.start(world.options())
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "physical_history_manager_stopped")
			helpers.assert_eq(#w.starts, 1)
		end)
	end)
end)

helpers.describe("managed history refusal and stop observers", function()
	helpers.it("shows a stopping owner that is not yet retired while it reports", function()
		world.managed(function(w, manager)
			local seen
			w.hooks.refused = function()
				seen = { retired = manager.retired(), lease = manager.lease().status().state }
			end
			w.answers.stop_lease = false
			start(manager)
			w.answers.capture_ready = false
			w.ports.clock_ready(world.TIMEBASE)
			w.ports.baseline_ready()
			helpers.assert_eq(seen, { retired = false, lease = "stopping" })
			helpers.assert_eq(#w.refusals, 1)
		end)
	end)

	helpers.it("lets a refusal observer stop the lease without stopping the policy twice", function()
		world.managed(function(w, manager)
			w.hooks.refused = function() manager.lease().stop() end
			start(manager)
			w.ports.on_verdict(nil)
			helpers.assert_eq(w.policy_stops, 1)
		end)
	end)

	helpers.it("tells the stop observer once, after a refusal as after a plain stop", function()
		for _, refused in ipairs({ false, true }) do
			world.managed(function(w, manager)
				if refused then w.answers.start = false end
				manager.start(world.options())
				local heard = 0
				local function observe() heard = heard + 1 end
				helpers.assert_eq(manager.stop(observe), true)
				world.fire(w, 0)
				helpers.assert_eq(manager.retired(), true)
				helpers.assert_eq(heard, 1, tostring(refused))
				helpers.assert_eq(manager.stop(observe), true)
				helpers.assert_eq(manager.stop(function() end), false)
				helpers.assert_eq(heard, 1)
				helpers.assert_eq(manager.status().state, "retired")
			end)
		end
	end)

end)
