--- tests/unit/core/network/bounds/test_system_curl_native_edges.lua

--- ==============================================================================
--- MODULE: System curl Gate Native Edges
--- DESCRIPTION:
--- The gate's own native edges (the `curl --version` pipe, the notifier) and the
--- exact words of its refusals. The scripted-edge tests in
--- tests/unit/core/process/test_system_curl.lua replace those edges, so a wrong
--- command, a half-read pipe or a silent notifier would pass them.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.network.adapters.system_curl"
local CURRENT = "curl 8.7.1 (arm64-apple-darwin24.0) libcurl/8.7.1\nRelease-Date: 2024-03-27\n"

--- Runs a scenario against a gate loaded over a scripted io.popen.
--- @param popen function Stands for io.popen(command, mode).
--- @param scenario function fn(gate, world): world records logs and notifications.
local function with_native(popen, scenario)
	local world = { logs = {}, sent = {}, notifier_answer = true }
	helpers.with_fresh_modules({ MODULE, "core.logger.engine.logger", "core.i18n.engine.i18n",
		"platform.system.notifier" }, function()
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "error" }) do
			logger[level] = function(tag, message, ...)
				world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return "<" .. key .. ">" end,
			format = function(key, ...) return "<" .. key .. ">" .. table.concat({ ... }, "|") end,
		}
		package.loaded["platform.system.notifier"] = { send = function(title, options)
			world.sent[#world.sent + 1] = { title = title, options = options }
			return world.notifier_answer
		end }
		-- The module captures io.popen at load, so only the load sees the double.
		local native = io.popen
		io.popen = popen
		local loaded, gate = pcall(require, MODULE)
		io.popen = native
		if not loaded then error(gate, 0) end
		scenario(gate, world)
	end)
end

