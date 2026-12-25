--- tests/unit/ai/engine/runtime/test_runtime_repair_handoff_mutation.lua

--- ==============================================================================
--- MODULE: Runtime Repair Readiness and Handoff Boundaries
--- DESCRIPTION:
--- Pins the readiness retry arithmetic and the writer acknowledgment of the
--- shared runtime repair.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.ai.engine.runtime.repair_world")

local ORIGIN = World.ORIGIN
local TIMEOUT = World.TIMEOUT
local POLL = World.POLL
local world = World.world
local refused = World.refused





-- ============================
-- ============================
-- ======= 1/ Readiness =======
-- ============================
-- ============================

local function probing()
	local w = world()
	w:start()
	return w
end

helpers.describe("runtime repair — readiness retries", function()
	helpers.it("waits one poll interval, then probes when exactly elapsed", function()
		local w = probing()
		w:last("probe"):answer({ ok = false })
		helpers.assert_eq(w:last("retry").ms, POLL)
		w.now = POLL - 1
		w:last("retry"):answer(true)
		helpers.assert_eq(w:count("probe"), 1)
		helpers.assert_eq(w:last("retry").ms, 1)
		w.now = POLL
		w:last("retry"):answer(true)
		helpers.assert_eq(w:count("probe"), 2)
	end)

	helpers.it("clamps the wait to the remaining budget", function()
		local w = probing()
		w.now = TIMEOUT - 1
		w:last("probe"):answer({ ok = false })
		helpers.assert_eq(w:last("retry").ms, 1)
	end)

	helpers.it("rearms only the shortfall of a wait shorter than the poll interval", function()
		local w = probing()
		w.now = TIMEOUT - 10
		w:last("probe"):answer({ ok = false })
		helpers.assert_eq(w:last("retry").ms, 10)
		w:last("retry"):answer(true)
		helpers.assert_eq(w:last("retry").ms, 10)
	end)

	helpers.it("requires the runtime identity even while the source holds", function()
		local w = probing()
		w.runtime_source = false
		w:ready()
		refused(w, "runtime_service_unavailable")
		helpers.assert_nil(w.seen.publish)
	end)

	helpers.it("refuses a retry timer that closed without delivering", function()
		local w = probing()
		w:last("probe"):answer({ ok = false })
		w:last("retry"):close()
		refused(w, "runtime_retry_refused")
	end)

	helpers.it("a delivered probe without receipt is retried, an unclosed one waits", function()
		local w = probing()
		w:last("probe").done({ ok = true, status = 200, body = '{"version":"1"}' })
		helpers.assert_nil(w.request.result)
		helpers.assert_eq(w:count("retry"), 0)
		local silent = probing()
		silent:last("probe"):close()
		helpers.assert_eq(silent:count("retry"), 1)
	end)

	helpers.it("arms no retry when the deadline passes while the service is checked", function()
		local w = probing()
		w.on_is_running = function() w.now = TIMEOUT end
		w:last("probe"):answer({ ok = false })
		refused(w, "bootstrap_timeout")
		helpers.assert_eq(w:count("retry"), 0)
	end)

	helpers.it("names a clock stepping back while the service is checked", function()
		local w = probing()
		w.now = 10
		w.on_is_running = function() w.now = 5 end
		w:last("probe"):answer({ ok = false })
		refused(w, "bootstrap_clock_invalid")
		helpers.assert_eq(w:count("retry"), 0)
	end)
end)

