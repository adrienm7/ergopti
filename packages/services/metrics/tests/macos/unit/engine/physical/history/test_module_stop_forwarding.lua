--- tests/unit/metrics/engine/physical/history/test_module_stop_forwarding.lua

--- ==============================================================================
--- MODULE: Stopping The History Through Its Module (macOS)
--- DESCRIPTION:
--- The driver stops the physical history through the module and quits only when
--- it is told the history is gone. These cases state that the observer is told
--- once and only then, and that nothing prepares the history a second time.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

local COORDINATOR = "metrics.engine.capture.physical_history_coordinator"
local SCHEDULER = "core.events.timer_scheduler"
local ALREADY = "physical_history_session_already_initialized"

--- Stops a bound session with an observer while its capture is still settling.
--- @return table heard One entry per notification
local function stop_pending(w)
	local heard = {}
	world.bound(w)
	w.answers.stop_pending = true
	helpers.assert_eq(w.adapter.stop(function(value) heard[#heard + 1] = value end), true)
	return heard
end

helpers.describe("the module's stop observer", function()
	helpers.it("is still told after a later stop that names none", function()
		world.legacy(function(w)
			local heard = stop_pending(w)
			helpers.assert_eq(w.adapter.stop(), true)
			w.capture_settled = true
			w.native_observer(true)
			world.fire(w, 0)
			helpers.assert_eq(heard, { true })
		end)
	end)

	helpers.it("is not told while the timer that carries the news is still armed", function()
		world.legacy(function(w)
			local heard = stop_pending(w)
			w.capture_settled = true
			w.native_observer(true)
			helpers.assert_eq(w.adapter.retired(), false)
			helpers.assert_eq(heard, {})
			world.fire(w, 0)
			helpers.assert_eq(heard, { true })
			helpers.assert_eq(w.adapter.retired(), true)
		end)
	end)

	helpers.it("is never told by a timer nothing can prove settled", function()
		world.legacy(function(w)
			package.loaded[SCHEDULER].after = function() return nil end
			local heard = stop_pending(w)
			w.capture_settled = true
			w.native_observer(true)
			helpers.assert_eq(w.refusals, { "physical_history_retirement_signal_refused" })
			helpers.assert_eq(w.adapter.retired(), false)
			helpers.assert_eq(heard, {})
		end)
	end)

	helpers.it("waits again when the news came before the end", function()
		world.legacy(function(w)
			local heard = stop_pending(w)
			w.native_observer(true)
			world.fire(w, 0)
			helpers.assert_eq(heard, {})
			w.capture_settled = true
			w.native_observer(true)
			world.fire(w, 0)
			helpers.assert_eq(heard, { true })
		end)
	end)
end)

helpers.describe("the module's stop without an observer", function()
	helpers.it("asks the capture for no announcement and arms no timer", function()
		world.legacy(function(w)
			world.bound(w)
			helpers.assert_eq(w.adapter.stop(), true)
			helpers.assert_eq(w.native_observer, nil)
			helpers.assert_eq(#w.timers, 0)
			helpers.assert_eq(w.adapter.retired(), true)
		end)
	end)

	helpers.it("says no when the session could not be stopped", function()
		world.legacy(function(w)
			local new = package.loaded[COORDINATOR].new
			package.loaded[COORDINATOR].new = function(...)
				local coordinator = new(...)
				coordinator.stop = function() error("coordinator broke") end
				return coordinator
			end
			world.bound(w)
			helpers.assert_eq(w.adapter.stop(), false)
		end)
	end)

	helpers.it("sees the retirement of a session its owner stopped directly", function()
		world.legacy(function(w, session)
			world.bound(w)
			helpers.assert_eq(w.adapter.retired(), false)
			session.stop()
			helpers.assert_eq(w.adapter.retired(), true)
		end)
	end)
end)

helpers.describe("the preparation of the managed history", function()
	helpers.it("needs someone to tell about a refusal", function()
		world.run(function(w)
			helpers.assert_eq(pcall(w.adapter.init, 32, nil), false)
			helpers.assert_eq(w.ports, nil)
			helpers.assert_eq(type(w.adapter.init(32, w.refused)), "table")
		end)
	end)

	helpers.it("happens once", function()
		world.managed(function(w)
			helpers.assert_eq({ w.adapter.init(32, w.refused, { managed = true }) }, { nil, ALREADY })
			helpers.assert_eq({ w.adapter.init(32, w.refused) }, { nil, ALREADY })
		end)
	end)

	helpers.it("is refused to a caller that is already preparing it", function()
		for _, stage in ipairs({ "media", "capture" }) do
			world.run(function(w)
				local nested
				local function reenter() nested = nested or { w.adapter.init(32, w.refused) } end
				local capture = package.loaded["metrics.engine.capture.physical_capture"]
				local init = capture.init
				capture.init = function(...)
					if stage == "capture" then reenter() end
					return init(...)
				end
				local ports = { resolve = print, is_known = print, emit = print, emit_release = print }
				local manager = w.adapter.init(32, w.refused, { managed = true }, function()
					if stage == "media" then reenter() end
					return ports
				end)
				helpers.assert_eq(type(manager), "table", stage)
				helpers.assert_eq(nested, { nil, ALREADY }, stage)
			end)
		end
	end)

	helpers.it("stays closed after a native initializer raised, and open after one that declined", function()
		world.managed(function(w)
			w.answers.init_raises = false
			helpers.assert_eq({ w.adapter.init(32, w.refused, { managed = true }) }, { nil, ALREADY })
		end, function(w) w.answers.init_raises = true end)
		world.managed(function(w)
			w.answers.init = true
			helpers.assert_eq(type(w.adapter.init(32, w.refused, { managed = true })), "table")
		end, function(w) w.answers.init = false end)
	end)
end)

helpers.describe("a managed history that cannot be prepared", function()
	helpers.it("names a capture that cannot be managed", function()
		world.managed(function(w, manager)
			helpers.assert_eq(manager, nil)
			helpers.assert_eq(w.reason, "physical_history_managed_unavailable")
			helpers.assert_eq(w.ports, nil)
		end, function() package.loaded["metrics.engine.capture.physical_capture"].bind_managed_source = nil end)
	end)

	helpers.it("refuses media ports that carry behavior of their own", function()
		local ports = { resolve = print, is_known = print, emit = print, emit_release = print }
		world.run(function(w)
			w.answers.media = setmetatable(ports, {})
			local manager, reason = w.adapter.prepare_managed_metrics(32, w.refused)
			helpers.assert_eq({ manager, reason }, { nil, "physical_history_media_preparation_failed" })
		end)
	end)

	helpers.it("rejects a source that has no identity", function()
		world.run(function(w)
			w.source.identity = function() return nil end
			helpers.assert_eq(pcall(w.adapter.init, 32, w.refused, { managed = true }), false)
		end)
	end)

	helpers.it("survives a verdict that arrives before it is ready, and starts nothing", function()
		local answered
		world.managed(function(w, manager)
			helpers.assert_eq(answered, false)
			helpers.assert_eq(w.refusals, { "physical_history_verdict_refused" })
			helpers.assert_eq(manager.start(world.options()), false)
			helpers.assert_eq(#w.starts, 0)
		end, function()
			local capture = package.loaded["metrics.engine.capture.physical_capture"]
			local init = capture.init
			capture.init = function(ports)
				answered = ports.on_verdict({ reason = "lost" })
				return init(ports)
			end
		end)
	end)
end)