--- A popen double answering one version text, closed as io.popen closes a child.
local function pipe_of(text, closed, kind, code, calls)
	return function(command, mode)
		if calls then calls[#calls + 1] = { command = command, mode = mode } end
		return {
			read = function(_, format)
				helpers.assert_eq(format, "*a", "the whole output is read")
				return text
			end,
			close = function() return closed, kind, code end,
		}
	end
end

helpers.describe("system curl gate: the native version read", function()
	helpers.it("runs the system curl once and accepts what it prints", function()
		local calls = {}
		with_native(pipe_of(CURRENT, true, "exit", 0, calls), function(gate, world)
			helpers.assert_eq(gate.PATH, "/usr/bin/curl")
			helpers.assert_eq(gate.MINIMUM_VERSION, "7.64.1")
			helpers.assert_eq(table.pack(gate.check("a model")), { true, n = 1 })
			helpers.assert_eq(table.pack(gate.check("a model")), { true, n = 1 })
			helpers.assert_eq(calls, { { command = "/usr/bin/curl --version 2>/dev/null", mode = "r" } })
			helpers.assert_eq(world.sent, {})
			helpers.assert_eq(#world.logs, 1, "one acceptance is recorded")
			helpers.assert_eq(world.logs[1].level, "info")
			helpers.assert_eq(world.logs[1].tag, MODULE)
			helpers.assert_contains(world.logs[1].text, "8.7.1")
		end)
	end)

	-- Each row spoils one field of an otherwise healthy read
	for _, case in ipairs({
		{ "a refused spawn", function() return nil, "Cannot allocate memory", 12 end },
		{ "a raising spawn", function() error("popen is not supported") end },
		{ "a failed close", pipe_of(CURRENT, nil, "exit", 1) },
		{ "a close that names no success", pipe_of(CURRENT, nil, "exit", 0) },
		{ "a killed child", pipe_of(CURRENT, true, "signal", 0) },
		{ "a non-zero status", pipe_of(CURRENT, true, "exit", 2) },
		{ "a negative status", pipe_of(CURRENT, true, "exit", -1) },
		{ "an unreadable pipe", pipe_of(nil, true, "exit", 0) },
		{ "a foreign text", pipe_of("zsh: command not found", true, "exit", 0) },
		{ "a version not on the first line", pipe_of("warning\n" .. CURRENT, true, "exit", 0) },
	}) do
		helpers.it("reports " .. case[1] .. " as a missing curl", function()
			with_native(case[2], function(gate, world)
				local answer = table.pack(gate.check("a model"))
				helpers.assert_eq(answer, { false, "<system.curl.missing_body>/usr/bin/curl", n = 2 })
				helpers.assert_eq(world.sent, { { title = "<system.curl.refused_title>",
					options = { body = "<system.curl.missing_body>/usr/bin/curl", kind = "error" } } })
				helpers.assert_eq(#world.logs, 1, "a refusal is one error, never an acceptance")
				helpers.assert_eq(world.logs[1].level, "error")
			end)
		end)
	end
end)

helpers.describe("system curl gate: a refusal", function()
	helpers.it("names both versions, tells the user once and logs every refused start", function()
		with_native(pipe_of("curl 7.54.0 (x86_64-apple-darwin17.0)\n", true, "exit", 0), function(gate, world)
			local body = "<system.curl.too_old_body>/usr/bin/curl|7.54.0|7.64.1"
			for _ = 1, 3 do helpers.assert_eq(table.pack(gate.check("the update")), { false, body, n = 2 }) end
			helpers.assert_eq(world.sent, { { title = "<system.curl.refused_title>",
				options = { body = body, kind = "error" } } })
			helpers.assert_eq(#world.logs, 3)
			for _, entry in ipairs(world.logs) do
				helpers.assert_eq(entry.level, "error")
				helpers.assert_contains(entry.text, "the update")
				helpers.assert_contains(entry.text, "7.54.0")
			end
		end)
	end)

	for _, answer in ipairs({ false, "accepted" }) do
		helpers.it("records that the notifier answered " .. tostring(answer) .. " instead of true", function()
			with_native(pipe_of("", true, "exit", 0), function(gate, world)
				world.notifier_answer = answer
				gate.check("a model")
				helpers.assert_eq(#world.logs, 2, "the refusal, then the notification that was not shown")
				gate.check("a model")
				helpers.assert_eq(#world.logs, 3, "the user is not told again")
				helpers.assert_eq(#world.sent, 1)
			end)
		end)
	end

	helpers.it("replaces only the edges it is given and forgets the verdict", function()
		local calls = {}
		with_native(pipe_of(CURRENT, true, "exit", 0, calls), function(gate, world)
			gate._set_deps({ read_version = function() return "curl 7.1.0" end })
			helpers.assert_eq((gate.check("x")), false)
			helpers.assert_eq(#world.sent, 1, "the native notifier still answers")
			helpers.assert_eq(#calls, 0)
			gate._set_deps({ read_version = function() return "curl 7.1.0" end })
			gate.check("x")
			helpers.assert_eq(#world.sent, 2, "a reset gate tells the user again")
			gate._set_deps(nil)
			helpers.assert_eq((gate.check("x")), true)
			helpers.assert_eq(#calls, 1, "nil restores the native read")
		end)
	end)
end)

helpers.describe("system curl gate: versions", function()
	for _, case in ipairs({
		-- text, minimum, ok, reason, found
		{ "curl 7.64.1 (x)", "7.64.1", true, nil, "7.64.1" },
		{ "curl 7.64.0 (x)", "7.64.1", false, "too_old", "7.64.0" },
		{ "curl 7.64.2 (x)", "7.64.1", true, nil, "7.64.2" },
		{ "curl 7.63.9 (x)", "7.64.1", false, "too_old", "7.63.9" },
		{ "curl 7.100.0 (x)", "7.64.1", true, nil, "7.100.0" },
		{ "curl 8.0.0 (x)", "7.64.1", true, nil, "8.0.0" },
		{ "curl 6.99.99 (x)", "7.64.1", false, "too_old", "6.99.99" },
		-- A version without its patch number reads as patch 0
		{ "curl 7.64 (x)", "7.64.1", false, "too_old", "7.64" },
		{ "curl 7.64 (x)", "7.64.0", true, nil, "7.64" },
		{ "curl 7.64.0 (x)", "7.64", true, nil, "7.64.0" },
		{ "curl 8 (x)", "7.64.1", false, "missing", nil },
		{ " curl 8.7.1", "7.64.1", false, "missing", nil },
		{ "libcurl 8.7.1", "7.64.1", false, "missing", nil },
		{ "", "7.64.1", false, "missing", nil },
		{ 8.7, "7.64.1", false, "missing", nil },
	}) do
		helpers.it(string.format("reads %q against %s", tostring(case[1]), case[2]), function()
			with_native(pipe_of("", true, "exit", 0), function(gate)
				gate.MINIMUM_VERSION = case[2]
				helpers.assert_eq(gate.verdict_for(case[1]), { ok = case[3], reason = case[4], found = case[5] })
				helpers.assert_eq(gate.parse_version(case[1]), case[5])
			end)
		end)
	end
end)

return true
