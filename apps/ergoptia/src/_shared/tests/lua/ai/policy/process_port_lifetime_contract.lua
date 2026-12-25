--- _shared/tests/lua/ai/policy/process_port_lifetime_contract.lua

--- ==============================================================================
--- MODULE: Process Port Lifetime Contract
--- DESCRIPTION:
--- The life of a request process_port.lua admitted: what is delivered and in which
--- order, what cancelling does, who holds an owner's slot and until when, and what
--- counts as running. A predicate or callback that cancels or restarts is included.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.ai.policy.process_port_fixture")

local NONE, SUCCESS, always = Fixture.NONE, Fixture.SUCCESS, Fixture.always
local say_yes, raise_true, callable = Fixture.say_yes, Fixture.raise_true, Fixture.callable
local new_world, new_manual_worker, expect = Fixture.new_world, Fixture.new_manual_worker, Fixture.expect

--- Registers the delivery of a result.
local function delivery_cases(helpers)
	helpers.describe("Process port: the end of a request", function()
		helpers.it("waits for the exit and the timer, then delivers once, before the listeners", function()
			local world = new_world()
			local operation = world.start()
			for _, name in ipairs({ "first", "second" }) do
				helpers.assert_eq(operation:on_settled(function() world.events[#world.events + 1] = name end), true)
			end
			world.exit(1, SUCCESS)
			expect(helpers, world, operation, { settled = false, received = 0 })
			world.close_timers()
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(world.events, { "result", "first", "second" })
		end)
		helpers.it("lets the callback start the same owner again", function()
			local world, again = new_world(), nil
			world.receive = function() again = again or world.start() end
			local operation = world.start()
			world.finish(1)
			expect(helpers, world, operation, { settled = true, current = false })
			expect(helpers, world, again, { settled = false, running = true })
		end)
		for _, case in ipairs({
			{ "every field", { ok = true, exit_code = 0, stdout = "o", stderr = "e", error = "x", signal = 9 },
				{ ok = true, exit_code = 0, stdout = "o", stderr = "e", error = "x", signal = 9 } },
			{ "a success only for a true ok", { ok = "yes", exit_code = 3 }, { ok = false, exit_code = 3 } },
			{ "a failure for a missing receipt", "nothing", { ok = false, exit_code = -1, stdout = "", stderr = "",
				error = "finite_process_receipt_missing" } },
		}) do
			helpers.it("reports " .. case[1], function()
				local world = new_world()
				world.start()
				world.finish(1, case[2])
				helpers.assert_eq(world.received, { case[3] })
			end)
		end
		helpers.it("reports the child's own result when the deadline killed it", function()
			local world = new_world()
			world.start({ timeout_ms = 50 })
			world.timers[1].tick()
			helpers.assert_eq(world.calls[1].cancels, 0, "before the deadline")
			world.timers[1].tick()
			helpers.assert_true(world.calls[1].cancels > 0, "at the deadline")
			world.calls[1].child.result = { ok = false, exit_code = 137, error = "killed" }
			world.exit(1)
			world.close_timers()
			helpers.assert_eq(world.received, { { ok = false, exit_code = 137, error = "killed" } })
		end)
	end)
end

--- Registers the listeners of a request's end.
local function listener_cases(helpers)
	helpers.describe("Process port: the listeners of a request", function()
		helpers.it("runs every listener despite exceptions, a late one at once, and only functions", function()
			local world, reached = new_world(), 0
			world.receive = function() error("callback") end
			local operation = world.start()
			local function listen() reached = reached + 1 end
			helpers.assert_eq(operation:on_settled(callable(listen)), false)
			operation:on_settled(function() error("listener") end)
			operation:on_settled(listen)
			world.finish(1)
			helpers.assert_eq(reached, 1)
			helpers.assert_eq({ operation:on_settled(callable(listen)), operation:on_settled(listen) }, { false, true })
			helpers.assert_eq(reached, 2)
			helpers.assert_eq(world.start().started, true)
		end)
		helpers.it("lets go of its listeners", function()
			local world, held = new_world(), setmetatable({}, { __mode = "k" })
			local operation = world.start()
			local function listen()
				local owned = {}
				held[owned] = true
				operation:on_settled(function() owned.told = true end)
			end
			listen()
			world.finish(1)
			-- A trace LuaJIT compiled meanwhile may name the listener as a constant
			if type(jit) == "table" then jit.flush() end
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_nil(next(held), "what the listener held is free")
		end)
	end)
end

--- Registers cancellation and revoked admissions.
local function cancellation_cases(helpers)
	helpers.describe("Process port: cancelling", function()
		for _, case in ipairs({ { "an admission", always }, { "no admission", NONE } }) do
			helpers.it("a request with " .. case[1] .. " signals the child and delivers nothing", function()
				local world = new_world()
				local operation = world.start({ authorized = case[2] })
				helpers.assert_eq(operation:cancel(), false, "a signal is no exit")
				helpers.assert_true(world.calls[1].cancels > 0, "the child was signalled")
				expect(helpers, world, operation, { settled = false, current = false, debt = "none" })
				expect(helpers, world, world.start({ callback = always }), { error = "finite_process_owner_busy" })
				world.finish(1)
				helpers.assert_eq(operation:cancel(), true)
				expect(helpers, world, operation, { settled = true, received = 0 })
			end)
		end
		helpers.it("stops asking the admission", function()
			local world, asked = new_world(), 0
			local operation = world.start({ authorized = function() asked = asked + 1 return true end })
			operation:cancel()
			asked = 0
			helpers.assert_eq(operation:is_current(), false)
			world.finish(1)
			helpers.assert_eq(asked, 0)
		end)
		for _, case in ipairs({
			{ "a finite request", false, false, "finite_worker_refused", 1 },
			{ "a cancelled request", false, true, "cancelled", 0 },
			{ "a service", true, false, "service_worker_refused", 1 },
		}) do
			helpers.it(case[1] .. " whose timer was refused says why it never started", function()
				local world = new_world()
				world.refuse_timer = true
				local operation = world.start({}, case[2])
				expect(helpers, world, operation, { running = false, settled = false })
				if case[3] then operation:cancel() end
				world.close_timers()
				expect(helpers, world, operation, { settled = true, calls = 0, error = case[4], received = case[5] })
			end)
		end
		helpers.it("from the admission asked at delivery suppresses the delivery", function()
			local manual = new_manual_worker()
			local world = new_world(manual)
			local operation, armed
			operation = world.start({ authorized = function()
				if armed then operation:cancel() end
				return true
			end })
			armed = true
			manual.settle()
			expect(helpers, world, operation, { settled = true, received = 0 })
		end)
		helpers.it("a request whose admission is revoked signals the child at the next tick", function()
			local world, admitted = new_world(), true
			local operation = world.start({ authorized = function() return admitted end })
			admitted = false
			helpers.assert_eq(operation:is_current(), false)
			world.timers[1].tick()
			helpers.assert_true(world.calls[1].cancels > 0, "the child was signalled")
			world.finish(1)
			expect(helpers, world, operation, { settled = true, received = 0 })
		end)
	end)
end

--- Registers the exclusion of a second request of one owner.
local function owner_cases(helpers)
	helpers.describe("Process port: one request per owner", function()
		for _, case in ipairs({ { "finite", false }, { "service", true } }) do
			helpers.it("a second " .. case[1] .. " request is refused until the first retired", function()
				local world = new_world()
				world.start({}, not case[2])
				for _ = 1, 2 do
					expect(helpers, world, world.start({}, case[2]), { error = case[1] .. "_process_owner_busy", calls = 1 })
				end
				helpers.assert_eq(world.start({ owner = "other" }, case[2]).started, true)
				world.finish(1)
				helpers.assert_eq(world.start({}, case[2]).started, true)
			end)
		end
		helpers.it("holds through the finite entry point, which is this same port", function()
			local Finite = require("ai.engine.policy.finite_process_port")
			helpers.assert_eq(type(Finite.new), "function")
			helpers.assert_true(Finite == require("ai.engine.policy.process_port"), "one module under both names")
		end)
		helpers.it("holds while the first request's admission starts another", function()
			local world, nested = new_world(), nil
			local operation = world.start({ authorized = function()
				nested = nested or world.start()
				return true
			end })
			helpers.assert_eq(nested.result.error, "finite_process_owner_busy")
			expect(helpers, world, operation, { started = true, calls = 1 })
		end)
	end)
end

--- Builds an is_running answering true except once.
--- @param at number The call answered otherwise.
--- @param answer function What that call runs.
--- @return function is_running
local function true_except(at, answer)
	local index = 0
	return function()
		index = index + 1
		if index == at then return answer() end
		return true
	end
end

--- Registers what counts as a running child and a current request, and the pid.
local function running_cases(helpers)
	local world, operation, admitted
	--- Starts one request whose admission can be revoked.
	local function begin()
		world, admitted = new_world(), true
		operation = world.start({ authorized = function() return admitted end })
		return world.calls[1].child
	end
	local function say_false() return false end
	local function revoke() admitted = false return true end
	local function cancel() operation:cancel() return true end
	local function retire() world.finish(1) return true end
	helpers.describe("Process port: a running child", function()
		for _, case in ipairs({
			{ "answers nothing", nil }, { "answers through a callable table", callable(always) },
			{ "says false", true_except(1, say_false) }, { "says false when asked again", true_except(2, say_false) },
			{ "says yes", true_except(1, say_yes) }, { "says yes when asked again", true_except(2, say_yes) },
			{ "raises", true_except(1, raise_true) }, { "raises when asked again", true_except(2, raise_true) },
			{ "revokes the admission", true_except(1, revoke) }, { "cancels the request", true_except(1, cancel) },
			{ "cancels the request when asked again", true_except(2, cancel) },
			{ "retires when asked again", true_except(2, retire) },
		}) do
			helpers.it("is not one that " .. case[1], function()
				begin().is_running = case[2]
				helpers.assert_eq(operation:is_running(), false)
			end)
		end
		helpers.it("is neither asked nor named once the request is cancelled", function()
			begin()
			helpers.assert_eq(operation:is_running(), true)
			operation:cancel()
			world.calls[1].running_checks = 0
			helpers.assert_eq(operation:is_running(), false)
			helpers.assert_nil(operation:pid())
			helpers.assert_eq(world.calls[1].running_checks, 0)
		end)
		for _, case in ipairs({
			{ "the first", function() return 1 end, 1 }, { "an odd", function() return 4243 end, 4243 },
			{ "a textual", function() return "12" end }, { "a null", function() return 0 end },
			{ "a negative", function() return -3 end }, { "a fractional", function() return 1.5 end },
			{ "a raised", function() error(5, 0) end }, { "no", nil },
			{ "a callable table's", callable(function() return 7 end) },
		}) do
			helpers.it(("with %s pid is known as %s"):format(case[1], tostring(case[3])), function()
				begin().pid = case[2]
				helpers.assert_eq(operation:pid(), case[3])
			end)
		end
		helpers.it("belongs to a request that is current until it retires, even inside its admission", function()
			local own, armed, asked = new_world(), false, 0
			local request = own.start({ authorized = function()
				asked = asked + 1
				if armed then armed = false own.finish(1) end
				return true
			end })
			helpers.assert_eq(request:is_current(), true)
			armed = true
			expect(helpers, own, request, { current = false })
			expect(helpers, own, request, { received = 1 })
			asked = 0
			helpers.assert_eq(request:is_current(), false)
			helpers.assert_eq(asked, 0, "a retired request does not ask its admission")
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	delivery_cases(helpers)
	listener_cases(helpers)
	cancellation_cases(helpers)
	owner_cases(helpers)
	running_cases(helpers)
end

return M
