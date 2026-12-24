--- _shared/tests/lua/ai/policy/process_port_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Process Port Behaviour Contract
--- DESCRIPTION:
--- Which requests process_port.lua admits, what it passes to the child, and what
--- a child, a worker or an injected port that breaks its promise changes. The
--- life of an admitted request is process_port_lifetime_contract.lua.
--- ==============================================================================

local M = {}

local ProcessPort = require("ai.engine.policy.process_port")
local SharedWorker = require("core.lifecycle.engine.native_worker_owner")
local Fixture = require("tests.lua.ai.policy.process_port_fixture")

local NONE, SUCCESS, always = Fixture.NONE, Fixture.SUCCESS, Fixture.always
local say_yes, raise_true, callable = Fixture.say_yes, Fixture.raise_true, Fixture.callable
local new_world, new_manual_worker, expect = Fixture.new_world, Fixture.new_manual_worker, Fixture.expect

--- Registers what the constructor accepts.
local function constructor_cases(helpers)
	local worker, process = { new = always }, { start = always }
	local NO_WORKER, NO_PROCESS = "shared worker required", "exact process port required"
	local NO_CADENCE = "positive finite retry required"
	helpers.describe("Process port: the injected ports", function()
		for _, case in ipairs({
			{ "no worker", NO_WORKER, nil, process, {} }, { "a worker without new", NO_WORKER, {}, process, {} },
			{ "no process port", NO_PROCESS, worker, nil, {} },
			{ "a process port without start", NO_PROCESS, worker, {}, {} },
			{ "no timers", "native timer port required", worker, process, nil },
			{ "a cadence of 0", NO_CADENCE, worker, process, {}, 0 },
			{ "a negative cadence", NO_CADENCE, worker, process, {}, -5 },
			{ "a fractional cadence", NO_CADENCE, worker, process, {}, 1.5 },
			{ "an endless cadence", NO_CADENCE, worker, process, {}, math.huge },
			{ "a cadence as text", NO_CADENCE, worker, process, {}, "25" },
		}) do
			helpers.it("refuse " .. case[1], function()
				local message = helpers.assert_throws(function() ProcessPort.new(case[3], case[4], case[5], case[6]) end)
				helpers.assert_contains(message, case[2])
			end)
		end
		for _, case in ipairs({ { nil, 25 }, { 1, 1 }, { 40, 40 } }) do
			helpers.it(("a cadence of %s polls every %d ms"):format(tostring(case[1]), case[2]), function()
				local world = new_world(nil, case[1])
				world.start()
				helpers.assert_eq({ world.timers[1].delay, world.timers[1].interval }, { case[2], case[2] })
			end)
		end
		helpers.it("are captured: replacing them later changes nothing", function()
			local api = { new = SharedWorker.new }
			local world = new_world(api)
			api.new, world.process.start = nil, nil
			helpers.assert_eq(world.start().started, true)
		end)
	end)
end

-- label, part, refused values, and the only API concerned when there is one
local REFUSED = {
	{ "a program that is missing, empty or holds NUL", "program", { NONE, "", "\0tool", "to\0ol" } },
	{ "arguments that are no list", "arguments", { "--flag", { "a", name = "b" }, { [1] = "a", [3] = "c" },
		{ [0] = "a", [2] = "b" }, { [-1] = "a", [2] = "b" }, { [0.5] = "a", [2] = "b" } } },
	{ "an argument that is no C text", "arguments", { { "a", 5 }, { "\0a" } } },
	{ "a callback that is no function", "callback", { NONE, "callback" } },
	{ "options that are no table", "options", { "owner" } },
	{ "a missing or unnamed owner", "owner", { NONE, "", 5 } },
	{ "a deadline that is no positive integer", "timeout_ms", { NONE, "100", 0, -1, 1.5, math.huge } },
	{ "an unbounded finite request", "timeout_ms", { false }, "finite" },
	{ "a bounded service", "timeout_ms", { 100 }, "service" },
	{ "a service without admission", "authorized", { NONE }, "service" },
	{ "an output bound that is no positive integer", "max_output_bytes", { "10", 0, -1, 1.5 } },
	{ "a tail choice that is no boolean", "capture_tail", { "yes" } },
	{ "an output listener that is no function", "on_output", { true } },
	{ "an environment that is no list of bindings", "env", { "A=1", { "A" }, { "=1" } } },
	{ "a directory that is no absolute path", "cwd", { "tmp", "", "/tmp\0x", 5 } },
}

