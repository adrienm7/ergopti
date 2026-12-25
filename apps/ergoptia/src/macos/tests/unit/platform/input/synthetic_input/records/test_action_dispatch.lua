--- tests/unit/platform/input/synthetic_input/records/test_action_dispatch.lua

--- ==============================================================================
--- MODULE: Synthetic Input Action Dispatch Tests
--- DESCRIPTION:
--- Each action handed to Quartz publishes one new epoch, and every registered
--- listener learns the latest one after the callback; a failing listener is
--- retried ever later, then left alone until the next action.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- Hands one action over, settling its transaction.
--- @param synthetic table Adapter.
--- @param effect string|nil Transaction effect.
--- @param method string|nil Emitter name.
local function act(synthetic, effect, method)
	local tx = synthetic.begin("unit.action", effect or "action")
	local batch = synthetic.begin_callback(tx)
	synthetic[method or "keyStroke"](batch, {}, "a")
	synthetic.finish_callback(batch, true)
	synthetic.seal(tx)
end

--- Fires the pending listener dispatch and returns its delay, or nil.
--- @param fixture table Native fixture.
--- @return number|nil delay
local function dispatch(fixture)
	local handle = fixture.delayed_handles[3]
	if not handle.running then return nil end
	local entry = handle.entry
	for index, candidate in ipairs(fixture.timers) do
		if candidate == entry then table.remove(fixture.timers, index) break end
	end
	entry.callback()
	return entry.delay
end

helpers.describe("synthetic input: the action epoch", function()
	helpers.it("changes once per handed-off action, never for what stays reversible", function()
		World.run(nil, function(synthetic, fixture)
			local epoch, time = synthetic.current_action_epoch()
			assert_eq(time, nil, "no action yet, so no action time")
			act(synthetic, "replacement")
			act(synthetic, "action", "loopbackKeyStroke")
			local empty = synthetic.begin("unit.empty", "action")
			synthetic.finish_callback(synthetic.begin_callback(empty), true)
			local discarded = synthetic.begin_callback(empty)
			synthetic.keyStroke(discarded, {}, "a")
			synthetic.discard_batch(discarded)
			assert_eq(synthetic.current_action_epoch() == epoch, true, "none of these moved the cursor")
			assert_eq(synthetic.stats().action_handoffs, 0, "none is counted")

			local tx = synthetic.begin("unit.two-batches", "action")
			local first, second = synthetic.begin_callback(tx), synthetic.begin_callback(tx)
			synthetic.keyStroke(first, {}, "a")
			synthetic.keyStroke(second, {}, "b")
			synthetic.finish_callback(first, true)
			local after = synthetic.current_action_epoch()
			assert_eq(after ~= epoch, true, "the action publishes an epoch")
			synthetic.finish_callback(second, true)
			local latest, at = synthetic.current_action_epoch()
			assert_eq(latest == after, true, "one logical action, one epoch")
			assert_eq(synthetic.stats().action_handoffs, 1, "counted once")
			assert_eq(at, fixture.timer.absoluteTime() / 1000000, "its time is in milliseconds")
		end)
	end)

	helpers.it("still publishes the action when the clock cannot be read", function()
		for label, break_clock in pairs({
			raises = function(fixture) fixture.absolute_time_throws = true end,
			["answers text"] = function(fixture) fixture.options.absolute_time = "soon" end,
		}) do
			World.run(nil, function(synthetic, fixture)
				act(synthetic)
				local epoch = synthetic.current_action_epoch()
				break_clock(fixture)
				act(synthetic)
				local latest, time = synthetic.current_action_epoch()
				assert_eq(latest ~= epoch, true, label .. ": the epoch advances")
				assert_eq(time, nil, label .. ": the older time is not reused")
			end)
		end
	end)
end)

