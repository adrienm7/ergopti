--- tests/unit/metrics/engine/aggregation/test_system_metrics_tick.lua

--- ==============================================================================
--- MODULE: The Machine Is Read Without Holding The Keyboard
--- DESCRIPTION:
--- The daemon samples battery, network, lock and sound every 30 seconds on the
--- loop that also carries the grabbed keyboard. Each reading runs a program, so
--- a sample held every key for as long as the programs took, and for ever when a
--- sound server hung (linux-system-sample-blocks-keys).
---
--- FEATURES & RATIONALE:
--- 1. No blocking call: the shell double raises on exec and exec_line, so a tick
---    that waits for a program fails here.
--- 2. Same day: the readings reach the same accumulator as M.sample().
--- 3. The answers come later: a pause meanwhile, a timeout or a failure must not
---    be sampled as if nothing had happened.
--- ==============================================================================

local helpers = require("tests.helpers")

local SHELL = "core.process.adapters.shell_runner"
local MODULE = "metrics.engine.system.metrics"

--- Runs `body` with a sampler whose programs answer only when told to.
--- @param body function Receives (metrics, at, pending): `at(ms, admitted)` ticks at
---   that time, `pending` holds the commands waiting, each { command, answer }.
--- @param sound string|nil The sound program installed, "pactl" by default.
local function with_tick(body, sound)
	local calendar = require("metrics.engine.calendar")
	local previous = { shell = package.loaded[SHELL], module = package.loaded[MODULE], capture = calendar.capture }
	local pending, now = {}, 0
	package.loaded[SHELL] = {
		quote = function(value) return "'" .. value .. "'" end,
		has_command = function(name) return name == "loginctl" or name == (sound or "pactl") end,
		exec = function() error("exec() holds the keyboard") end,
		exec_line = function() error("exec_line() holds the keyboard") end,
		run_async = function(executable, args, options, callback)
			helpers.assert_eq({ executable, args[1] }, { "/bin/sh", "-c" })
			helpers.assert_true(options.timeout_ms > 0, "a program that never answers has a deadline")
			pending[#pending + 1] = { command = args[2], answer = callback }
			return {}
		end,
	}
	package.loaded[MODULE] = nil
	calendar.capture = function()
		return { wall_ms = 1767355200000 + now, mono_ms = now, date = "2026-01-02", ts = "2026-01-02 12:00:00" }
	end
	local ok, failure = pcall(function()
		local metrics = require(MODULE)
		metrics._reset()
		metrics._set_proc_paths("/nonexistent/ergopti-stat", "/nonexistent/ergopti-meminfo")
		metrics._set_wireless_path("/nonexistent/ergopti-wireless")
		metrics.bind_event_capture(function() return true end)
		body(metrics, function(ms, admitted)
			now = ms
			metrics.tick(admitted or function() return true end)
		end, pending)
	end)
	calendar.capture = previous.capture
	package.loaded[SHELL], package.loaded[MODULE] = previous.shell, previous.module
	if not ok then error(failure, 0) end
end

--- Answers every waiting program, and those its answer starts.
--- @param pending table From with_tick.
--- @param output function Receives the command; returns the result table.
--- @return integer answered
local function answer_all(pending, output)
	local answered = 0
	while #pending > 0 do
		local request = table.remove(pending, 1)
		answered = answered + 1
		request.answer(output(request.command))
	end
	return answered
end

--- A locked, muted machine at 42 percent.
local function locked_and_muted(command)
	local text = command:find("power_supply", 1, true) and "42\n"
		or command:find("LockedHint", 1, true) and "yes\n"
		or command:find("get-sink-mute", 1, true) and "Mute: yes\n" or ""
	return { ok = true, code = 0, stdout = text, stderr = "" }
end

helpers.describe("system metrics: a tick never waits (linux-system-sample-blocks-keys)", function()
	helpers.it("samples the day once every program answered, not before", function()
		with_tick(function(metrics, at, pending)
			at(0)
			helpers.assert_eq(#pending, 1, "one program at a time")
			helpers.assert_eq(metrics.current(), nil, "nothing is sampled while a program runs")
			helpers.assert_eq(answer_all(pending, locked_and_muted), 3, "battery, lock and sound")
			helpers.assert_eq(metrics.current().battery_sum, 42)

			local step = metrics._sample_interval_ms()
			at(step)
			answer_all(pending, locked_and_muted)
			local day = metrics.current()
			helpers.assert_eq({ day.battery_count, day.locked_ms, day.audio_muted_ms }, { 2, step, step })
		end)
	end)

	helpers.it("reads every channel of an ALSA control, whose answer has many lines", function()
		local function channels(left, right)
			return function(command)
				if not command:find("amixer", 1, true) then return locked_and_muted(command) end
				return { ok = true, code = 0, stderr = "", stdout = "Simple mixer control 'Master',0\n"
					.. "  Front Left: Playback 30 [47%] [-34.50dB] [" .. left .. "]\n"
					.. "  Front Right: Playback 30 [47%] [-34.50dB] [" .. right .. "]\n" }
			end
		end
		for _, case in ipairs({ { "off", "off", true }, { "off", "on", false } }) do
			with_tick(function(metrics, at, pending)
				local step = metrics._sample_interval_ms()
				at(0)
				answer_all(pending, channels(case[1], case[2]))
				at(step)
				answer_all(pending, channels(case[1], case[2]))
				helpers.assert_eq(metrics.current().audio_muted_ms, case[3] and step or 0, case[1] .. "/" .. case[2])
			end, "amixer")
		end
	end)

	helpers.it("starts nothing while a reading runs or before the interval has passed", function()
		with_tick(function(metrics, at, pending)
			local step = metrics._sample_interval_ms()
			at(0); at(step * 2)
			helpers.assert_eq(#pending, 1, "a slow program is not asked again")
			answer_all(pending, locked_and_muted)
			at(step - 1)
			helpers.assert_eq(#pending, 0)
			at(step)
			helpers.assert_eq(#pending, 1)
		end)
	end)

	helpers.it("counts nothing for a clock that moved backwards, then the whole interval once", function()
		with_tick(function(metrics, at, pending)
			local step = metrics._sample_interval_ms()
			local function read_at(ms) at(ms); answer_all(pending, locked_and_muted) end
			read_at(step)
			read_at(1)
			helpers.assert_eq({ metrics.current().battery_count, metrics.current().locked_ms }, { 1, 0 })
			read_at(2 * step)
			helpers.assert_eq({ metrics.current().battery_count, metrics.current().locked_ms }, { 2, step })
		end)
	end)

	helpers.it("samples an answer that came sooner after its tick than the previous one", function()
		with_tick(function(metrics, at, pending)
			local step = metrics._sample_interval_ms()
			at(0)
			local capture = require("metrics.engine.calendar").capture
			local late = capture(); late.mono_ms = 900
			require("metrics.engine.calendar").capture = function() return late end
			answer_all(pending, locked_and_muted)
			require("metrics.engine.calendar").capture = capture
			at(step)
			answer_all(pending, locked_and_muted)
			helpers.assert_eq(metrics.current().battery_count, 2, "the interval runs between ticks, not between answers")
		end)
	end)
end)

helpers.describe("system metrics: an answer that comes late or not at all (linux-system-sample-blocks-keys)", function()
	helpers.it("samples nothing when the driver was paused meanwhile", function()
		with_tick(function(metrics, at, pending)
			at(0, function() return false end)
			answer_all(pending, locked_and_muted)
			helpers.assert_eq(metrics.current(), nil)
		end)
	end)

	helpers.it("counts a program past its deadline as unknown, partial output included", function()
		with_tick(function(metrics, at, pending)
			at(0)
			answer_all(pending, function(command)
				local result = locked_and_muted(command)
				if command:find("power_supply", 1, true) then result.ok, result.timed_out = false, true end
				return result
			end)
			helpers.assert_eq(metrics.current().battery_count, 0)
		end)
	end)

	helpers.it("still samples when a program cannot start", function()
		with_tick(function(metrics, at)
			package.loaded[SHELL].run_async = function() return nil, "spawn failed" end
			at(0)
			helpers.assert_eq(metrics.current().battery_count, 0)
		end)
	end)

	helpers.it("raises a failed sample at the next tick, where the daemon retires the sampler", function()
		with_tick(function(metrics, at, pending)
			metrics.bind_event_capture(function() error("policy refused") end)
			at(0)
			answer_all(pending, locked_and_muted)
			local ok, failure = pcall(at, 1000)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("policy refused", 1, true) ~= nil, tostring(failure))
		end)
	end)

	helpers.it("is what the daemon calls from its loop", function()
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
		local source = assert(file:read("*a")); assert(file:close())
		local first = assert(source:find('RuntimeGuard.call("system metrics sampler"', 1, true))
		local call = source:sub(first, assert(source:find("system_metrics = nil", first, true)))
		helpers.assert_true(call:find("owner.tick(", 1, true) ~= nil)
		helpers.assert_eq(call:find("owner.sample(", 1, true), nil, "sample() waits for its programs")
	end)
end)