helpers.describe("runtime repair — probes settling during a retry", function()
	helpers.it("observes a probe that settles while the retry is being pumped", function()
		local w = probing()
		w:last("probe"):answer({ ok = false })
		w.shape = { probe = function(op)
			op.done({ ok = true, status = 200, body = '{"version":"1"}' })
			op.closed = true
			op.on_settled = function(_, fn) fn() return true end
			return op
		end }
		w.now = POLL
		w:last("retry"):answer(true)
		helpers.assert_not_nil(w.request.result, "no further event is needed")
		helpers.assert_eq(w.request.result.ok, true)
	end)

	helpers.it("refuses a service that stopped running during the probe", function()
		local w = probing()
		w:last("service").exited = true
		w:ready()
		refused(w, "runtime_service_unavailable")
	end)

	helpers.it("expires with the budget's own reason", function()
		local w = probing()
		w:last("master"):answer(true)
		refused(w, "bootstrap_timeout")
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Writer Handoff =======
-- =================================
-- =================================

local function published(publish, options)
	options = options or {}
	options.publish = publish
	local w = world(options)
	w:start()
	w:ready()
	return w
end

helpers.describe("runtime repair — writer acknowledgment", function()
	helpers.it("publishes the exact success receipt", function()
		local w = world()
		w:running()
		local result = w.request.result
		helpers.assert_eq(result.installed, false)
		helpers.assert_eq(result.origin, ORIGIN)
		helpers.assert_eq(result.model_installed, false)
		helpers.assert_true(w.seen.publish == w.snapshot)
		helpers.assert_true(w.seen.capture[1] == w.proof)
		helpers.assert_true(w.seen.capture[2] == w.snapshot)
		helpers.assert_true(w.seen.capture[3] == w.runtime)
		helpers.assert_eq(w.seen.capture[4], ORIGIN)
		helpers.assert_nil(w.compensations)
	end)

	helpers.it("requires the writer to answer exactly true after an acknowledgment", function()
		local accepted
		local w = published(function(accept) accepted = accept({}) return 1 end, { restored = true })
		helpers.assert_eq(accepted, true)
		refused(w, "runtime_writer_unacknowledged_restored")
		helpers.assert_eq(w.compensations, 1)
		helpers.assert_true(w.seen.compensate == w.snapshot)
		helpers.assert_eq(w.controller:app_status(), "absent")
	end)

	helpers.it("names a partial restoration unless compensation answers exactly true", function()
		for _, restored in ipairs({ false, 1 }) do
			local w = published(function() return true end, { restored = restored })
			refused(w, "runtime_writer_unacknowledged_partial")
		end
	end)

	helpers.it("treats a throwing writer as unacknowledged", function()
		local w = published(function(accept) accept({}) error("writer") end, { restored = true })
		refused(w, "runtime_writer_unacknowledged_restored")
	end)

	helpers.it("acknowledges exactly once", function()
		local first, second
		local w = published(function(accept)
			first, second = accept({}), accept({})
			return true
		end)
		helpers.assert_eq(first, true)
		helpers.assert_eq(second, false)
		helpers.assert_eq(w.request.result.ok, true)
	end)

	helpers.it("refuses a reentrant acknowledgment while the first is captured", function()
		local nested
		local w = world()
		w.on_capture = function()
			w.on_capture = nil
			nested = w.accept({})
		end
		w:running()
		helpers.assert_eq(nested, false)
	end)

	helpers.it("refuses an empty, false or throwing capture", function()
		for _, case in ipairs({ { capture_answer = false }, { on_capture = function() error("x") end },
			{ publish = function(accept) accept(nil) return true end } }) do
			case.restored = true
			local w = world(case)
			w:start()
			w:ready()
			refused(w, "runtime_writer_unacknowledged_restored")
		end
	end)
end)

helpers.describe("runtime repair — late or drifted acknowledgment", function()
	helpers.it("answers false to an acknowledgment past the deadline", function()
		local answer
		local w = world({ restored = true })
		w.publish = function(accept)
			w.now = TIMEOUT
			answer = accept({})
			return true
		end
		w:start()
		w:ready()
		helpers.assert_eq(answer, false)
		helpers.assert_eq(w.request.result.ok, false)
		helpers.assert_nil(w.seen.capture, "an expired ticket captures nothing")
	end)

	helpers.it("answers false to an acknowledgment whose capture drifts the runtime or service", function()
		for _, drift in ipairs({ function(w) w.runtime_source = false end,
			function(w) w:last("service").exited = true end }) do
			local answer
			local w = world({ restored = true })
			w.on_capture = function() drift(w) end
			w.publish = function(accept) answer = accept({}) return true end
			w:start()
			w:ready()
			helpers.assert_eq(answer, false)
			helpers.assert_eq(w.request.result.ok, false)
		end
	end)

	helpers.it("names a runtime drift seen after waiting for the master timer", function()
		local w = world()
		w.hold.master = true
		w:start()
		w:ready()
		w.runtime_source = false
		w:last("master"):close()
		refused(w, "runtime_source_changed")
		helpers.assert_nil(w.seen.publish)
	end)

	helpers.it("retires the bootstrap ticket once the application is acknowledged", function()
		local w = world()
		w:running()
		local budget = w.seen.probe[2]
		helpers.assert_eq(budget.current(), false)
		helpers.assert_nil(budget.reason(), "completion is not a cancellation")
	end)

	helpers.it("is not disturbed by a cleanup retry issued from inside the writer", function()
		local w = world()
		w.publish = function(accept)
			w.source = false
			helpers.assert_eq(w.request:retry_cleanup(), false)
			return accept(w.proof)
		end
		w:start()
		w:ready()
		helpers.assert_eq(w.request.result.ok, true)
	end)

	helpers.it("lets a retry cancel the service left by a refused writer", function()
		local w = world({ restored = true })
		w.hold.service = true
		w.publish = function() return true end
		w:start()
		w:ready()
		refused(w, "runtime_writer_unacknowledged_restored")
		local cancels = w:last("service").cancels
		helpers.assert_eq(w.request:retry_cleanup(), false)
		helpers.assert_true(w:last("service").cancels > cancels)
		w:last("service"):close()
		helpers.assert_eq(w.request:is_settled(), true)
	end)
end)

helpers.describe("runtime repair — writer and master timer ordering", function()
	helpers.it("never calls the writer when retiring the ticket drifts the source", function()
		local w
		w = world({ shape = { master = function(op)
			local cancel = op.cancel
			op.cancel = function(self) w.source = false return cancel(self) end
			return op
		end } })
		w:start()
		w:ready()
		refused(w, "runtime_source_changed")
		helpers.assert_nil(w.seen.publish)
	end)

	helpers.it("waits for the master timer before writing", function()
		local w = world()
		w.hold.master = true
		w:start()
		w:ready()
		helpers.assert_nil(w.seen.publish)
		helpers.assert_eq(w.request:retry_cleanup(), false)
		helpers.assert_nil(w.seen.publish)
		w:last("master"):close()
		helpers.assert_eq(w.request.result.ok, true)
	end)
end)