--- Registers the refused requests.
local function refusal_cases(helpers)
	helpers.describe("Process port: a refused request", function()
		for _, kind in ipairs({ "finite", "service" }) do
			for _, case in ipairs(REFUSED) do
				if case[4] == nil or case[4] == kind then
					helpers.it(kind .. ": " .. case[1] .. " starts nothing and says so", function()
						for _, value in ipairs(case[3]) do
							local world = new_world()
							local operation = world.start({ [case[2]] = value }, kind == "service")
							expect(helpers, world, operation, { error = kind .. "_process_admission_invalid", settled = true,
								timers = 0, calls = 0, received = case[2] == "callback" and 0 or 1 })
							helpers.assert_eq(world.start().started, true, "the owner stays free")
						end
					end)
				end
			end
		end
		helpers.it("delivers a complete failure and answers every question", function()
			local world = new_world()
			local operation = world.start({ timeout_ms = 0 })
			helpers.assert_true(world.received[1] == operation.result, "the delivered result is the operation's")
			helpers.assert_eq(operation.result, { ok = false, exit_code = -1, stdout = "", stderr = "",
				error = "finite_process_admission_invalid" })
			expect(helpers, world, operation, { started = false, current = false, running = false })
			helpers.assert_eq(operation:cancel(), true, "there is nothing left to cancel")
		end)
		helpers.it("is recorded but not delivered without a valid admission and callback", function()
			local world = new_world()
			for _, changes in ipairs({ { authorized = true }, { timeout_ms = 0, authorized = function() return false end },
				{ callback = callable(function() world.receive(SUCCESS) end) } }) do
				expect(helpers, world, world.start(changes), { error = "finite_process_admission_invalid", received = 0 })
			end
		end)
	end)
end

