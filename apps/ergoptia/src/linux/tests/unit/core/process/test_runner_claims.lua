--- tests/unit/core/process/test_runner_claims.lua

--- ==============================================================================
--- MODULE: One Run and Its Answer
--- DESCRIPTION:
--- What test_runner.lua leaves open of the asynchronous runner, over a scripted
--- process owner: the words of each failure, the request each run makes, who is
--- told and when, and what a shutdown still waits for.
--- ==============================================================================

local h = require("tests.helpers")
local Errors = require("diagnostics._generated.adapter_errors")

local RUNNER, OWNED, LOGGER = "core.process.adapters.runner", "core.process.adapters.owned_process", "core.logger.engine.shim"

--- Runs a case over a scripted process owner.
--- @param change table|nil { luv, start }
--- @param body function Receives (runner, world).
local function with_runner(change, body)
	change = change or {}
	local world = { starts = {}, logs = {}, results = {} }
	local restore, preload = h.keep_loaded({ OWNED, LOGGER, "luv" }), package.preload.luv
	--- One operation; world.finish(result) ends it.
	local function operation()
		local one = { started = true, settled = false, cancels = 0 }
		function one:is_settled() return self.settled end
		function one:on_settled(listener) if self.settled then listener() else self.listener = listener end; return true end
		function one:cancel() self.cancels = self.cancels + 1; if world.on_cancel then world.on_cancel(self) end end
		return one
	end
	package.loaded[OWNED] = { start = function(program, arguments, options, done)
		world.starts[#world.starts + 1] = { program, arguments, options }
		world.done = done
		if change.start then return change.start(world, operation) end
		world.operation = operation()
		return world.operation
	end }
	function world.settle()
		world.operation.settled = true
		if world.operation.listener then world.operation.listener() end
	end
	function world.finish(result) world.done(result); world.settle() end
	local logger = h.make_logger_stub()
	logger.error = function(source, text, ...)
		assert(source == RUNNER, "the log names its module")
		world.logs[#world.logs + 1] = text:format(...)
	end
	package.loaded[LOGGER] = logger
	package.loaded.luv = change.luv == nil and { update_time = function() if world.on_refresh then world.on_refresh() end end } or change.luv or nil
	if change.luv == false then package.preload.luv = function() error("no luv") end end
	local ok, err = pcall(function()
		local runner = h.fresh_module(RUNNER)
		function world.run(options, program, arguments)
			return runner.run(program or "tool", arguments or { "a" }, options, function(...) world.results[#world.results + 1] = { ... } end)
		end
		body(runner, world)
	end)
	package.preload.luv = preload
	restore()
	if not ok then error(err, 0) end
end

h.describe("process runner: its answer", function()
	h.it("(runner-claims) puts each failure in words, with its closed id", function()
		for index, case in ipairs({
			{ Errors.PROCESS_DISPATCH_FAILED, 7, "cannot start tool: native process dispatch failed", 7 },
			{ Errors.PROCESS_HANDLE_ALLOCATION_FAILED, 7, "libuv handle allocation failed", 7 },
			{ Errors.PROCESS_OUTPUT_WATCH_REFUSED, 7, "process supervision could not start", -1 },
			{ Errors.PROCESS_DEADLINE_REFUSED, 7, "process supervision could not start", -1 },
			{ Errors.PROCESS_GROUP_OUTLIVED_LEADER, 7, "tool did not finish: native process group outlived leader", 7 },
			{ Errors.PROCESS_DEADLINE_EXCEEDED, 7, "tool did not finish within 40 ms", -1 },
			{ Errors.PROCESS_OUTPUT_EXCEEDS_BOUND, 7, "tool output exceeds its limit", -1 },
			{ Errors.PROCESS_EXITED_UNSUCCESSFULLY, 7, "tool exited with code 7", 7 },
			{ "something else", 7, "something else", 7 }, { nil, 0, nil, 0 }, { nil, nil, nil, -1 },
		}) do
			with_runner(nil, function(_, world)
				world.run({ timeout_ms = 40 })
				world.finish({ error = case[1], exit_code = case[2], stdout = "out", stderr = "err" })
				h.assert_eq(world.results, { { { exit_code = case[4], stdout = "out", stderr = "err", error = case[3], reason = case[1], not_found = false } } }, "case " .. index)
			end)
		end
	end)

	h.it("(runner-claims) answers empty text for none, and says a program is missing", function()
		with_runner(nil, function(_, world)
			world.run()
			world.operation.not_found = true
			world.finish({ exit_code = 0 })
			h.assert_eq(world.results[1][1], { exit_code = 0, stdout = "", stderr = "", not_found = true })
		end)
	end)

	h.it("(runner-claims) comes once, after the program is really over", function()
		with_runner(nil, function(runner, world)
			world.run()
			world.done({ exit_code = 0 })
			h.assert_eq({ #world.results, runner.is_settled() }, { 0, false })
			world.operation.listener()
			h.assert_eq({ #world.results, runner.is_settled() }, { 0, false }, "a listener called too early proves nothing")
			world.settle(); world.settle()
			h.assert_eq({ #world.results, runner.is_settled() }, { 1, true })
		end)
		with_runner(nil, function(runner, world)
			world.run()
			world.settle()
			h.assert_eq({ #world.results, runner.is_settled() }, { 0, true }, "a program that left no result has none to tell")
		end)
	end)

	h.it("(runner-claims) reports a callback that raises", function()
		with_runner(nil, function(runner, world)
			runner.run("tool", {}, nil, function() error("bad", 0) end)
			world.finish({ exit_code = 0 })
			h.assert_eq({ world.logs, runner.is_settled() }, { { "Process callback raised: bad." }, true })
		end)
		with_runner(nil, function(_, world)
			world.run()
			world.finish({ exit_code = 0 })
			h.assert_eq(world.logs, {})
		end)
	end)
end)

h.describe("process runner: its request", function()
	h.it("(runner-claims) names an owner of its own and the caller's bounds, or the shared ones", function()
		with_runner(nil, function(_, world)
			h.assert_eq({ world.run({ timeout_ms = "40", max_output_bytes = 9 }), world.run(), world.run("x") }, { true, true, true })
			local first, second, third = world.starts[1][3], world.starts[2][3], world.starts[3][3]
			h.assert_eq({ world.starts[1][1], world.starts[1][2], first.timeout_ms, first.max_output_bytes }, { "tool", { "a" }, 40, 9 })
			h.assert_eq({ second.timeout_ms, second.max_output_bytes }, { require("core.timing.engine.timings").ms("adapters", "default_timeout_ms"),
				require("ai.engine.policy.process_limits").defaults().max_output_bytes })
			h.assert_eq(third.timeout_ms, second.timeout_ms)
			h.assert_true(first.owner ~= second.owner)
			h.assert_eq(first.owner:match("^process_runner:"), "process_runner:")
			h.assert_eq(first.authorized(), true)
		end)
	end)

	h.it("(runner-claims) is refused in words when it cannot run", function()
		for name, case in pairs({
			arguments = { nil, { 1 }, "argument vector refused: argument 1 must be a string, got number" },
			luv = { { luv = false }, {}, "asynchronous processes are unavailable" },
			["old luv"] = { { luv = {} }, {}, "asynchronous processes are unavailable" },
			clock = { { luv = { update_time = function() error("clock") end } }, {}, "process supervision could not start" },
		}) do
			with_runner(case[1], function(runner, world)
				h.assert_eq({ world.run(nil, nil, case[2]), #world.starts, runner.is_settled() }, { false, 0, true }, name)
				h.assert_eq(world.results, { { { exit_code = -1, stdout = "", stderr = "", error = case[3], not_found = false } } }, name)
				h.assert_eq(world.logs, { "Cannot run tool: " .. case[3] .. "." }, name)
			end)
		end
	end)

	h.it("(runner-claims) needs someone to answer, and says who forgot", function()
		with_runner(nil, function(runner)
			local ok, err = pcall(function() runner.run("tool", {}, nil, "x") end)
			h.assert_eq(ok, false)
			h.assert_contains(err, "test_runner_claims.lua")
			h.assert_contains(err, "ProcessRunner.run(): callback must be a function")
			h.assert_eq(runner.HAS_ASYNC, true)
		end)
		with_runner({ luv = false }, function(runner) h.assert_eq(runner.HAS_ASYNC, false) end)
	end)

	h.it("(runner-claims) is not dispatched when the program did not start", function()
		for _, change in ipairs({ { started = false }, { error = "x" } }) do
			with_runner({ start = function(world, operation)
				world.operation = operation()
				for name, value in pairs(change) do world.operation[name] = value end
				return world.operation
			end }, function(_, world) h.assert_eq(world.run(), false) end)
		end
		with_runner({ start = function(world, operation)
			world.operation = operation()
			world.operation.settled = true
			world.done({ exit_code = 0 })
			return world.operation
		end }, function(runner, world)
			h.assert_eq({ world.run(), #world.results, runner.is_settled() }, { true, 1, true }, "a program may be over at once")
		end)
	end)

	h.it("(runner-claims) is owed for good when nobody can say what started", function()
		for _, start in ipairs({ function() error("half made") end, function() return "x" end, function() return nil end }) do
			with_runner({ start = start }, function(runner, world)
				h.assert_eq({ world.run(), world.logs, runner.is_settled() }, { false, { "Process constructor did not return its native owner." }, false })
				world.done({ exit_code = 0 })
				h.assert_eq({ #world.results, runner.shutdown() }, { 0, false })
			end)
		end
	end)
end)

h.describe("process runner: its shutdown", function()
	h.it("(runner-claims) ends every program, tells nobody and starts nothing more", function()
		with_runner(nil, function(runner, world)
			h.assert_eq(runner.is_settled(), true)
			world.run()
			local authorized = world.starts[1][3].authorized
			h.assert_eq({ runner.shutdown(), world.operation.cancels, authorized() }, { false, 1, false })
			world.finish({ exit_code = 0 })
			h.assert_eq({ #world.results, runner.shutdown(), world.run(), #world.starts, world.logs }, { 0, true, false, 1, {} })
			h.assert_eq({ world.run(nil, nil, { 1 }), world.logs }, { false, {} }, "a refusal is no news either")
		end)
	end)

	h.it("(runner-claims) is over at once when the programs are", function()
		with_runner(nil, function(runner, world)
			world.run()
			world.on_cancel = function() world.settle() end
			h.assert_eq(runner.shutdown(), true)
		end)
	end)

	h.it("(runner-claims) says when a program could not be ended", function()
		with_runner(nil, function(runner, world)
			world.run()
			world.on_cancel = function() error("gone") end
			h.assert_eq({ runner.shutdown(), world.logs }, { false, { "Process cancellation did not return its native receipt." } })
		end)
	end)

	h.it("(runner-claims) ends a program it came upon while it started", function()
		with_runner({ start = function(world, operation)
			world.operation = operation()
			world.closing = world.shutdown()
			return world.operation
		end }, function(runner, world)
			world.shutdown = runner.shutdown
			h.assert_eq({ world.run(), world.closing, world.operation.cancels }, { false, false, 1 })
		end)
		with_runner(nil, function(runner, world)
			world.on_refresh = function() runner.shutdown() end
			h.assert_eq({ world.run(), #world.starts, #world.results, runner.is_settled() }, { false, 0, 0, true })
		end)
	end)
end)
