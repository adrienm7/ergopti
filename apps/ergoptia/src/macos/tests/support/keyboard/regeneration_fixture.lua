--- tests/support/keyboard/regeneration_fixture.lua

--- ==============================================================================
--- MODULE: Regeneration Fixture
--- DESCRIPTION:
--- Runs one regeneration scenario over the real remap coordinator and hands the
--- test the doubles it stands on, so a case replaces one answer of one port.
---
--- FEATURES & RATIONALE:
--- 1. One Coordinator: the lease, timer and layout doubles are the activation
---    layout fixture's; nothing here models them a second time.
--- 2. Ports By Name: production reads every collaborator through its module
---    table, so a case overrides `ports.lease.status` and nothing else.
--- 3. Guardian Off By Default: a direct Hammerspoon session exports no guardian
---    status, and M.regenerate() then answers its caller synchronously.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_remap = require("tests.support.activation_layout_fixture").with_remap

local M = {}

local GUARDIAN_STATUS_ENV = "ERGOPTI_REMAP_GUARDIAN_STATUS"

-- Modules a case may replace, or whose state must not reach the next test.
local SCENARIO_MODULES = {
	"metrics.engine.perf.phase_stats",
	"shortcuts.engine.sequences",
	"keyboard.engine.runtime.relayed_actions",
	"keyboard.engine.layers.nav_layer",
	"keyboard.adapters.event_tap_gate",
	"gestures.engine.actions",
	"keyboard.adapters.runtime.managed_rule_removal",
}

--- Adds the queries and drivers of one scenario to its observations.
--- @param calls table Observations of the activation layout fixture.
local function add_drivers(calls)
	--- Loses the generation in force, as a worker that dies does.
	function calls.fail_generation()
		local token = calls.current_token
		calls.current_token = nil
		calls.phase, calls.status_token = "failed", nil
		calls.phase_listener("failed", token)
	end

	--- Counts the lines of one level that hold a text.
	--- @param level string Logger method name.
	--- @param text string|nil Exact text to find; every line of the level when nil.
	--- @return integer count
	function calls.log_count(level, text)
		local count = 0
		for _, entry in ipairs(calls.logs) do
			if entry.level == level and (text == nil or entry.message:find(text, 1, true)) then
				count = count + 1
			end
		end
		return count
	end
end

--- Answers a stop as the controller does when no lease is left: at once, and
--- without announcing a phase that did not change.
function M.stop_without_lease(_, on_done)
	if on_done then on_done(true, "stopped") end
	return true
end

--- Loads a bridge that has not started yet.
--- @return table remap
function M.fresh_bridge()
	package.loaded["keyboard.engine"] = nil
	return require("keyboard.engine")
end

--- Starts a bridge.
--- @param remap table Bridge that has not started yet.
--- @return boolean started
function M.start(remap)
	return remap.init({ expand_path = function(path) return path end })
end

