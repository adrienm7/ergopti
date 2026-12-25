--- tests/unit/ai/engine/prediction/check/test_perform_check_answers.lua

--- ==============================================================================
--- MODULE: Answers To A Prediction Request
--- DESCRIPTION:
--- How the callbacks perform_check gives the backend reach the streaming
--- handler, when their result is published, and when a late answer is dropped:
--- superseded, reset, runtime closed, or sent with settings that changed since.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("tests.support.ai.perform_check_fixture")

--- Sends a request whose handler callbacks are recorded instead of the real ones.
--- @param fx table
--- @param on_call function|nil Runs inside each callback with its name and context.
--- @param guard function|nil Owner probe of the check.
--- @return table calls Recorded calls, in order.
local function record_callbacks(fx, on_call, guard)
	local calls = {}
	fx.answers.callbacks = function(context)
		local function recorder(name)
			return function(...)
				calls[#calls + 1] = { name = name, args = table.pack(...) }
				if on_call then on_call(name, context) end
			end
		end
		return recorder("partial"), recorder("success"), recorder("failure")
	end
	fx.engine.perform_check(false, nil, guard)
	return calls
end


helpers.describe("prediction answers: delivery", function()
	helpers.it("hands every callback the backend's own arguments", function()
		Check.run({}, function(fx)
			local calls = record_callbacks(fx)
			local predictions, stream = {}, { concurrent = true }
			fx.on_partial("text so far", stream)
			fx.on_success(predictions, 42, false, true)
			fx.on_success(nil, nil, nil, nil)
			fx.on_fail("ignored")
			helpers.assert_eq(#calls, 4)
			helpers.assert_eq(calls[1].name, "partial")
			helpers.assert_eq(calls[1].args[1], "text so far")
			helpers.assert_true(rawequal(calls[1].args[2], stream), "the stream is told by identity")
			helpers.assert_eq(calls[2].name, "success")
			helpers.assert_true(rawequal(calls[2].args[1], predictions))
			helpers.assert_eq({ calls[2].args[2], calls[2].args[3], calls[2].args[4] }, { 42, false, true })
			helpers.assert_eq(calls[3].args.n, 4, "trailing nils are kept")
			helpers.assert_eq(calls[4].name, "failure")
			helpers.assert_eq(calls[4].args.n, 0)
		end)
	end)

	for _, name in ipairs({ "partial", "success", "failure" }) do
		helpers.it("publishes what the " .. name .. " callback put on offer", function()
			Check.run({}, function(fx)
				local offered = { { to_type = " next", deletes = 0 } }
				record_callbacks(fx, function(_, context)
					context.pending_predictions_ref.value = offered
					context.predictions_visible_ref.value = true
				end)
				helpers.assert_eq(fx.engine.is_visible(), false)
				fx[({ partial = "on_partial", success = "on_success", failure = "on_fail" })[name]]("answer")
				helpers.assert_true(rawequal(fx.engine.get_predictions(), offered))
				helpers.assert_eq(fx.engine.is_visible(), true)
			end)
		end)

		helpers.it("publishes nothing when a reset lands inside the " .. name .. " callback", function()
			Check.run({}, function(fx)
				record_callbacks(fx, function(_, context)
					context.pending_predictions_ref.value = { { to_type = " ghost", deletes = 0 } }
					context.predictions_visible_ref.value = true
					fx.engine.reset()
				end)
				fx[({ partial = "on_partial", success = "on_success", failure = "on_fail" })[name]]("answer")
				helpers.assert_eq(#fx.engine.get_predictions(), 0)
				helpers.assert_eq(fx.engine.is_visible(), false, "Tab must not type a text nobody saw")
			end)
		end)

		helpers.it("names the " .. name .. " callback that raised and abandons its request", function()
			Check.run({}, function(fx)
				record_callbacks(fx, function() error("handler broke") end)
				fx[({ partial = "on_partial", success = "on_success", failure = "on_fail" })[name]]("answer")
				helpers.assert_eq(fx.logged("error", "'" .. name .. " callback'"), 1)
				helpers.assert_eq(fx.logged("error", "handler broke"), 1)
				helpers.assert_eq(fx.hides, 1)
			end)
		end)
	end

	helpers.it("accepts an answer that comes before the backend call returns", function()
		Check.run({}, function(fx)
			local calls
			fx.hooks.fetch = function() fx.on_success({}, 1, true) end
			calls = record_callbacks(fx, nil, function() return true end)
			helpers.assert_eq(#calls, 1)
		end)
	end)
end)


helpers.describe("prediction answers: late ones", function()
	helpers.it("accepts an answer long after the timer that asked has finished", function()
		Check.run({}, function(fx)
			fx.engine.start_timer(0.5)
			fx.armed_timers()[1]:fire()
			helpers.assert_eq(fx.fetches, 1)
			fx.answer(" next words")
			helpers.assert_eq(#fx.engine.get_predictions(), 1,
				"the timer's probe answers false once its callback returned")
		end)
	end)

	helpers.it("drops an answer given inside a backend call whose check lost its timer", function()
		Check.run({}, function(fx)
			local current = true
			fx.hooks.fetch = function()
				current = false
				fx.on_success({}, 1, true)
			end
			local calls = record_callbacks(fx, nil, function() return current end)
			helpers.assert_eq(#calls, 0)
		end)
	end)

	for _, case in ipairs({
		{ name = "after a reset", retire = function(fx) fx.engine.reset() end },
		{ name = "after a newer request", retire = function(fx) fx.engine.perform_check(true) end },
		{ name = "while the runtime is closed", retire = function(fx)
			fx.engine.set_runtime_guard(function() return false end)
		end },
	}) do
		helpers.it("does not reach the handler " .. case.name, function()
			Check.run({}, function(fx)
				local calls = record_callbacks(fx)
				local on_partial, on_success, on_fail = fx.on_partial, fx.on_success, fx.on_fail
				case.retire(fx)
				on_partial("text")
				on_success({}, 1, true)
				on_fail()
				helpers.assert_eq(#calls, 0)
			end)
		end)
	end

	helpers.it("closes the request in the log when the handler reports its end", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			fx.args.callbacks[1].on_request_terminal()
			fx.engine.reset()
			helpers.assert_eq(fx.logged("info", "cancelled"), 0, "an ended request is not cancelled")
		end)
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			fx.engine.reset()
			helpers.assert_eq(fx.logged("info", "cancelled"), 1, "one still running is")
		end)
	end)
end)


helpers.describe("prediction answers: settings changed since the request", function()
	helpers.it("keeps the request while its settings are the same", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			local revision = fx.engine.current_request_revision()
			helpers.assert_eq(fx.args.fetch[11](), revision)
			helpers.assert_eq(fx.engine.current_request_revision(), revision)
			helpers.assert_eq(fx.hides, 0)
		end)
	end)

	helpers.it("retires the request once, naming what changed", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			local revision = fx.engine.current_request_revision()
			fx.answers.settings = function() return { backend = "ollama", model = "other-model" } end
			local read_id = fx.args.fetch[11]
			helpers.assert_eq(read_id(), revision + 1, "the backend sees that its request is no longer current")
			helpers.assert_eq(fx.logged("info",
				"its model changed while it was in flight (request=" .. revision .. ")"), 1)
			helpers.assert_eq(fx.logged("info", "cancelled"), 0, "one line tells why it ended")
			helpers.assert_eq(fx.hides, 1)
			helpers.assert_eq(fx.engine.has_pending_work(), false)
			fx.forget()
			helpers.assert_eq(read_id(), revision + 1)
			helpers.assert_eq(fx.count("settings"), 0, "a retired request has no settings to compare")
			helpers.assert_eq(fx.hides, 1)
		end)
	end)

	helpers.it("drops the answer when the setting changed during the wait", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false)
			fx.answers.settings = function() return { backend = "mlx", model = "test-model" } end
			fx.answer(" next words")
			helpers.assert_eq(#fx.engine.get_predictions(), 0)
			helpers.assert_eq(fx.logged("info", "its backend changed"), 1)
			helpers.assert_eq(fx.logged("error"), 0)
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", reset = function() return false end, detail = "false" },
		{ name = "raises", reset = function() error("reset broke") end, detail = "reset broke" },
	}) do
		helpers.it("reports a retirement whose reset " .. case.name, function()
			Check.run({}, function(fx)
				fx.engine.perform_check(false)
				fx.answers.settings = function() return { backend = "ollama", model = "other-model" } end
				fx.engine.reset = case.reset
				fx.args.fetch[11]()
				helpers.assert_eq(fx.logged("error", "did not reset the pipeline: "), 1)
				helpers.assert_eq(fx.logged("error", case.detail), 1)
			end)
		end)
	end
end)
