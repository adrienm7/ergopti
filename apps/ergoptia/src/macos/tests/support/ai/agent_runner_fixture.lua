--- tests/support/ai/agent_runner_fixture.lua

--- ==============================================================================
--- MODULE: AI Agent Runner Fixture
--- DESCRIPTION:
--- Runs a scenario over the agent world (tests/support/ai/agent_world.lua)
--- inside one owned module scope, so neither the faked boundaries nor the
--- runner's state reach another test file. Also reads the world's log and
--- records the calls a scenario's replacement ports receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Scope = require("tests.support.ai.engine.prediction.selection_translation_scope")
require("core.logger.engine")

local M = {}

local OWNED = {
	"ai.engine.agent.runner", "ai.engine.agent.learning", "ai.engine.agent.connectors",
	"ai.engine.agent.agent", "ai.engine.request_plan.agent", "llm.agent_learning", "platform.system.info",
	"core.i18n.engine.locale", "core.i18n.engine.core", "core.ui.engine.dialog_util",
	"ai.engine.ollama.local_model_offer", "shortcuts.engine.script_control", "shortcuts.engine.ai_actions",
}

--- Builds a world, runs the scenario and restores every module it touched.
--- @param options table|nil Options of World.build_world.
--- @param scenario function Receives (world, runner).
function M.with_world(options, scenario)
	helpers.with_fresh_modules(OWNED, function()
		Scope.run(function()
			local world = World.build_world(options)
			scenario(world, world.runner)
		end)
	end)
end

--- Returns the first log line of a level holding a text.
--- @param world table
--- @param level string
--- @param text string
--- @return string|nil
function M.line(world, level, text)
	for _, line in ipairs(world.logs) do
		if line.level == level and line.text:find(text, 1, true) then return line.text end
	end
	return nil
end

--- Counts the log lines of a level holding a text.
--- @param world table
--- @param level string
--- @param text string
--- @return number
function M.count(world, level, text)
	local found = 0
	for _, line in ipairs(world.logs) do
		if line.level == level and line.text:find(text, 1, true) then found = found + 1 end
	end
	return found
end

M.SENTENCE = "Rappelle-moi d'appeler Paul demain à 9h"

--- Holds the agent's own transports: System 1 and System 2 requests are only
--- recorded, so a case answers them when and how it wants.
--- @param runner table
--- @return table system1 One table.pack of the arguments per request.
--- @return table system2
function M.hold_transports(runner)
	local system1, system2 = {}, {}
	runner.system1_transport = M.recorder(system1)
	runner.system2_transport = M.recorder(system2)
	return system1, system2
end

--- Runs the selection action up to its pending System 2 request.
--- @return table request { backend, payload, on_raw, on_fail, current }.
function M.select(world, runner)
	local _, system2 = M.hold_transports(runner)
	helpers.assert_eq(runner.run_selection(), true)
	World.settle(world)
	helpers.assert_eq(#system2, 1, "one System 2 request")
	local call = system2[1]
	return { backend = call[1], payload = call[2], on_raw = call[3], on_fail = call[4], current = call[5] }
end

--- Turns the automatic mode on, types a sentence and lets the pause elapse.
--- @param sentence string|nil
--- @return table system1 The recorded triage requests.
--- @return table system2
function M.type_and_pause(world, runner, sentence)
	local system1, system2 = M.hold_transports(runner)
	helpers.assert_eq(runner.set_system1("cerebras"), true)
	helpers.assert_eq(runner.set_mode("auto"), true)
	runner.observe_typing(sentence or M.SENTENCE)
	World.settle(world)
	return system1, system2
end

--- A port function recording its arguments, nil ones included.
--- @param calls table Receives one table.pack per call.
--- @param ... any What the port returns.
--- @return function
function M.recorder(calls, ...)
	local results = table.pack(...)
	return function(...)
		calls[#calls + 1] = table.pack(...)
		return table.unpack(results, 1, results.n)
	end
end

--- An automatic-mode world whose timer and transports are held.
--- @param scenario function Receives (world, runner, port).
--- @param options table|nil World options.
function M.with_paused_typing(scenario, options)
	options = options or {}
	options.mode, options.system1 = "auto", options.system1 or "cerebras"
	M.with_world(options, function(world, runner)
		local port = { timers = {}, cancels = {}, thresholds = {} }
		local scheduler = require("core.events.timer_scheduler")
		scheduler.after = function(delay, callback)
			local handle = {}
			port.timers[#port.timers + 1] = { delay = delay, fire = callback, handle = handle }
			return handle, port.commit == nil and true or port.commit
		end
		scheduler.cancel = M.recorder(port.cancels, true)
		port.system1, port.system2 = M.hold_transports(runner)
		package.loaded["ai.engine.agent.learning"] = {
			record = function() end,
			threshold = M.recorder(port.thresholds, 0.7),
		}
		--- Types a buffer and lets its pause elapse.
		function port.type(buffer)
			runner.observe_typing(buffer)
			port.timers[#port.timers].fire()
		end
		--- Answers the latest triage request.
		function port.triage(result) port.system1[#port.system1][4](result) end
		scenario(world, runner, port)
	end)
end

return M
