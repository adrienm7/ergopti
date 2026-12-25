--- tests/unit/ai/engine/prediction/check/test_perform_check_surface.lua

--- ==============================================================================
--- MODULE: The Tooltip Around A Prediction Request
--- DESCRIPTION:
--- The loading surface a request shows before its backend call, the rows it
--- keeps from the previous answer, and how the request is abandoned when one of
--- the stages between them fails or loses it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("tests.support.ai.perform_check_fixture")

-- What follows the refusals once the request took its number.
local DISPATCH = { "settings", "loading", "clock", "chain", "callbacks", "fetch" }

--- Returns the dispatch stages up to and including one.
--- @param last string
--- @return table prefix
local function dispatch_through(last)
	local prefix = {}
	for _, stage in ipairs(DISPATCH) do
		prefix[#prefix + 1] = stage
		if stage == last then return prefix end
	end
	error("unknown stage " .. last)
end

--- Returns the stages reached from the first settings read on.
--- @param fx table
--- @return table stages
local function dispatched(fx)
	local stages
	for _, stage in ipairs(fx.stages) do
		if stage == "settings" and stages == nil then stages = {} end
		if stages then stages[#stages + 1] = stage end
	end
	return stages or {}
end


helpers.describe("perform_check: the loading surface", function()
	helpers.it("shows the localised spinner in the loading colour, then times the chain", function()
		Check.run({}, function(fx)
			local colour, asked = { red = 1 }, nil
			fx.tooltip.tint = function(role) asked = role; return colour end
			fx.i18n.get = function(key) return "<" .. key .. ">" end
			fx.now = 1234.5
			fx.engine.perform_check(false)
			local args = fx.args.loading
			helpers.assert_eq({ args[1], args[2] }, { "<llm.generating>", true })
			helpers.assert_true(rawequal(args[3], colour))
			helpers.assert_eq(asked, "ai_loading")
			helpers.assert_eq(fx.args.chain[1], 1234.5)
			helpers.assert_eq(dispatched(fx), { "settings", "loading", "clock", "chain", "callbacks", "fetch", "clock" })
		end)
	end)

	helpers.it("keeps the shown rows, as placeholders, while a new request runs", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			fx.answer(" one", " two")
			helpers.assert_nil(fx.engine.get_predictions()[1]._is_stream_placeholder)
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.loading_calls, 1, "the rows are not replaced by a spinner")
			helpers.assert_eq(fx.engine.is_visible(), true)
			local rows = fx.engine.get_predictions()
			helpers.assert_eq(#rows, 2)
			for _, row in ipairs(rows) do helpers.assert_eq(row._is_stream_placeholder, true) end
			local context = fx.args.callbacks[1]
			helpers.assert_true(rawequal(context.pending_predictions_ref.value, rows))
			helpers.assert_eq(context.predictions_visible_ref.value, true)
		end)
	end)

	helpers.it("starts the handler with nothing on offer after a spinner", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			local context = fx.args.callbacks[1]
			helpers.assert_eq(#context.pending_predictions_ref.value, 0)
			helpers.assert_eq(context.predictions_visible_ref.value, false)
		end)
	end)

	helpers.it("leaves the shown rows final when the chain timing refuses the new request", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			fx.answer(" one")
			local row = fx.engine.get_predictions()[1]
			fx.answers.chain = function() return false end
			fx.engine.perform_check(true)
			helpers.assert_nil(row._is_stream_placeholder)
			helpers.assert_eq(fx.engine.is_visible(), false, "the failed request takes the surface down")
		end)
	end)
end)


helpers.describe("perform_check: a request lost while it is being sent", function()
	for _, stage in ipairs({ "loading", "chain", "callbacks" }) do
		helpers.it("stops when a reset lands during the " .. stage .. " stage", function()
			Check.run({}, function(fx)
				fx.hooks[stage] = function() fx.engine.reset() end
				fx.engine.perform_check(false)
				helpers.assert_eq(dispatched(fx), dispatch_through(stage))
				helpers.assert_eq(fx.logged("start"), 0, "a request that never leaves is not announced")
				helpers.assert_eq(fx.logged("error"), 0, "a superseded request is no failure")
				helpers.assert_eq(fx.hides, 1, "only the reset itself takes the surface down")
			end)
		end)

		helpers.it("stops when its timer loses the check during the " .. stage .. " stage", function()
			Check.run({}, function(fx)
				local current = true
				fx.hooks[stage] = function() current = false end
				fx.engine.perform_check(false, nil, function() return current end)
				helpers.assert_eq(dispatched(fx), dispatch_through(stage))
				helpers.assert_eq(fx.logged("start"), 0)
			end)
		end)

		helpers.it("stops when the runtime closes during the " .. stage .. " stage", function()
			Check.run({}, function(fx)
				fx.hooks[stage] = function() fx.engine.set_runtime_guard(function() return false end) end
				fx.engine.perform_check(false)
				helpers.assert_eq(dispatched(fx), dispatch_through(stage))
				helpers.assert_eq(fx.logged("start"), 0)
			end)
		end)
	end

	helpers.it("does not mark the previous rows for a request lost during the chain timing", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			fx.answer(" one")
			local row = fx.engine.get_predictions()[1]
			fx.hooks.chain = function() fx.engine.reset() end
			fx.engine.perform_check(true)
			helpers.assert_nil(row._is_stream_placeholder)
		end)
	end)

	helpers.it("does not call the backend for a request reset by its own announcement", function()
		Check.run({}, function(fx)
			fx.log_hook = function(record)
				if record.level ~= "start" then return false end
				fx.engine.reset()
				return true
			end
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.fetches, 0)
			helpers.assert_eq(fx.logged("info", "reason=reset"), 1, "an announced request is closed in the log")
		end)
	end)