--- Records every answer one caller of the coordinator receives.
--- @return function callback fn(ok, reason).
--- @return table answers Ordered { ok, reason } rows.
function M.recorder()
	local answers = {}
	return function(ok, reason)
		answers[#answers + 1] = { ok = ok, reason = reason }
	end, answers
end

--- Fails unless a caller was answered exactly once, with this answer.
--- @param answers table Rows of M.recorder().
--- @param ok boolean Expected result.
--- @param reason string|nil Expected detail.
--- @param context string|nil Case label for the failure message.
function M.assert_answered(answers, ok, reason, context)
	helpers.assert_eq(#answers, 1, (context or "the caller") .. ": answered exactly once")
	helpers.assert_eq(answers[1].ok, ok, context)
	helpers.assert_eq(answers[1].reason, reason, context)
end

--- The layout refresh timers still armed. Recoveries use the other timer port.
--- @param calls table Observations of the scenario.
--- @return table timers Running timers, oldest first.
function M.layout_timers(calls)
	local timers = {}
	for _, timer in ipairs(calls.hs_timers) do
		if timer.running then timers[#timers + 1] = timer end
	end
	return timers
end

--- Counts the rebinds a scenario asks of the shortcuts.
--- @param ports table Doubles of the scenario.
--- @return table seen { rebinds }, updated as the scenario runs.
function M.watch_rebinds(ports)
	local seen = { rebinds = 0 }
	ports.shortcuts.rebind_for_layout = function()
		seen.rebinds = seen.rebinds + 1
		return true
	end
	return seen
end

--- Changes the layout and lets macOS settle it.
--- @param calls table Observations of the scenario.
--- @param layout string|nil New layout, "layout-b" by default.
function M.change_and_settle(calls, layout)
	calls.change_layout(layout or "layout-b")
	local timers = M.layout_timers(calls)
	helpers.assert_eq(#timers, 1, "one layout change owns one timer")
	helpers.assert_true(timers[1]:fire())
end

--- Whether the event still waits for the lease: the next settled phase replays it.
--- @param calls table Observations of the scenario.
--- @return integer replays Timers the settled phase armed.
function M.replays_when_settled(calls)
	helpers.assert_eq(#M.layout_timers(calls), 0, "a kept event owns no timer of its own")
	calls.phase_listener("prepared", calls.status_token)
	return #M.layout_timers(calls)
end

--- Brings the generation a deploy prepared to ACTIVE, as Karabiner would.
--- @param calls table Observations of the scenario.
--- @return string token Exact token of the generation now in force.
function M.acknowledge(calls)
	local token = calls.current_token
	if calls.phase == "starting" then
		helpers.assert_true(calls.deliver_all_ready(token), "the worker must retain its READY callback")
	end
	helpers.assert_true(calls.deliver_resumed(token), "the worker must retain its RESUMED callback")
	helpers.assert_eq(calls.phase, "active")
	return token
end

--- Activates a first generation and forgets how it came to be.
--- @param remap table Real remap coordinator.
--- @param calls table Observations of the scenario.
--- @return string token Exact token of the generation now in force.
function M.activate(remap, calls)
	helpers.assert_true(remap.regenerate(), "the first generation must be accepted")
	local token = M.acknowledge(calls)
	calls.logs = {}
	return token
end

--- Records what the coordinator asks of its own M.regenerate(), and lets each
--- request through: resume, disable, recovery and layout maintenance all enter
--- there, each with the private capability that proves its right.
--- @param remap table Real remap coordinator.
--- @return table requests Ordered { on_done, capability, context, proof } rows.
function M.capture_requests(remap)
	local requests = {}
	local regenerate = remap.regenerate
	remap.regenerate = function(on_done, capability, context, proof)
		requests[#requests + 1] = {
			on_done = on_done, capability = capability, context = context, proof = proof,
		}
		return regenerate(on_done, capability, context, proof)
	end
	return requests
end

--- Serves one module from a loader while a scenario runs, so the test sees when
--- the coordinator loads it.
--- @param name string Dotted module name.
--- @param loader function Returns the module.
--- @param body function Scenario to run.
function M.with_loader(name, loader, body)
	local previous = package.preload[name]
	package.preload[name] = loader
	local ok, err = xpcall(body, debug.traceback)
	package.preload[name] = previous
	if not ok then error(err, 0) end
end

--- Runs one scenario over a freshly initialized coordinator.
--- @param options table|nil Options of the activation layout fixture, plus
---   `guardian_status`, the status the launcher exports (nil: none).
--- @param body function Receives (remap, calls, ports).
function M.with_remap(options, body)
	options = options or {}
	helpers.with_fresh_modules(SCENARIO_MODULES, function()
		with_remap(options, function(remap, calls)
			local fixture_getenv = os.getenv
			-- The activation fixture restores os.getenv, whatever the test does.
			os.getenv = function(name)
				if name == GUARDIAN_STATUS_ENV then return options.guardian_status end
				return fixture_getenv(name)
			end
			add_drivers(calls)
			local logger = package.loaded["core.logger.engine.logger"]
			logger.start = function(_, message, ...)
				calls.logs[#calls.logs + 1] = { level = "start", message = string.format(message, ...) }
			end
			body(remap, calls, {
				lease = package.loaded["keyboard.adapters.karabiner.lease_controller"],
				config = package.loaded["keyboard.engine.runtime.config"],
				generator = package.loaded["keyboard.engine.runtime.generator"],
				lifecycle = package.loaded["keyboard.adapters.karabiner.ke_lifecycle"],
				watchers = package.loaded["keyboard.engine.runtime.watchers"],
				classifier = package.loaded["metrics.adapters.kc_bridge"],
				shortcuts = package.loaded["shortcuts.engine"],
				logger = logger,
				scheduler = package.loaded["core.events.timer_scheduler"],
				rule_removal = package.loaded["keyboard.adapters.runtime.managed_rule_removal"],
				nav_layer = package.loaded["keyboard.engine.layers.nav_layer"],
			})
		end)
	end)
end

return M
