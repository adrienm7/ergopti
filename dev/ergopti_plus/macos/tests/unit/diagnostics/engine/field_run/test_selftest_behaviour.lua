--- tests/unit/diagnostics/engine/field_run/test_selftest_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Selftest Window Behaviour
--- DESCRIPTION:
--- Pins the one-owner rule of the scratch window: which ids are accepted, the
--- exact refusals, the generation each publication returns and the retraction
--- that must name it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_run.selftest" }

--- Loads a fresh module with a recording logger.
local function with_selftest(body)
	helpers.with_stub_scope(MODULES, function()
		local lines = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success" }) do
			logger[level] = function(tag, message, ...)
				lines[#lines + 1] = level .. "|" .. tag .. "|" .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["diagnostics.engine.field_run.selftest"] = nil
		body(require("diagnostics.engine.field_run.selftest"), lines)
	end)
end

--- The message a raising call carries.
local function refusal(fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, "the call must raise")
	return tostring(err)
end

helpers.describe("field run selftest window", function()
	helpers.it("starts with no window and no publication", function()
		with_selftest(function(M)
			helpers.assert_nil(M.window_id())
			helpers.assert_eq(M.generation(), 0)
		end)
	end)

	helpers.it("accepts a positive integer id and refuses everything else", function()
		with_selftest(function(M)
			for _, bad in ipairs({ 0, -1, 1.5, 2.0, "7" }) do
				helpers.assert_contains(refusal(M.publish, bad), "window_id must be a positive integer")
			end
			helpers.assert_nil(M.window_id())
			helpers.assert_eq(M.generation(), 0)
			helpers.assert_eq(M.publish(1), 1)
			helpers.assert_eq(M.window_id(), 1)
			helpers.assert_eq(M.generation(), 1)
		end)
	end)

	helpers.it("refuses a second publication and keeps the first window", function()
		with_selftest(function(M)
			M.publish(41)
			helpers.assert_contains(refusal(M.publish, 42), "a selftest window is already published")
			helpers.assert_eq(M.window_id(), 41)
			helpers.assert_eq(M.generation(), 1)
		end)
	end)

	helpers.it("retracts only the publication it names, then numbers the next one", function()
		with_selftest(function(M, lines)
			helpers.assert_contains(refusal(M.retract, 0), "not the published selftest window")
			local first = M.publish(41)
			helpers.assert_contains(refusal(M.retract, first + 1), "not the published selftest window")
			helpers.assert_eq(M.window_id(), 41)
			M.retract(first)
			helpers.assert_nil(M.window_id())
			helpers.assert_eq(M.generation(), 1)
			helpers.assert_contains(refusal(M.retract, first), "not the published selftest window")
			local second = M.publish(9)
			helpers.assert_eq(second, 2)
			helpers.assert_contains(refusal(M.retract, first), "not the published selftest window")
			M.retract(second)
			local tag = "diagnostics.engine.field_run.selftest"
			helpers.assert_eq(lines, {
				"start|" .. tag .. "|Selftest window 41 published for run 1.",
				"success|" .. tag .. "|Selftest window of run 1 retracted.",
				"start|" .. tag .. "|Selftest window 9 published for run 2.",
				"success|" .. tag .. "|Selftest window of run 2 retracted.",
			})
		end)
	end)
end)
