--- tests/support/keyboard/engine/ke_variables_fixture.lua

--- ==============================================================================
--- MODULE: Karabiner Variable Bridge World
--- DESCRIPTION:
--- Loads the variable bridge over a scripted lease, command line, timer and JSON
--- port, and keeps two journals of what it did: `effects` (children, timers, lease
--- stops and settled callbacks, in order) and `lines` (the log, with its level).
---
--- FEATURES & RATIONALE:
--- 1. Every port succeeds unless its plan says otherwise. A plan is indexed by the
---    call it changes, so a test names the exact failure it injects.
--- 2. The two test tokens print as A and B, only when they are complete, so a
---    truncated or foreign token never reads as the expected one.
--- 3. Nothing completes by itself: a test finishes a child, delivers a timer or
---    answers a stop explicitly.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.TOKEN_A = "0123456789abcdef0123456789abcdef"
M.TOKEN_B = "fedcba9876543210fedcba9876543210"

local BRIDGE = "keyboard.adapters.karabiner.ke_variables"
local MODULES = {
	BRIDGE,
	"core.logger.engine.logger",
	"core.fs.adapters.json_codec",
	"core.process.adapters.shell_runner",
	"core.events.timer_scheduler",
	"keyboard.adapters.karabiner.ke_paths",
	"keyboard.adapters.karabiner.lease_contract",
	"keyboard.adapters.karabiner.lease_controller",
}

--- Makes one journal entry readable and stable: tokens by letter, no address, no traceback.
local function readable(text)
	return (text:gsub(M.TOKEN_A, "A"):gsub(M.TOKEN_B, "B"):gsub("table: 0x%x+", "table"):gsub("\n.*", ""))
end

local function note(journal, format, ...)
	journal[#journal + 1] = readable(string.format(format, ...))
end

--- Applies one planned outcome: "throw" raises, a function answers, anything else is returned.
--- @return boolean planned, any ... The planned results.
local function planned(plan, index, label, ...)
	local step = plan[index]
	if step == nil then return false end
	if step == "throw" then error(label .. " broke", 0) end
	if type(step) == "function" then return true, step(...) end
	return true, step
end

local function lease_port(world)
	return {
		status = function()
			world.status_calls = world.status_calls + 1
			local answered, phase, snapshot = planned(world.status_plan, world.status_calls, "status")
			if answered then return phase, snapshot end
			return world.phase, { token = world.token }
		end,
		stop = function(reason, on_done)
			world.stops[#world.stops + 1] = on_done
			note(world.effects, "stop %s", reason)
			local answered, accepted = planned(world.stop_plan, #world.stops, "stop", on_done)
			if answered then return accepted end
			return true
		end,
	}
end

local function json_port(world)
	return {
		encode = function(values)
			world.encodes = world.encodes + 1
			local answered, payload, detail = planned(world.encode_plan, world.encodes, "encoder")
			if answered then return payload, detail end
			local pairs_text = {}
			for name, value in pairs(values) do pairs_text[#pairs_text + 1] = name .. "=" .. tostring(value) end
			table.sort(pairs_text)
			return table.concat(pairs_text, ",")
		end,
	}
end

local function runner_port(world)
	return {
		spawn = function(executable, args, on_done)
			local index = #world.children + 1
			world.children[index] = on_done
			note(world.effects, "spawn %d %s %s", index, executable, table.concat(args, " "))
			local answered, substitute = planned(world.spawn_plan, index, "spawn")
			if answered then return substitute end
			return {
				start = function()
					note(world.effects, "start %d", index)
					local start_planned, started = planned(world.start_plan, index, "start")
					if start_planned then return started end
					return true
				end,
				terminate = function()
					world.terminations = world.terminations + 1
					note(world.effects, "terminate %d", index)
					local end_planned, ended = planned(world.terminate_plan, world.terminations, "terminate")
					if end_planned then return ended end
					return true
				end,
			}
		end,
	}
end

local function timer_port(world)
	return {
		after = function(delay, callback)
			local index = #world.timers + 1
			local timer = { index = index, fired = false, callback = callback }
			world.timers[index] = timer
			note(world.effects, "arm %d for %.2f s", index, delay)
			local answered, handle, committed = planned(world.timer_plan, index, "timer", timer)
			if answered then return handle, committed end
			return timer, true
		end,
		cancel = function(timer)
			world.cancellations = world.cancellations + 1
			note(world.effects, "cancel %s", tostring(timer.index))
			local answered, cancelled = planned(world.cancel_plan, world.cancellations, "cancel")
			if answered then return cancelled end
			return true
		end,
	}
end

local function logger_port(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(name, format, ...)
			helpers.assert_eq(name, "karabiner.variables")
			note(world.lines, level .. ": " .. format, ...)
		end
	end
	return logger
end

local function new_world()
	return {
		phase = "active", token = M.TOKEN_A,
		effects = {}, lines = {}, children = {}, timers = {}, stops = {},
		status_calls = 0, encodes = 0, terminations = 0, cancellations = 0,
		status_plan = {}, stop_plan = {}, encode_plan = {}, spawn_plan = {}, start_plan = {},
		terminate_plan = {}, timer_plan = {}, cancel_plan = {},
	}
end

--- Adds the moves of a test to a world.
local function add_moves(world)
	--- Returns a settlement callback that journals its label and every argument.
	function world.settles(label, continue)
		return function(ok, reason, revision)
			note(world.effects, "settled %s %s %s r%s", label, tostring(ok), tostring(reason), tostring(revision))
			if continue then continue() end
		end
	end

	--- Finishes one child as the command line reports it.
	function world.finish(index, exit_code, stderr)
		world.children[index](exit_code, "", stderr or "")
	end

	--- Delivers one timer, canceled or not: a queued native callback still arrives.
	function world.deliver(index)
		world.timers[index].fired = true
		world.timers[index].callback()
	end

	--- Empties a journal and returns what it held.
	function world.take(journal)
		local taken = world[journal]
		world[journal] = {}
		return taken
	end

	--- Forgets everything journaled so far.
	function world.forget()
		world.effects, world.lines = {}, {}
	end
end

--- Lists the timers no owner may rely on, one per way the port can fail.
--- @return table cases { plan, detail logged, whether a handle must be canceled }.
function M.unusable_timers()
	return {
		{ "throw", "timer broke", false },
		{ function() return "handle", true end, "timer unavailable", false },
		{ function(timer) return timer, false end, "timer unavailable", true },
		{ function(timer) return timer, nil end, "timer unavailable", true },
		{ function(timer) timer.fired = true return timer, true end, "timer unavailable", true },
		{ function(timer) timer.callback() return timer, true end, "timer unavailable", true },
	}
end

--- Runs one scenario over a fresh bridge and restores every module it replaced.
--- @param scenario function fn(bridge, world).
function M.with_bridge(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = new_world()
		add_moves(world)
		package.loaded["core.logger.engine.logger"] = logger_port(world)
		package.loaded["core.fs.adapters.json_codec"] = json_port(world)
		package.loaded["core.process.adapters.shell_runner"] = runner_port(world)
		package.loaded["core.events.timer_scheduler"] = timer_port(world)
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = { CLI = "/test/karabiner_cli" }
		package.loaded["keyboard.adapters.karabiner.lease_controller"] = lease_port(world)
		package.loaded["keyboard.adapters.karabiner.lease_contract"] = nil
		package.loaded[BRIDGE] = nil
		local bridge = require(BRIDGE)
		bridge.set_recovery_observer(function(token, reason)
			note(world.effects, "recover %s %s", token, reason)
		end)
		scenario(bridge, world)
	end)
end

return M