end)


helpers.describe("perform_check: a stage that fails", function()
	for _, case in ipairs({
		{ stage = "loading", label = "loading render", answer = function() return false end, detail = "false" },
		{ stage = "loading", label = "loading render", answer = function() return "shown" end, detail = "shown" },
		{ stage = "loading", label = "loading render", answer = function() error("no canvas") end, detail = "no canvas" },
		{ stage = "chain", label = "chain timing", answer = function() return nil end, detail = "nil" },
		{ stage = "chain", label = "chain timing", answer = function() return 1 end, detail = "1" },
		{ stage = "chain", label = "chain timing", answer = function() error("no clock") end, detail = "no clock" },
		{ stage = "callbacks", label = "callback construction", answer = function() error("no parser") end,
			detail = "no parser" },
		{ stage = "callbacks", label = "callback construction", answer = function() return nil, nil, function() end end,
			detail = "invalid callback set" },
		{ stage = "callbacks", label = "callback construction", answer = function() return nil, function() end, nil end,
			detail = "invalid callback set" },
		{ stage = "fetch", label = "backend dispatch", answer = function() error("no socket") end, detail = "no socket" },
	}) do
		helpers.it(string.format("abandons the request when %s answers %s", case.label, case.detail), function()
			Check.run({}, function(fx)
				fx.answers[case.stage] = case.answer
				fx.engine.perform_check(false)
				helpers.assert_eq(dispatched(fx), dispatch_through(case.stage))
				helpers.assert_eq(fx.logged("error"), 1, "one failure, one error")
				helpers.assert_eq(fx.logged("error", "'" .. case.label .. "'"), 1)
				helpers.assert_eq(fx.logged("error", case.detail), 1)
				helpers.assert_eq(fx.hides, 1)
				helpers.assert_eq(fx.engine.has_pending_work(), false)
				helpers.assert_eq(fx.logged("info", "cancelled"), 0,
					"a request reported as failed is not reported as cancelled too")
			end)
		end)
	end

	helpers.it("tells the handler whether the failed request was taken down", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			local context = fx.args.callbacks[1]
			helpers.assert_eq(context.on_ui_unavailable("final render", "refused"), true)
			helpers.assert_eq(fx.logged("error", "'final render'"), 1)
			helpers.assert_eq(context.on_ui_unavailable("final render", "refused"), false,
				"a request already gone has nothing to take down")
			helpers.assert_eq(fx.logged("error", "'final render'"), 1)
			helpers.assert_eq(fx.hides, 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", reset = function() return false end, detail = "false" },
		{ name = "raises", reset = function() error("reset broke") end, detail = "reset broke" },
	}) do
		helpers.it("reports a cleanup that " .. case.name, function()
			Check.run({}, function(fx)
				fx.engine.perform_check(true)
				fx.engine.reset = case.reset
				helpers.assert_eq(fx.args.callbacks[1].on_ui_unavailable("final render", "refused"), false)
				helpers.assert_eq(fx.logged("error", "cleanup did not commit after 'final render'"), 1)
				helpers.assert_eq(fx.logged("error", case.detail), 1)
			end)
		end)
	end

	helpers.it("leaves alone the request that its own error report let in", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(true)
			local context = fx.args.callbacks[1]
			fx.log_hook = function(record)
				if record.level ~= "error" then return false end
				fx.engine.perform_check(true)
				return true
			end
			helpers.assert_eq(context.on_ui_unavailable("final render", "refused"), false)
			helpers.assert_eq(fx.hides, 0)
			helpers.assert_eq(fx.engine.ai_activity(), "explicit", "the newer request is still current")
		end)
	end)
end)
