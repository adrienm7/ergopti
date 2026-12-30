--- common/shortcuts/engine/workflows/runner.lua

--- ==============================================================================
--- MODULE: User Workflow Runner (Shared)
--- DESCRIPTION:
--- Drives the shared interpreter for the macOS and Linux drivers: each effect
--- goes to the driver's adapter with the deadline of the timing registry, its
--- answer feeds the next step, and the outcome reaches the driver once. A
--- workflow never runs twice at a time, and abort() stops a run at once.
---
--- FEATURES & RATIONALE:
--- 1. Every deadline comes from [workflows] of the timing registry; a late
---    answer, after its deadline or after an abort, is ignored, so a slow OS
---    call can never resume a stopped workflow.
--- 2. A trampoline: an adapter may answer synchronously (a clipboard read)
---    without growing the stack with the number of steps.
--- 3. The shell approval of an imported workflow is read through the
---    driver's approval port, keyed by the workflow id and bound to its shell
---    digest; only the editor writes one.
--- 4. The driver owns every OS effect, the confirmation dialog, the notice
---    and the step highlight; this module owns none of them.
--- 5. A port that raises fails its step: the workflow ends with its notice
---    and can start again, instead of running until Escape.
--- ==============================================================================

local Interpreter = require("shortcuts.engine.workflows.interpreter")
local Logger = require("core.logger.engine.shim")
local Timings = require("core.timing.engine.timings")

local M = {}

local LOG = "workflows"

--- The registry deadlines steps.json names, and the wait-for poll interval.
--- @return table
function M.registry_timeouts()
	return {
		step_timeout_ms = Timings.ms("workflows", "step_timeout_ms"),
		screen_step_timeout_ms = Timings.ms("workflows", "screen_step_timeout_ms"),
		shell_timeout_ms = Timings.ms("workflows", "shell_timeout_ms"),
		wait_max_ms = Timings.ms("workflows", "wait_max_ms"),
		wait_for_poll_ms = Timings.ms("workflows", "wait_for_poll_ms"),
	}
end

--- Builds one driver's runner.
--- @param ports table {
---   catalogue = decoded steps.json,
---   timeouts = table|nil the registry deadlines (default registry_timeouts()),
---   after = function(ms, fn) -> cancel function: one timer,
---   perform = function(effect, done, workflow): run one effect; done({ ok, value, reason }) once,
---   cancel = function(effect): stop a pending effect (abort or deadline), optional,
---   approvals = { get = function(id) -> digest|nil },
---   on_step = function(workflow, effect): a step starts (the editor's highlight), optional,
---   on_end = function(workflow, outcome): the run ended (notice on failure). }
--- @return table runner { start, abort, abort_all, is_running }
function M.new(ports)
	assert(type(ports) == "table", "a workflow runner needs its ports")
	for _, name in ipairs({ "after", "perform", "on_end" }) do
		assert(type(ports[name]) == "function", "a workflow runner needs the port " .. name)
	end
	assert(type(ports.catalogue) == "table", "a workflow runner needs the step catalogue")
	assert(type(ports.approvals) == "table" and type(ports.approvals.get) == "function",
		"a workflow runner needs the approval store")
	local timeouts = ports.timeouts or M.registry_timeouts()
	local running = {}
	local runner = {}

	local function finish(state, outcome)
		if state.cancel_timer then state.cancel_timer(); state.cancel_timer = nil end
		running[state.workflow.id] = nil
		if outcome.op == "done" then
			Logger.success(LOG, "Workflow %s finished.", state.workflow.id)
		elseif outcome.op == "aborted" then
			Logger.info(LOG, "Workflow %s stopped at step %s.", state.workflow.id, tostring(outcome.path))
		else
			Logger.warn(LOG, "Workflow %s failed at step %s (%s): %s.", state.workflow.id,
				tostring(outcome.path), tostring(outcome.kind), tostring(outcome.reason))
		end
		ports.on_end(state.workflow, outcome)
	end

	--- Stops the pending effect; one that cannot be stopped never holds the run.
	local function stop_effect(state)
		if not ports.cancel or not state.effect then return end
		local stopped, detail = pcall(ports.cancel, state.effect)
		if not stopped then
			Logger.error(LOG, "The pending effect of workflow %s could not be stopped: %s.", state.workflow.id,
				tostring(detail))
		end
	end

	local function drive(state)
		if state.driving then state.again = true; return end
		state.driving = true
		repeat
			state.again = false
			if running[state.workflow.id] ~= state then break end
			local effect = state.run.next()
			if effect.op == "done" or effect.op == "failed" or effect.op == "aborted" then
				finish(state, effect)
				break
			end
			if effect.op == "wait_for" then effect.poll_ms = timeouts.wait_for_poll_ms end
			state.token = state.token + 1
			state.effect = effect
			local token = state.token
			local function answer(result)
				if state.token ~= token or running[state.workflow.id] ~= state then return end
				state.token = state.token + 1
				if state.cancel_timer then state.cancel_timer(); state.cancel_timer = nil end
				state.run.complete(type(result) == "table" and result or { ok = false })
				drive(state)
			end
			local performed, detail = pcall(function()
				if effect.deadline_ms then
					state.cancel_timer = ports.after(effect.deadline_ms, function()
						if state.token ~= token or running[state.workflow.id] ~= state then return end
						state.cancel_timer = nil
						-- Spent before the cancel: a port that answers while it stops is late.
						state.token = state.token + 1
						stop_effect(state)
						state.run.complete({ ok = false, reason = "timeout" })
						drive(state)
					end)
				end
				if ports.on_step then ports.on_step(state.workflow, effect) end
				-- The listener may have stopped the run, or its deadline may have passed:
				-- its step is not performed, and the loop still reads the run's outcome.
				if state.token == token then ports.perform(effect, answer, state.workflow) end
			end)
			if not performed then
				Logger.error(LOG, "Workflow %s raised at step %s: %s.", state.workflow.id, tostring(effect.path),
					tostring(detail))
				answer(nil)
			end
		until not state.again
		state.driving = false
	end

	--- Starts a workflow unless it is already running.
	--- @param workflow table A valid workflow.
	--- @return boolean started
	--- @return string|nil reason "already_running".
	function runner.start(workflow)
		assert(type(workflow) == "table" and type(workflow.id) == "string", "a workflow run needs a workflow")
		if running[workflow.id] then
			Logger.info(LOG, "Workflow %s is already running; the new trigger is ignored.", workflow.id)
			return false, "already_running"
		end
		Logger.start(LOG, "Running workflow %s…", workflow.id)
		local state = {
			workflow = workflow, token = 0,
			run = Interpreter.new({ workflow = workflow, catalogue = ports.catalogue, timeouts = timeouts,
				approved_digest = ports.approvals.get(workflow.id) }),
		}
		running[workflow.id] = state
		drive(state)
		return true
	end

	--- Stops one running workflow at once.
	--- @param id string
	--- @return boolean Whether a run was stopped.
	function runner.abort(id)
		local state = running[id]
		if not state then return false end
		state.token = state.token + 1
		stop_effect(state)
		state.run.abort()
		state.driving = false
		drive(state)
		return true
	end

	--- Stops every running workflow (Escape, the emergency stop).
	--- @return integer How many runs were stopped.
	function runner.abort_all()
		local ids = require("core.text.engine.table_util").sorted_keys(running)
		for _, id in ipairs(ids) do runner.abort(id) end
		return #ids
	end

	--- @param id string|nil One workflow, or any when nil.
	--- @return boolean
	function runner.is_running(id)
		if id == nil then return next(running) ~= nil end
		return running[id] ~= nil
	end

	return runner
end

return M