helpers.describe("synthetic input: action listeners", function()
	helpers.it("receive the latest epoch and its time, by name order, once", function()
		World.run(nil, function(synthetic, fixture)
			local seen = {}
			for _, id in ipairs({ "c", "a", "d", "b" }) do
				synthetic.register_action_listener(id, function(token, time)
					seen[#seen + 1] = { id, token == synthetic.current_action_epoch(), time }
				end)
			end
			assert_eq(dispatch(fixture), nil, "nothing to tell before an action")
			act(synthetic)
			act(synthetic)
			assert_eq(#seen, 0, "listeners never run inside the callback")
			assert_eq(dispatch(fixture), 0, "they run right after it")
			local time = fixture.timer.absoluteTime() / 1000000
			assert_eq(seen, { { "a", true, time }, { "b", true, time }, { "c", true, time },
				{ "d", true, time } }, "every listener, in name order, with the latest action only")
			assert_eq(dispatch(fixture), nil, "an acknowledged epoch is not told again")
		end)
	end)

	helpers.it("wait for no dispatcher when nobody listens", function()
		World.run(nil, function(synthetic, fixture)
			synthetic.register_action_listener("gone", function() end)
			synthetic.unregister_action_listener("gone")
			act(synthetic)
			assert_eq(dispatch(fixture), nil, "no listener, no wake")
		end)
	end)
end)

helpers.describe("synthetic input: failing action listeners", function()
	helpers.it("retry a failing listener ever later, then leave it until the next action", function()
		World.run(nil, function(synthetic, fixture)
			local failing, healthy = 0, 0
			local broken = true
			synthetic.register_action_listener("failing", function()
				failing = failing + 1
				if broken then error("listener exploded") end
			end)
			synthetic.register_action_listener("healthy", function() healthy = healthy + 1 end)
			act(synthetic)
			local delays = {}
			for _ = 1, 10 do
				local delay = dispatch(fixture)
				if delay == nil then break end
				delays[#delays + 1] = delay
			end
			assert_eq(delays, { 0, 0.05, 0.1, 0.2, 0.4 }, "the delay doubles at each attempt")
			assert_eq({ failing, healthy }, { 5, 1 }, "a failure never repeats a listener that succeeded")
			assert_eq(World.logged(fixture, "error"), 6, "each failure and the final give-up are logged")

			act(synthetic)
			assert_eq(dispatch(fixture), 0, "a new action gives it a new chance")
			assert_eq({ failing, healthy }, { 6, 2 }, "both hear of it")
			assert_eq(dispatch(fixture), 0.05, "with the first delay again")
			broken = false
			assert_eq(dispatch(fixture), 0.1, "until it succeeds")
			assert_eq(dispatch(fixture), nil, "then it is not called again")
			assert_eq({ failing, healthy }, { 8, 2 }, "final calls")
		end)
	end)

	helpers.it("never wait longer than the longest retry delay", function()
		World.run(nil, function(synthetic, fixture)
			synthetic.ACTION_LISTENER_MAX_ATTEMPTS = 8
			synthetic.register_action_listener("failing", function() error("listener exploded") end)
			act(synthetic)
			local delays = {}
			for index = 1, 8 do delays[index] = dispatch(fixture) end
			assert_eq(delays, { 0, 0.05, 0.1, 0.2, 0.4, 0.8, 0.8, 0.8 }, "bounded retry delays")
			assert_eq(dispatch(fixture), nil, "and a bounded number of them")
		end)
	end)

	helpers.it("use the shortest delay when several listeners fail", function()
		World.run(nil, function(synthetic, fixture)
			local early_failures = 1
			synthetic.register_action_listener("a-late", function()
				if early_failures > 0 then
					early_failures = early_failures - 1
					error("fails first")
				end
			end)
			synthetic.register_action_listener("b-always", function() error("fails always") end)
			act(synthetic)
			assert_eq(dispatch(fixture), 0, "first attempt")
			assert_eq(dispatch(fixture), 0.05, "both failed once")
			-- A listener registered now starts its own count beside the older failure.
			synthetic.register_action_listener("c-new", function() error("fails too") end, {})
			assert_eq(dispatch(fixture), 0, "the new listener catches up at once")
			assert_eq(dispatch(fixture), 0.05, "its first retry is due before the older one's third")
		end)
	end)
end)

helpers.describe("synthetic input: listeners that change things while they run", function()
	helpers.it("hear at once of an action made meanwhile", function()
		World.run(nil, function(synthetic, fixture)
			local tokens = {}
			synthetic.register_action_listener("unit", function(token)
				tokens[#tokens + 1] = token
				if #tokens == 1 then act(synthetic) end
			end)
			act(synthetic)
			assert_eq(dispatch(fixture), 0, "the first action")
			assert_eq(dispatch(fixture), 0, "the second one follows without a retry delay")
			assert_eq(#tokens, 2, "both are heard")
			assert_eq(tokens[2] == synthetic.current_action_epoch(), true, "the latest one last")
			assert_eq(dispatch(fixture), nil, "nothing is left")
		end)
	end)

	helpers.it("are told again when they register anew while running", function()
		World.run(nil, function(synthetic, fixture)
			local before = synthetic.current_action_epoch()
			local old, new = 0, 0
			synthetic.register_action_listener("unit", function()
				old = old + 1
				synthetic.register_action_listener("unit", function() new = new + 1 end, before)
			end)
			act(synthetic)
			for _ = 1, 3 do dispatch(fixture) end
			assert_eq({ old, new }, { 1, 1 }, "the replacement is not taken for already told")
		end)
	end)

	helpers.it("are tried again by the handoff's own timer when the dispatcher refused", function()
		World.run(nil, function(synthetic, fixture)
			local calls = 0
			synthetic.register_action_listener("unit", function() calls = calls + 1 end)
			local handle = fixture.delayed_handles[3]
			local start, refusals = handle.start, 0
			function handle:start(delay)
				if refusals == 0 then
					refusals = refusals + 1
					return false
				end
				return start(self, delay)
			end
			act(synthetic)
			World.settle(fixture)
			assert_eq(calls, 1, "no further key is needed")
			assert_eq(World.logged(fixture, "error"), 1, "the refusal is logged")
		end)
	end)
end)
