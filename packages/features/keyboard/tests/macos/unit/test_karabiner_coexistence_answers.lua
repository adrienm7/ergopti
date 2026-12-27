--- tests/unit/keyboard/test_karabiner_coexistence_answers.lua

--- ==============================================================================
--- MODULE: Other Karabiner, Answers and Log
--- DESCRIPTION:
--- What the closer of the official Karabiner counts, how long each command may
--- take, what it logs when a step, the wait or the helper fails, and the system
--- ports it uses when the caller gives none.
--- ==============================================================================

local helpers = require("tests.helpers")

local CLOSER = "keyboard.adapters.karabiner.coexistence"
local PORTS = "diagnostics.adapters.field_check_ports"
local FILES = "core.fs.adapters.file_system"
local TIMERS = "core.events.timer_scheduler"
local LOGGER = "core.logger.engine.logger"

local QUIT_LINE = "warn Asking the official Karabiner-Elements to quit, as the close option consents (ADR 011)."
local OUTLIVED_LINE = "warn The official Karabiner user process did not exit after the quit steps."

--- Runs a callback over a closer built on scripted ports.
--- @param world table processes (pgrep answer { code, output }), steps (argument ->
---   status), helper (boolean), commits (boolean), injected (boolean).
--- @param run function fn(port, world); world gains calls, timers and lines.
local function with_closer(world, run)
	helpers.with_fresh_modules({ CLOSER, PORTS, FILES, TIMERS, LOGGER }, function()
		world.calls, world.timers, world.lines = {}, {}, {}
		local logger = helpers.make_logger_stub()
		for _, variant in ipairs({ "debug", "info", "warn", "error" }) do
			logger[variant] = function(tag, message, ...)
				helpers.assert_eq(tag, CLOSER)
				world.lines[#world.lines + 1] = variant .. " " .. string.format(message, ...)
			end
		end
		package.loaded[LOGGER] = logger
		local function exec(executable, args, timeout, callback)
			world.calls[#world.calls + 1] = { executable, args[1], timeout }
			if executable == "/usr/bin/pgrep" then return callback(table.unpack(world.processes, 1, 2)) end
			local status = (world.steps or {})[args[1]]
			if status == "timeout" then return callback(nil, "") end
			callback(status or 0, "")
		end
		local function exists() return world.helper ~= false end
		local timer = {
			after = function(seconds, callback)
				world.timers[#world.timers + 1] = { seconds, callback }
				return {}, world.commits ~= false
			end,
			cancel = function() end,
		}
		package.loaded[PORTS] = { exec = exec }
		package.loaded[FILES] = { exists = exists }
		package.loaded[TIMERS] = timer
		local Closer = require(CLOSER)
		if world.injected then
			-- The system ports must stay unused when the caller gives its own.
			package.loaded[PORTS], package.loaded[FILES], package.loaded[TIMERS] =
				{ exec = error }, { exists = error }, { after = error }
			run(Closer.new({ exec = exec, exists = exists, timer = timer }), world)
		else
			run(Closer.new(), world)
		end
	end)
end

--- Calls one operation and returns what its callback received.
--- @param operation function port operation.
--- @return any value "pending" when the callback was not called.
local function answer(operation)
	local value = "pending"
	operation(function(result) value = result end)
	return value
end

helpers.describe("Other Karabiner: how many run", function()
	helpers.it("counts the lines that hold a process", function()
		for _, case in ipairs({
			{ { 0, "11\n12\r\n13" }, 3 }, { { 0, " \n42\n\t\n" }, 1 }, { { 0, "" }, 0 }, { { 0, nil }, 0 },
			{ { 1, "ignored\n" }, 0 }, { { 2, "11\n" }, nil }, { { nil, "11\n" }, nil },
		}) do
			with_closer({ processes = case[1] }, function(port, world)
				helpers.assert_eq(answer(port.detect), case[2])
				helpers.assert_eq(world.calls, { { "/usr/bin/pgrep", "-f", 5 } })
				helpers.assert_eq(world.lines, {})
			end)
		end
	end)
end)

helpers.describe("Other Karabiner: closing it", function()
	helpers.it("works the same over the system ports and over the caller's", function()
		for _, injected in ipairs({ false, true }) do
			with_closer({ injected = injected, processes = { 0, "42\n" } }, function(port, world)
				helpers.assert_eq(answer(port.close), "pending")
				helpers.assert_eq(#world.calls, 5)
				for _, call in ipairs(world.calls) do helpers.assert_eq(call[3], 5) end
				helpers.assert_eq(world.timers[1][1], 0.25)
				world.processes = { 1, "" }
				world.timers[1][2]()
				helpers.assert_eq(#world.calls, 6)
				helpers.assert_eq(world.lines, { QUIT_LINE })
			end)
		end
	end)

	helpers.it("logs each optional step that failed and goes on", function()
		with_closer({ processes = { 1, "" }, steps = {
			["unregister-multitouch-extension-agent"] = 3,
			["unregister-notification-window-agent"] = "timeout",
			["unregister-menu-agent"] = 1,
		} }, function(port, world)
			helpers.assert_eq(answer(port.close), true)
			helpers.assert_eq(world.lines, {
				QUIT_LINE,
				"debug Optional Karabiner quit step unregister-multitouch-extension-agent answered 3.",
				"debug Optional Karabiner quit step unregister-notification-window-agent answered nil.",
				"debug Optional Karabiner quit step unregister-menu-agent answered 1.",
			})
		end)
	end)

	helpers.it("logs why it stopped at the required step or the missing helper", function()
		with_closer({ steps = { ["unregister-core-agents"] = 7 } }, function(port, world)
			helpers.assert_eq(answer(port.close), false)
			helpers.assert_eq(world.lines, { QUIT_LINE,
				"error Karabiner's own quit step unregister-core-agents failed (status 7)." })
		end)
		with_closer({ helper = false }, function(port, world)
			helpers.assert_eq(answer(port.close), false)
			helpers.assert_eq(world.lines, {
				"error The official Karabiner's agents helper is missing; it cannot be asked to quit." })
		end)
	end)

	helpers.it("ends the wait, by name, when it cannot look, wait or see it exit", function()
		with_closer({ processes = { nil, "" } }, function(port, world)
			helpers.assert_eq(answer(port.close), true)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.lines, { QUIT_LINE, OUTLIVED_LINE })
		end)
		with_closer({ processes = { 0, "42\n" }, commits = false }, function(port, world)
			helpers.assert_eq(answer(port.close), true)
			helpers.assert_eq(world.lines, { QUIT_LINE,
				"error The wait for the official Karabiner to exit could not be scheduled." })
		end)
		with_closer({ processes = { 0, "42\n" } }, function(port, world)
			local result = "pending"
			port.close(function(ok) result = ok end)
			for index = 1, 39 do
				helpers.assert_eq(result, "pending")
				world.timers[index][2]()
			end
			helpers.assert_eq(result, true)
			helpers.assert_eq(#world.timers, 39)
			helpers.assert_eq(world.lines, { QUIT_LINE, OUTLIVED_LINE })
		end)
	end)
end)

helpers.describe("Other Karabiner: giving it back and describing it", function()
	local ASK_LINE = "info Asking the official Karabiner-Elements to register its agents again."

	helpers.it("logs the restoration and why it failed", function()
		with_closer({}, function(port, world)
			helpers.assert_eq(answer(port.restore), true)
			helpers.assert_eq({ world.calls[1][2], world.calls[1][3] }, { "register-core-agents", 5 })
			helpers.assert_eq(world.lines, { ASK_LINE })
		end)
		with_closer({ steps = { ["register-core-agents"] = "timeout" } }, function(port, world)
			helpers.assert_eq(answer(port.restore), false)
			helpers.assert_eq(world.lines, { ASK_LINE, "error Karabiner's own register-core-agents failed (status nil)." })
		end)
		with_closer({ helper = false }, function(port, world)
			helpers.assert_eq(answer(port.restore), false)
			helpers.assert_eq(world.lines, {
				"error The official Karabiner's agents helper is missing; it cannot be restored." })
		end)
	end)

	helpers.it("describes without acting or logging", function()
		for _, helper in ipairs({ true, false }) do
			with_closer({ helper = helper, processes = { 0, "11\n12\n" } }, function(port, world)
				helpers.assert_eq(answer(port.describe), { helper_present = helper, active_processes = 2 })
				helpers.assert_eq(#world.calls, 1)
				helpers.assert_eq(world.lines, {})
			end)
		end
	end)
end)
