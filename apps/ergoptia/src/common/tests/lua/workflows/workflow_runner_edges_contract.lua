--- common/tests/lua/workflows/workflow_runner_edges_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Runner Edge Contract
--- DESCRIPTION:
--- Holds the shared runner to its promises at the edges, on the macOS and
--- Linux runtimes: what the log says when a run ends, a stale timer or answer,
--- an adapter that answers at once, an abort from inside a step, a driver
--- without the optional ports, and the ports it refuses to start without.
---
--- ROOT CAUSE ENCODED:
--- A timer of an earlier step, or an answer arriving after an abort, must not
--- move a run, and a run that ends must say which step stopped it.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Model = require("shortcuts.engine.workflows.model")
local Timings = require("core.timing.engine.timings")

local M = {}

local RUNNER = "shortcuts.engine.workflows.runner"
local SHIM = "core.logger.engine.shim"

--- A runner module whose log lines are recorded.
--- @return table Runner, table lines "level: text", table tags
local function load_runner()
	local lines, tags = {}, {}
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			tags[#tags + 1] = tag
			lines[#lines + 1] = level .. ": " .. format:format(...)
		end
	end
	local saved_runner, saved_shim = package.loaded[RUNNER], package.loaded[SHIM]
	package.loaded[RUNNER], package.loaded[SHIM] = nil, logger
	local ok, Runner = pcall(require, RUNNER)
	package.loaded[RUNNER], package.loaded[SHIM] = saved_runner, saved_shim
	assert(ok, Runner)
	return Runner, lines, tags
end

--- Builds a runner over recording ports.
--- @param catalogue table
--- @param overrides table|nil Port replacements; false removes a port.
--- @return table runner, table world
local function harness(catalogue, overrides)
	local Runner, lines, tags = load_runner()
	local world = { timers = {}, effects = {}, pending = {}, cancelled = {}, ends = {}, lines = lines,
		tags = tags }
	local ports = {
		catalogue = catalogue,
		timeouts = { step_timeout_ms = 10, screen_step_timeout_ms = 20, shell_timeout_ms = 30,
			wait_max_ms = 600000, wait_for_poll_ms = 5 },
		after = function(ms, fn)
			local timer = { ms = ms, fn = fn, cancels = 0 }
			world.timers[#world.timers + 1] = timer
			return function() timer.cancels = timer.cancels + 1 end
		end,
		perform = function(effect, done)
			world.effects[#world.effects + 1] = effect
			world.pending[#world.pending + 1] = done
		end,
		cancel = function(effect) world.cancelled[#world.cancelled + 1] = effect.path end,
		approvals = { get = function() return nil end },
		on_end = function(workflow, outcome) world.ends[#world.ends + 1] = { id = workflow.id, outcome = outcome } end,
	}
	for key, value in pairs(overrides or {}) do
		if value == false then ports[key] = nil else ports[key] = value end
	end
	world.module = Runner
	return Runner.new(ports), world
end

local function workflow(id, steps) return { id = id, name = "T", origin = "local", steps = steps } end
local function wait(ms) return { kind = "wait", duration_ms = ms or 1 } end
local function notify(text) return { kind = "notify", text = text or "n" } end

--- @param lines table
--- @param wanted string
--- @return boolean
local function logged(lines, wanted)
	for _, line in ipairs(lines) do if line == wanted then return true end end
	return false
end

--- Registers the log and lifecycle checks.
--- @param helpers table Driver test API.
--- @param catalogue table
local function register_log(helpers, catalogue)
	helpers.it("workflows: the log follows a run from its start to its end", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_true(logged(world.lines, "start: Running workflow wf_a…"), table.concat(world.lines, "\n"))
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_true(logged(world.lines, "info: Workflow wf_a is already running; the new trigger is ignored."),
			table.concat(world.lines, "\n"))
		world.pending[1]({ ok = true })
		helpers.assert_true(logged(world.lines, "success: Workflow wf_a finished."), table.concat(world.lines, "\n"))
	end)

	helpers.it("workflows: the log names the step an abort or a failure stopped at", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify(), wait() }))
		world.pending[1]({ ok = true })
		runner.abort("wf_a")
		helpers.assert_true(logged(world.lines, "info: Workflow wf_a stopped at step 2."), table.concat(world.lines, "\n"))
		runner.start(workflow("wf_b", { notify() }))
		world.pending[3]({ ok = false, reason = "step_failed" })
		helpers.assert_true(logged(world.lines, "warn: Workflow wf_b failed at step 1 (notify): step_failed."),
			table.concat(world.lines, "\n"))
		helpers.assert_eq(#world.ends, 2)
		for _, line in ipairs(world.lines) do helpers.assert_nil(line:find("success:", 1, true), line) end
	end)

	helpers.it("workflows: an answer that is not a result fails the step", function()
		for _, answer in ipairs({ { value = nil }, { value = true }, { value = "ok" } }) do
			local runner, world = harness(catalogue)
			runner.start(workflow("wf_a", { notify() }))
			world.pending[1](answer.value)
			helpers.assert_eq(world.ends[1].outcome.op, "failed", tostring(answer.value))
			helpers.assert_eq(world.ends[1].outcome.reason, "step_failed")
		end
	end)

	helpers.it("workflows: an answer releases the deadline of its step", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify(), notify() }))
		helpers.assert_eq(world.timers[1].cancels, 0)
		world.pending[1]({ ok = true })
		helpers.assert_eq(world.timers[1].cancels, 1)
		runner.abort("wf_a")
		helpers.assert_eq(world.timers[2].cancels, 1, "the abort releases the pending deadline")
	end)
end

--- Registers the checks of late timers and answers.
--- @param helpers table Driver test API.
--- @param catalogue table
local function register_late(helpers, catalogue)
	helpers.it("workflows: the deadline of an earlier step, still queued, changes nothing", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify("a"), notify("b"), notify("c") }))
		world.pending[1]({ ok = true })
		world.timers[1].fn()
		helpers.assert_eq(#world.ends, 0)
		helpers.assert_eq(#world.cancelled, 0)
		helpers.assert_eq(#world.effects, 2)
		world.pending[2]({ ok = true })
		helpers.assert_eq(world.effects[3].text, "c")
	end)

	helpers.it("workflows: an earlier answer, repeated, does not move the run on", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify("a"), notify("b"), notify("c") }))
		world.pending[1]({ ok = true })
		world.pending[1]({ ok = false })
		helpers.assert_eq(#world.effects, 2)
		helpers.assert_eq(#world.ends, 0)
	end)

	helpers.it("workflows: an expired step answers nothing more and frees the workflow", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify() }))
		world.timers[1].fn()
		helpers.assert_eq(world.ends[1].outcome.reason, "timeout")
		helpers.assert_eq(runner.is_running("wf_a"), false)
		helpers.assert_eq(world.timers[1].cancels, 0, "a fired timer has nothing left to cancel")
		helpers.assert_eq(runner.start(workflow("wf_a", { notify() })), true)
		world.pending[1]({ ok = true })
		world.timers[1].fn()
		helpers.assert_eq(#world.ends, 1)
		helpers.assert_eq(runner.is_running("wf_a"), true)
	end)

	helpers.it("workflows: each step is announced with its workflow before it is performed", function()
		local order = {}
		local runner = harness(catalogue, {
			on_step = function(flow, effect) order[#order + 1] = "step " .. flow.id .. " " .. effect.path end,
			perform = function(effect, done, flow)
				order[#order + 1] = "perform " .. flow.id .. " " .. effect.path
				done({ ok = true })
			end,
		})
		runner.start(workflow("wf_a", { notify(), notify() }))
		helpers.assert_eq(table.concat(order, ", "), "step wf_a 1, perform wf_a 1, step wf_a 2, perform wf_a 2")
	end)

	helpers.it("workflows: a screen wait is asked to poll at the registry interval", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { { kind = "wait_for", timeout_ms = 100, target = { type = "text", text = "x" } } }))
		helpers.assert_eq(world.effects[1].poll_ms, 5)
		runner.abort("wf_a")
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_nil(world.effects[2].poll_ms)
	end)

	helpers.it("workflows: a step without a deadline arms no timer", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { { kind = "run_action", action = catalogue.workflow_action, parameter = "wf_b" } }))
		helpers.assert_eq(#world.effects, 1)
		helpers.assert_eq(#world.timers, 0)
	end)
end

--- Registers the checks of answers given while the runner is still working.
--- @param helpers table Driver test API.
--- @param catalogue table
local function register_reentrant(helpers, catalogue)
	helpers.it("workflows: a cancel that answers at once never overrides the deadline or the abort", function()
		for _, stop in ipairs({ { how = "timeout", op = "failed" }, { how = "abort", op = "aborted" } }) do
			for _, ok in ipairs({ true, false }) do
				local world, runner
				runner, world = harness(catalogue, { cancel = function() world.pending[1]({ ok = ok }) end })
				runner.start(workflow("wf_a", { notify("a"), notify("never") }))
				if stop.how == "timeout" then world.timers[1].fn() else runner.abort("wf_a") end
				local row = stop.how .. " " .. tostring(ok)
				helpers.assert_eq(#world.effects, 1, row)
				helpers.assert_eq(#world.ends, 1, row)
				helpers.assert_eq(world.ends[1].outcome.op, stop.op, row)
				helpers.assert_eq(world.ends[1].outcome.reason, stop.how == "timeout" and "timeout" or "aborted", row)
			end
		end
	end)

	helpers.it("workflows: an adapter that answers one effect twice is heard once", function()
		local runner, world = harness(catalogue, { perform = function(_, done)
			done({ ok = true })
			done({ ok = false })
		end })
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_eq(#world.ends, 1)
		helpers.assert_eq(world.ends[1].outcome.op, "done")
	end)

	helpers.it("workflows: a released deadline is not released again by a step without one", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify(), { kind = "run_action", action = catalogue.workflow_action,
			parameter = "wf_b" } }))
		world.pending[1]({ ok = true })
		world.pending[2]({ ok = true })
		helpers.assert_eq(#world.ends, 1)
		helpers.assert_eq(world.timers[1].cancels, 1)
	end)

	helpers.it("workflows: the runner logs under the workflows tag", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_eq(world.tags, { "workflows" })
	end)
end

--- Registers the checks of the optional ports.
--- @param helpers table Driver test API.
--- @param catalogue table
local function register_optional(helpers, catalogue)
	helpers.it("workflows: a driver without the cancel and highlight ports still stops", function()
		local runner, world = harness(catalogue, { cancel = false, on_step = false })
		runner.start(workflow("wf_a", { notify() }))
		world.timers[1].fn()
		helpers.assert_eq(world.ends[1].outcome.reason, "timeout")
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_eq(runner.abort("wf_a"), true)
		helpers.assert_eq(world.ends[2].outcome.op, "aborted")
		for _, line in ipairs(world.lines) do helpers.assert_nil(line:find("error:", 1, true), line) end
	end)

	helpers.it("workflows: an effect that stops as asked is no error", function()
		local runner, world = harness(catalogue)
		runner.start(workflow("wf_a", { notify() }))
		runner.abort("wf_a")
		helpers.assert_eq(world.cancelled, { "1" })
		for _, line in ipairs(world.lines) do helpers.assert_nil(line:find("error:", 1, true), line) end
	end)
end

--- Registers the checks of a port that raises.
--- @param helpers table Driver test API.
--- @param catalogue table
local function register_raising(helpers, catalogue)
	helpers.it("workflows: a port that raises fails its step and frees the workflow", function()
		for _, name in ipairs({ "after", "on_step", "perform" }) do
			local raises = true
			local overrides = { [name] = function(_, done)
				if raises then error("port down", 0) end
				if name == "perform" then done({ ok = true }) end
				return function() end
			end }
			local runner, world = harness(catalogue, overrides)
			helpers.assert_eq(runner.start(workflow("wf_a", { notify(), notify() })), true, name)
			helpers.assert_eq(runner.is_running("wf_a"), false, name)
			helpers.assert_eq(#world.ends, 1, name)
			helpers.assert_eq(world.ends[1].outcome.op, "failed", name)
			helpers.assert_eq(world.ends[1].outcome.reason, "step_failed", name)
			helpers.assert_eq(world.ends[1].outcome.path, "1", name)
			helpers.assert_true(logged(world.lines, "error: Workflow wf_a raised at step 1: port down."),
				table.concat(world.lines, "\n"))
			raises = false
			helpers.assert_eq(runner.start(workflow("wf_a", { notify() })), true, name .. ": it starts again")
		end
	end)

	helpers.it("workflows: a port that raises releases the deadline of its step", function()
		local runner, world = harness(catalogue, { perform = function() error("port down", 0) end })
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_eq(world.timers[1].cancels, 1)
	end)

	helpers.it("workflows: a port that raises after its answer does not fail the next step", function()
		local performed = 0
		local runner, world = harness(catalogue, { perform = function(_, done)
			performed = performed + 1
			done({ ok = true })
			if performed == 1 then error("port down", 0) end
		end })
		runner.start(workflow("wf_a", { notify(), notify() }))
		helpers.assert_eq(performed, 2)
		helpers.assert_eq(#world.ends, 1)
		helpers.assert_eq(world.ends[1].outcome.op, "done")
	end)

	helpers.it("workflows: a cancel that raises stops neither the deadline nor an abort", function()
		for _, stop in ipairs({ { how = "timeout", op = "failed" }, { how = "abort", op = "aborted" } }) do
			local runner, world = harness(catalogue, { cancel = function() error("cancel down", 0) end })
			runner.start(workflow("wf_a", { notify() }))
			if stop.how == "timeout" then world.timers[1].fn() else
				helpers.assert_eq(runner.abort("wf_a"), true)
			end
			helpers.assert_eq(runner.is_running("wf_a"), false, stop.how)
			helpers.assert_eq(#world.ends, 1, stop.how)
			helpers.assert_eq(world.ends[1].outcome.op, stop.op)
			helpers.assert_true(logged(world.lines,
				"error: The pending effect of workflow wf_a could not be stopped: cancel down."),
				table.concat(world.lines, "\n"))
		end
	end)
end

--- Registers the trampoline, abort and port checks.
--- @param helpers table Driver test API.
--- @param catalogue table
local function register_control(helpers, catalogue)
	helpers.it("workflows: answers at once never deepen the stack", function()
		local depths = {}
		local runner = harness(catalogue, { perform = function(_, done)
			local depth = 1
			while debug.getinfo(depth, "f") do depth = depth + 1 end
			depths[#depths + 1] = depth
			done({ ok = true })
		end })
		runner.start(workflow("wf_a", { { kind = "repeat", count = 5, steps = { wait(0) } } }))
		helpers.assert_eq(#depths, 5)
		helpers.assert_eq(depths[5], depths[1])
	end)

	helpers.it("workflows: an abort asked while a step is announced ends the run at once", function()
		local runner, world, still_running
		runner, world = harness(catalogue, { on_step = function()
			runner.abort("wf_a")
			still_running = runner.is_running("wf_a")
		end })
		runner.start(workflow("wf_a", { notify(), notify() }))
		helpers.assert_eq(still_running, false)
		helpers.assert_eq(#world.effects, 0, "a stopped workflow performs nothing, not even the announced step")
		helpers.assert_eq(#world.ends, 1)
		helpers.assert_eq(world.ends[1].outcome.op, "aborted")
		helpers.assert_eq(world.ends[1].outcome.path, "1")
		helpers.assert_true(logged(world.lines, "info: Workflow wf_a stopped at step 1."), table.concat(world.lines, "\n"))
	end)

	helpers.it("workflows: stop-all stops each run once, in a stable order, and counts them", function()
		local runner, world = harness(catalogue)
		helpers.assert_eq(runner.abort_all(), 0)
		for _, id in ipairs({ "wf_c", "wf_a", "wf_b" }) do runner.start(workflow(id, { wait() })) end
		helpers.assert_eq(runner.is_running(), true)
		helpers.assert_eq(runner.is_running("wf_z"), false)
		helpers.assert_eq(runner.abort_all(), 3)
		local stopped = {}
		for index, ended in ipairs(world.ends) do stopped[index] = ended.id end
		helpers.assert_eq(table.concat(stopped, ","), "wf_a,wf_b,wf_c")
		helpers.assert_eq(runner.is_running(), false)
	end)

end

--- Registers the port and deadline checks.
local function register_ports(helpers, catalogue)
	helpers.it("workflows: a runner refuses to start without each port, and says which", function()
		local _, world = harness(catalogue)
		local Runner = world.module
		local function refusal(ports)
			local ok, message = pcall(Runner.new, ports)
			helpers.assert_eq(ok, false)
			return tostring(message)
		end
		helpers.assert_true(refusal(nil):find("a workflow runner needs its ports", 1, true) ~= nil)
		local complete = { after = function() end, perform = function() end, on_end = function() end,
			catalogue = catalogue, approvals = { get = function() end } }
		for _, name in ipairs({ "after", "perform", "on_end", "catalogue", "approvals" }) do
			local ports = {}
			for key, value in pairs(complete) do ports[key] = value end
			ports[name] = nil
			local wanted = ({ catalogue = "the step catalogue", approvals = "the approval store" })[name]
				or ("the port " .. name)
			local message = refusal(ports)
			helpers.assert_true(message:find("a workflow runner needs " .. wanted, 1, true) ~= nil, message)
		end
		complete.approvals = {}
		helpers.assert_true(refusal(complete):find("the approval store", 1, true) ~= nil)
		complete.approvals = "approvals"
		helpers.assert_true(refusal(complete):find("the approval store", 1, true) ~= nil)
		helpers.assert_eq((pcall(Runner.new({ after = function() end, perform = function() end,
			on_end = function() end, catalogue = catalogue, approvals = { get = function() end } }).start, {})), false)
		local runner = harness(catalogue)
		for _, value in ipairs({ "wf_a", { id = 3 } }) do
			local ok, message = pcall(runner.start, value)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("a workflow run needs a workflow", 1, true) ~= nil, tostring(message))
		end
	end)

	helpers.it("workflows: without given deadlines the registry's apply", function()
		local runner, world = harness(catalogue, { timeouts = false })
		runner.start(workflow("wf_a", { notify() }))
		helpers.assert_eq(world.timers[1].ms, Timings.ms("workflows", "step_timeout_ms"))
		local registry = world.module.registry_timeouts()
		for _, key in ipairs({ "step_timeout_ms", "screen_step_timeout_ms", "shell_timeout_ms", "wait_max_ms",
			"wait_for_poll_ms" }) do
			helpers.assert_eq(registry[key], Timings.ms("workflows", key), key)
		end
	end)
end

--- Registers the runner edge checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under common/.
function M.register(helpers, shared_path)
	local file = assert(io.open(shared_path(Model.CATALOGUE_PATH), "rb"))
	local catalogue = assert(Json.decode(assert(file:read("*a")))); assert(file:close())
	helpers.describe("workflows: runner edges", function()
		register_log(helpers, catalogue)
		register_late(helpers, catalogue)
		register_reentrant(helpers, catalogue)
		register_optional(helpers, catalogue)
		register_raising(helpers, catalogue)
		register_control(helpers, catalogue)
		register_ports(helpers, catalogue)
	end)
end

return M
