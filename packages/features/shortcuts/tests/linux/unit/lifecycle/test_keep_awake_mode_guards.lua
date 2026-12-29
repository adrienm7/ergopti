--- tests/unit/shortcuts/lifecycle/test_keep_awake_mode_guards.lua

--- ==============================================================================
--- MODULE: The anti-sleep mode's switch-off and held input (Linux)
--- DESCRIPTION:
--- A second Ctrl+M ends a running inhibitor whatever the preset became, the
--- shutdown stops the auto-clicker, a preset asking for nothing is logged, and
--- the pipe holding the child's input behaves as the process owner expects.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

--- The module over a recorded child and auto-clicker.
--- @param body function Receives the module and the recording.
local function with_mode(body)
	local seen = { children = {}, logs = {}, clicker_stops = 0, plan = { keep_awake = true } }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(_, message, ...) seen.logs[#seen.logs + 1] = level .. ": " .. string.format(message, ...) end
	end }))
	replace("core.i18n.engine.i18n", { get = function(key) return key end })
	replace("core.process.adapters.owned_process", { start = function(_, _, options)
		local child = { started = true, options = options, cancelled = false }
		function child:is_running() return true end
		function child:is_settled() return false end
		function child:on_settled() return true end
		function child:cancel() self.cancelled = true return false end
		seen.children[#seen.children + 1] = child
		return child
	end })
	replace("core.events.timer_scheduler", { every = function() return { armed = true } end,
		cancel = function() return true end })
	replace("core.process.adapters.shell_runner", { has_command = function() return true end })
	replace("platform.focus.application_notifier", { send = function() end })
	replace("shortcuts.engine.actions.auto_click", {
		running = function() return false end,
		active_plan = function() return seen.plan end,
		stop = function() seen.clicker_stops = seen.clicker_stops + 1 return true end,
	})
	local previous = package.loaded["shortcuts.engine.keep_awake"]
	package.loaded["shortcuts.engine.keep_awake"] = nil
	local ok, err = pcall(function()
		body(require("shortcuts.engine.keep_awake"), seen)
	end)
	package.loaded["shortcuts.engine.keep_awake"] = previous
	put_back()
	if not ok then error(err, 0) end
end

--- The pipe the child's input is held by, opened through the given libuv.
local function held_input(seen, KeepAwake)
	KeepAwake.toggle()
	return seen.children[1].options.stdin_owner
end

helpers.describe("Linux anti-sleep mode: switching off and shutting down", function()
	helpers.it("(mutation-keep-awake) a second press ends the inhibitor of a preset that changed", function()
		with_mode(function(KeepAwake, seen)
			KeepAwake.toggle()
			seen.children[1].options.on_output("ERGOPTI_INHIBITED\n", "stdout")
			seen.plan = { keep_awake = false, auto_click = false }
			KeepAwake.toggle()
			helpers.assert_true(seen.children[1].cancelled)
		end)
	end)

	helpers.it("(mutation-keep-awake) the shutdown stops the auto-clicker", function()
		with_mode(function(KeepAwake, seen)
			KeepAwake.stop()
			helpers.assert_eq(seen.clicker_stops, 1)
		end)
	end)

	helpers.it("(mutation-keep-awake) a preset asking for nothing is logged", function()
		with_mode(function(KeepAwake, seen)
			seen.plan = {}
			KeepAwake.toggle()
			helpers.assert_eq(seen.logs, { "warn: The active anti-sleep preset keeps nothing awake and clicks nothing." })
		end)
	end)

	helpers.it("(mutation-keep-awake) a pause state that is no boolean is refused at its caller", function()
		with_mode(function(KeepAwake)
			local line
			local ok, err = pcall(function()
				line = debug.getinfo(1, "l").currentline KeepAwake.set_paused(1)
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("test_keep_awake_mode_guards.lua:" .. line
				.. ": keep_awake.set_paused() needs a boolean pause state", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

helpers.describe("Linux anti-sleep mode: the held input", function()
	helpers.it("(mutation-keep-awake) it is a plain pipe that succeeds and tells each listener once", function()
		with_mode(function(KeepAwake, seen)
			local opened = {}
			local previous = package.loaded.luv
			package.loaded.luv = { new_pipe = function(ipc) opened[#opened + 1] = ipc return {} end }
			local ok, err = pcall(function()
				local source = held_input(seen, KeepAwake)
				helpers.assert_eq(opened, { false })
				helpers.assert_eq(source:result(), { ok = true })
				local calls = {}
				source:on_settled(function()
					calls[#calls + 1] = "waiting"
					if #calls == 1 then source:cancel() end
				end)
				helpers.assert_eq(calls, {})
				source:cancel()
				helpers.assert_eq(calls, { "waiting" })
				source:on_settled(function() calls[#calls + 1] = "late" end)
				helpers.assert_eq(calls, { "waiting", "late" })
			end)
			package.loaded.luv = previous
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("(mutation-keep-awake) a settled input releases its listeners", function()
		with_mode(function(KeepAwake, seen)
			local source = held_input(seen, KeepAwake)
			local held = setmetatable({}, { __mode = "v" })
			do
				local marker = {}
				held[1] = function() return marker end
				source:on_settled(held[1])
			end
			source:cancel()
			source.handle:close()
			collectgarbage()
			collectgarbage()
			helpers.assert_eq(held[1], nil)
		end)
	end)
end)