--- Registers what an admitted request passes on.
local function admission_cases(helpers)
	helpers.describe("Process port: an admitted request", function()
		for _, case in ipairs({
			{ "no argument", "arguments", {}, {} },
			{ "several arguments", "arguments", { "a", "", "c" }, { "a", "", "c" } },
			{ "the default output bound", "max_output_bytes", nil, 65536 },
			{ "an output bound of 1", "max_output_bytes", 1, 1 },
			{ "a kept tail", "capture_tail", true, true }, { "no kept tail", "capture_tail", false, false },
			{ "an output listener", "on_output", always, always },
			{ "an environment", "env", { "A=1", "B=" }, { "A=1", "B=" } },
			{ "a directory", "cwd", "/srv", "/srv" }, { "the root directory", "cwd", "/", "/" },
			{ "the owner", "owner", nil, "owner" },
			{ "a deadline of 1 ms, kept by the worker", "timeout_ms", 1, nil },
		}) do
			helpers.it("starts the child with " .. case[1], function()
				local world = new_world()
				expect(helpers, world, world.start({ [case[2]] = case[3] }), { started = true, debt = "none" })
				local call = world.calls[1]
				helpers.assert_eq(call.program, "tool")
				helpers.assert_eq((case[2] == "arguments" and call or call.options)[case[2]], case[4])
			end)
		end
		helpers.it("keeps its arguments and environment when the caller edits its tables", function()
			local world, arguments, env = new_world(), { "before" }, { "A=before" }
			world.start({ arguments = arguments, env = env, authorized = function()
				arguments[1], env[1] = "after", "A=after"
				return true
			end })
			helpers.assert_eq({ world.calls[1].arguments, world.calls[1].options.env }, { { "before" }, { "A=before" } })
		end)
		helpers.it("needs no admission when finite", function()
			local world = new_world()
			expect(helpers, world, world.start({ authorized = NONE }), { running = true })
			world.finish(1)
			helpers.assert_eq(#world.received, 1)
		end)
		for _, case in ipairs({
			{ "false", function() return false end }, { "yes", say_yes }, { "an exception", raise_true },
		}) do
			helpers.it("starts no child when its admission answers " .. case[1], function()
				local world = new_world()
				local operation = world.start({ authorized = case[2] })
				world.close_timers()
				expect(helpers, world, operation, { calls = 0, settled = true, error = "finite_worker_refused", received = 0 })
			end)
		end
	end)
end

--- Registers what a refusing or malformed child changes.
local function child_debt_cases(helpers)
	local function without(name)
		return function(call) call.child[name] = nil return call.child end
	end
	helpers.describe("Process port: a child that breaks its promise", function()
		for _, case in ipairs({
			{ "nothing", function() return nil end }, { "a capability that is no table", always },
			{ "one that cannot be cancelled", without("cancel") }, { "one that never settles", without("is_settled") },
			{ "one nobody can listen to", without("on_settled") }, { "one raised", function(call) error(call.child, 0) end },
		}) do
			helpers.it("a start giving " .. case[1] .. " keeps the owner's slot for ever", function()
				local world = new_world()
				world.on_start = case[2]
				local operation = world.start()
				world.timers[1].tick()
				world.close_timers()
				expect(helpers, world, operation, { debt = "finite_process_unknown_acquisition_debt", started = false,
					running = false, settled = false })
				helpers.assert_eq(world.start().result.error, "finite_process_owner_busy")
			end)
		end
		for _, case in ipairs({ { "false", function() return false end }, { "yes", say_yes }, { "an exception", raise_true } }) do
			helpers.it("a listener answered by " .. case[1] .. " is replaced by polling", function()
				local world = new_world()
				world.on_start = function(call) call.child.on_settled = case[2] return call.child end
				local operation = world.start()
				expect(helpers, world, operation, { debt = "finite_process_settlement_listener_refused", running = true })
				world.finish(1)
				helpers.assert_eq(operation:is_settled(), false, "nobody was told")
				world.timers[1].tick()
				world.close_timers()
				expect(helpers, world, operation, { settled = true, debt = "none", received = 1 })
			end)
		end
		helpers.it("only a true started counts as started", function()
			local world = new_world()
			world.on_start = function(call) call.child.started = "yes" return call.child end
			helpers.assert_eq(world.start().started, false)
		end)
	end)
end

--- Registers what a refusing worker changes.
local function worker_debt_cases(helpers)
	helpers.describe("Process port: a worker that breaks its promise", function()
		for _, case in ipairs({
			{ "without run", { run = false } }, { "without stop", { stop = false } },
			{ "without when_settled", { when_settled = false } }, { "that is no table", nil, say_yes },
			{ "that is raised", nil, function(built) error(built, 0) end },
		}) do
			helpers.it("a worker " .. case[1] .. " refuses the request and frees the owner", function()
				local manual = new_manual_worker(case[2])
				local build = manual.new
				if case[3] then manual.new = function(capture, ports) return case[3](build(capture, ports)) end end
				local world = new_world(manual)
				for attempt = 1, 2 do
					local operation = world.start()
					expect(helpers, world, operation, { error = "finite_worker_construction_refused", received = attempt })
					helpers.assert_eq(operation:cancel(), true)
				end
				helpers.assert_nil(manual.handle, "nothing ran")
			end)
		end
		for _, case in ipairs({
			{ "raising while it runs", { run = raise_true } },
			{ "refusing the retirement listener", { when_settled = function() return false end } },
			{ "answering yes to the retirement listener", { when_settled = say_yes } },
			{ "raising on the retirement listener", { when_settled = raise_true } },
		}) do
			helpers.it("a worker " .. case[1] .. " keeps the owner's slot but can be stopped", function()
				local manual = new_manual_worker(case[2])
				local world = new_world(manual)
				local operation = world.start()
				expect(helpers, world, operation, { debt = "finite_worker_unknown_retirement_debt", running = false,
					settled = false })
				helpers.assert_eq(world.start().result.error, "finite_process_owner_busy")
				helpers.assert_eq(operation:cancel(), false)
				helpers.assert_eq(manual.stops, 1)
			end)
		end
		helpers.it("a worker that cannot be stopped is reported", function()
			local world = new_world(new_manual_worker({ stop = raise_true }))
			local operation = world.start()
			helpers.assert_eq(operation:cancel(), false)
			expect(helpers, world, operation, { debt = "finite_worker_stop_exception" })
		end)
		helpers.it("a worker that completes and then settles delivers once", function()
			local manual = new_manual_worker()
			local world = new_world(manual)
			local operation = world.start()
			manual.complete()
			expect(helpers, world, operation, { settled = true, received = 1 })
			manual.settle()
			helpers.assert_eq(#world.received, 1)
		end)
	end)
end

--- Starts one request up to its unstarted handle.
--- @return table world Its field told counts the calls of its function listener.
--- @return table handle
--- @return table operation
--- @return table manual The worker holding the handle.
local function begin_handle()
	local manual = new_manual_worker()
	local world = new_world(manual)
	world.told = 0
	function world.listener() world.told = world.told + 1 end
	local operation = world.start()
	return world, manual.handle, operation, manual
end

--- Registers what the worker reads from the runner handle.
local function handle_cases(helpers)
	helpers.describe("Process port: the handle given to the worker", function()
		helpers.it("owes nothing before it starts, and never starts once terminated", function()
			local world, handle = begin_handle()
			helpers.assert_eq({ handle.isSettled(), handle.terminate(), handle.start() }, { true, true, false })
			helpers.assert_eq(#world.calls, 0)
		end)
		helpers.it("does not start once its request is cancelled", function()
			local world, handle, operation, manual = begin_handle()
			helpers.assert_eq(manual.admission(), true)
			operation:cancel()
			helpers.assert_eq({ manual.admission(), handle.start() }, { false, false })
			helpers.assert_eq(#world.calls, 0)
		end)
		helpers.it("starts one child and tells its listeners once, when the child is gone", function()
			local world, handle, operation = begin_handle()
			helpers.assert_eq({ handle.start(), handle.start() }, { true, false })
			expect(helpers, world, operation, { calls = 1, cancels = 0 })
			helpers.assert_eq(handle.onSettled(callable(world.listener)), false)
			for _ = 1, 2 do helpers.assert_eq(handle.onSettled(world.listener), true) end
			helpers.assert_eq(handle.terminate(), false, "a signal is no exit")
			helpers.assert_eq({ world.calls[1].cancels, world.told }, { 1, 0 })
			world.exit(1)
			helpers.assert_eq(world.told, 2)
			helpers.assert_eq(handle.terminate(), true)
			helpers.assert_eq(world.told, 2, "listeners are told once")
			helpers.assert_eq(handle.onSettled(world.listener), true)
			helpers.assert_eq(world.told, 3, "a late listener is told at once")
		end)
	end)
end

--- Registers how the handle follows a child that ends or answers oddly.
local function handle_exit_cases(helpers)
	helpers.describe("Process port: the handle and its child's exit", function()
		helpers.it("tells its listeners of an exit only a termination could notice", function()
			local world, handle = begin_handle()
			handle.start()
			handle.onSettled(world.listener)
			world.calls[1].settled = true
			helpers.assert_eq(handle.terminate(), true)
			helpers.assert_eq(world.told, 1)
		end)
		helpers.it("terminated while the child starts, signals the child it then receives", function()
			local world, handle, operation = begin_handle()
			local seen
			world.on_start = function(call)
				seen = { handle.start(), handle.isSettled(), handle.terminate() }
				return call.child
			end
			helpers.assert_eq(handle.start(), true)
			helpers.assert_eq(seen, { false, false, false })
			expect(helpers, world, operation, { calls = 1, cancels = 1 })
		end)
		helpers.it("tells an early listener of a child that ended while starting", function()
			local world, handle = begin_handle()
			world.on_start = function(call)
				handle.onSettled(world.listener)
				call.settled = true
				return call.child
			end
			handle.start()
			helpers.assert_eq(world.told, 1)
		end)
		helpers.it("is settled by nothing but a child answering true", function()
			for _, answer in ipairs({ say_yes, raise_true }) do
				local world, handle = begin_handle()
				handle.start()
				world.calls[1].child.is_settled = answer
				helpers.assert_eq(handle.isSettled(), false)
			end
			local world, handle = begin_handle()
			world.on_start = function() return nil end
			helpers.assert_eq({ handle.start(), handle.isSettled() }, { false, false }, "a child it cannot hold")
		end)
		helpers.it("reports the exit code, or -1 when the child gave none", function()
			local world, handle, _, manual = begin_handle()
			handle.start()
			for _, code in ipairs({ 7, "7" }) do world.calls[1].done({ exit_code = code }) end
			helpers.assert_eq(manual.statuses, { 7, -1 })
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	constructor_cases(helpers)
	refusal_cases(helpers)
	admission_cases(helpers)
	child_debt_cases(helpers)
	worker_debt_cases(helpers)
	handle_cases(helpers)
	handle_exit_cases(helpers)
end

return M
