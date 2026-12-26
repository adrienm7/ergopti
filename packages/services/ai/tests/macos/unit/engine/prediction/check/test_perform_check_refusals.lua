--- tests/unit/ai/engine/prediction/check/test_perform_check_refusals.lua

--- ==============================================================================
--- MODULE: Prediction Check Refusals
--- DESCRIPTION:
--- Every reason perform_check has to send nothing, on the real engine: which
--- boundary it stops at, what it reports and that the pipeline is left idle.
---
--- FEATURES & RATIONALE:
--- 1. Each refusal is checked against the ordered list of stages reached: a
---    check that merely fails later would still have spent the later stages.
--- 2. Native calls let other events in. A reset or a revoked timer owner seen
---    during any stage must stop the check right there, before the next stage.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("tests.support.ai.perform_check_fixture")

-- What an automatic check crosses before it takes a request number.
local PREDISPATCH = { "model", "ready", "filter", "timeout", "build", "profile", "clock", "backend" }

--- Returns the stages up to and including one, in order.
--- @param last string
--- @return table prefix
local function stages_through(last)
	local prefix = {}
	for _, stage in ipairs(PREDISPATCH) do
		prefix[#prefix + 1] = stage
		if stage == last then return prefix end
	end
	error("unknown stage " .. last)
end

--- Asserts that a check sent nothing and left no request behind.
--- @param fx table
--- @param revision number Request revision expected.
local function assert_idle(fx, revision)
	helpers.assert_eq(fx.fetches, 0, "nothing reaches the backend")
	helpers.assert_eq(fx.loading_calls, 0, "no spinner is shown for a refused check")
	helpers.assert_eq(fx.engine.current_request_revision(), revision, "no request number was taken")
	helpers.assert_eq(fx.engine.has_pending_work(), false)
	helpers.assert_nil(fx.engine.ai_activity())
	helpers.assert_eq(fx.logged("start"), 0, "no request is announced")
end


helpers.describe("perform_check: preconditions", function()
	helpers.it("sends an automatic request when nothing refuses it", function()
		Check.run({}, function(fx)
			local revision = fx.engine.current_request_revision()
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.fetches, 1)
			helpers.assert_eq(fx.engine.current_request_revision(), revision + 1)
			helpers.assert_eq(fx.engine.has_pending_work(), true)
			helpers.assert_eq(fx.engine.ai_activity(), "automatic")
			helpers.assert_eq(fx.logged("error"), 0)
		end)
	end)

	helpers.it("does nothing while the runtime guard is closed", function()
		Check.run({}, function(fx)
			fx.engine.set_runtime_guard(function() return false end)
			fx.forget()
			local revision = fx.engine.current_request_revision()
			fx.engine.perform_check(true)
			helpers.assert_eq(#fx.stages, 0)
			assert_idle(fx, revision)
		end)
	end)

	helpers.it("reports a check made before init instead of failing on the missing state", function()
		Check.run({}, function(fx)
			package.loaded["ai.engine.prediction.engine"] = nil
			local fresh = require("ai.engine.prediction.engine")
			fx.forget()
			fresh.perform_check(true)
			helpers.assert_eq(#fx.stages, 0, "no dependency is asked without a state")
			helpers.assert_eq(fx.logged("error", "perform_check"), 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "an unforced override", force = false, request = { profile = { id = "x" } } },
		{ name = "an override forced by a truthy value only", force = 1, request = { profile = { id = "x" } } },
		{ name = "an override that is not a table", force = true, request = "rewrite" },
		{ name = "a false override", force = true, request = false },
		{ name = "an override without a profile", force = true, request = { num_predictions = 2 } },
		{ name = "an override whose profile is an id", force = true, request = { profile = "rewrite" } },
	}) do
		helpers.it("refuses " .. case.name, function()
			Check.run({}, function(fx)
				local revision = fx.engine.current_request_revision()
				fx.engine.perform_check(case.force, nil, nil, case.request)
				helpers.assert_eq(#fx.stages, 0)
				helpers.assert_eq(fx.logged("error", "request override"), 1)
				assert_idle(fx, revision)
			end)
		end)
	end
end)


helpers.describe("perform_check: switched off by the user", function()
	helpers.it("sends nothing while the script is paused", function()
		Check.run({}, function(fx)
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
			local revision = fx.engine.current_request_revision()
			fx.engine.perform_check(true)
			helpers.assert_eq(#fx.stages, 0)
			assert_idle(fx, revision)
			helpers.assert_eq(fx.logged("debug", "Paused"), 1, "the log tells why")
		end)
	end)

	for name, script_control in pairs({
		["is running"] = { is_paused = function() return false end },
		["cannot tell whether it is paused"] = {},
	}) do
		helpers.it("sends when the script control " .. name, function()
			Check.run({}, function(fx)
				package.loaded["shortcuts.engine.script_control"] = script_control
				fx.engine.perform_check(true)
				helpers.assert_eq(fx.fetches, 1)
			end)
		end)
	end

	helpers.it("sends nothing while the AI is off", function()
		Check.run({ llm_enabled = false }, function(fx)
			local revision = fx.engine.current_request_revision()
			fx.engine.perform_check(true)
			helpers.assert_eq(#fx.stages, 0)
			assert_idle(fx, revision)
			helpers.assert_eq(fx.logged("debug", "LLM disabled"), 1, "the log tells why")
		end)
	end)

	helpers.it("sends nothing while the AI preview is off", function()
		Check.run({}, function(fx)
			fx.engine.set_preview_ai_enabled(false)
			fx.forget()
			local revision = fx.engine.current_request_revision()
			fx.engine.perform_check(true)
			helpers.assert_eq(#fx.stages, 0, "no work for an answer that could not be shown")
			assert_idle(fx, revision)
			helpers.assert_eq(fx.logged("debug", "AI preview disabled"), 1, "the log tells why")
		end)
	end)
end)


helpers.describe("perform_check: refusals of its dependencies", function()
	for _, case in ipairs({
		{ name = "no model is active", stage = "model", answer = function() return nil end,
			reason = "No active model" },
		{ name = "the active model is empty", stage = "model", answer = function() return "" end,
			reason = "No active model" },
		{ name = "the active model is not a name", stage = "model", answer = function() return 7 end,
			reason = "No active model" },
		{ name = "the model lookup raises", stage = "model", answer = function() error("no catalogue") end,
			report = "no catalogue" },
		{ name = "the backend is warming up", stage = "ready", answer = function() return false end,
			reason = "Backend not ready" },
		{ name = "the application is excluded", stage = "filter", answer = function() return true end,
			reason = "App excluded" },
		{ name = "the prompt cannot be built", stage = "build", answer = function() error("bad utf8") end,
			report = "bad utf8" },
		{ name = "there is nothing to complete", stage = "build",
			answer = function() return nil, "empty buffer", nil end, reason = "empty buffer" },
		{ name = "the builder gives no reason", stage = "build",
			answer = function() return nil end, reason = "unknown reason" },
		{ name = "the active profile lookup raises", stage = "profile",
			answer = function() error("profiles unreadable") end, report = "profiles unreadable" },
	}) do
		helpers.it("stops right there when " .. case.name, function()
			Check.run({}, function(fx)
				fx.answers[case.stage] = case.answer
				local revision = fx.engine.current_request_revision()
				fx.engine.perform_check(false)
				helpers.assert_eq(fx.stages, stages_through(case.stage))
				assert_idle(fx, revision)
				helpers.assert_eq(fx.logged("error"), case.report and 1 or 0,
					"a failure is an error, an ordinary refusal is not")
				if case.report then helpers.assert_eq(fx.logged("error", case.report), 1) end
				if case.reason then helpers.assert_eq(fx.logged("debug", case.reason), 1) end
			end)
		end)
	end
end)


helpers.describe("perform_check: what its dependencies receive", function()
	helpers.it("asks a backend without a readiness probe directly", function()
		Check.run({}, function(fx)
			fx.core.is_backend_ready = nil
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.fetches, 1)
		end)
	end)

	helpers.it("hands the application filter the state and the user's exclusions", function()
		Check.run({}, function(fx)
			local excluded = { "com.example.private" }
			fx.engine.set_llm_disabled_apps(excluded)
			fx.engine.set_llm_url_bar_filter_enabled(true)
			fx.engine.set_llm_secure_field_filter_enabled(false)
			fx.answers.filter = function() return false end
			fx.engine.perform_check(false)
			local args = fx.args.filter
			helpers.assert_true(rawequal(args[1], fx.state))
			helpers.assert_eq(args[2], excluded)
			helpers.assert_eq(args[3], true, "the address-bar switch")
			helpers.assert_eq(args[4], false, "the password-field switch")
		end)
	end)

	for _, case in ipairs({
		{ name = "the configured delay", delays = { llm_prediction = 7.5 }, expected = 7.5 },
		{ name = "no countdown without a configured delay", delays = {}, expected = 0 },
		{ name = "no countdown without any delays", delays = nil, expected = 0 },
	}) do
		helpers.it("gives the tooltip " .. case.name .. " before the first paint", function()
			Check.run({}, function(fx)
				fx.state.DELAYS = case.delays
				local seen_before_paint
				fx.hooks.loading = function() seen_before_paint = fx.args.timeout end
				fx.engine.perform_check(false)
				helpers.assert_eq(seen_before_paint.n, 1)
				helpers.assert_eq(seen_before_paint[1], case.expected)
			end)
		end)
	end

	helpers.it("resets the pipeline when the tooltip refuses the delay", function()
		Check.run({}, function(fx)
			fx.answers.timeout = function() error("canvas gone") end
			local revision = fx.engine.current_request_revision()
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.stages, stages_through("timeout"))
			helpers.assert_eq(fx.logged("error", "canvas gone"), 1)
			helpers.assert_eq(fx.hides, 1, "a tooltip in an unknown state is taken down")
			assert_idle(fx, revision + 1)
		end)
	end)
end)


helpers.describe("perform_check: authority lost before the request leaves", function()
	for _, stage in ipairs(PREDISPATCH) do
		helpers.it("stops when a reset lands during the " .. stage .. " stage", function()
			Check.run({}, function(fx)
				fx.engine.set_llm_show_info_bar(true)
				fx.forget()
				fx.hooks[stage] = function() fx.engine.reset() end
				local revision = fx.engine.current_request_revision()
				fx.engine.perform_check(false)
				helpers.assert_eq(fx.stages, stages_through(stage), "the next stage belongs to a retired check")
				assert_idle(fx, revision + 1)
			end)
		end)

		helpers.it("stops when its timer loses the check during the " .. stage .. " stage", function()
			Check.run({}, function(fx)
				fx.engine.set_llm_show_info_bar(true)
				fx.forget()
				local current = true
				fx.hooks[stage] = function() current = false end
				local revision = fx.engine.current_request_revision()
				fx.engine.perform_check(false, nil, function() return current end)
				helpers.assert_eq(fx.stages, stages_through(stage))
				assert_idle(fx, revision)
			end)
		end)
	end

	helpers.it("reads a raising owner probe as a lost check, and reports it", function()
		Check.run({}, function(fx)
			local revision = fx.engine.current_request_revision()
			fx.engine.perform_check(false, nil, function() error("owner probe broke") end)
			helpers.assert_eq(fx.stages, stages_through("model"))
			helpers.assert_eq(fx.logged("error", "owner probe broke"), 1)
			assert_idle(fx, revision)
		end)
	end)

	helpers.it("accepts only true from the owner probe", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false, nil, function() return "yes" end)
			helpers.assert_eq(fx.fetches, 0)
			fx.engine.perform_check(false, nil, function() return true end)
			helpers.assert_eq(fx.fetches, 1)
		end)
	end)

	helpers.it("needs no owner when the caller names no probe", function()
		Check.run({}, function(fx)
			fx.engine.perform_check(false, nil, "not a probe")
			helpers.assert_eq(fx.fetches, 1)
			helpers.assert_eq(fx.logged("error"), 0)
		end)
	end)
end)
