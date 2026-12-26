--- tests/unit/ai/engine/prediction/timers/test_engine_info_bar_and_dismiss.lua

--- ==============================================================================
--- MODULE: Prediction Engine Info Bar, Accept Hint And Dismiss Countdown
--- DESCRIPTION:
--- What the engine hands the tooltip around the predictions: the info bar line
--- (model, backend, prompt), the accept shortcut hint, and the auto-dismiss
--- countdown it restarts once a surface is painted. Drives the real engine and
--- streaming handler and reads what reaches the tooltip.
---
--- FEATURES & RATIONALE:
--- 1. A countdown that did not commit leaves a tooltip on screen for ever, so
---    the surface must then be reported as not shown and be not acceptable.
--- 2. The info bar is the only place the user sees which model answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")

-- Zero-width space: the hint slot stays in the layout with nothing to read.
local INVISIBLE_HINT = "\226\128\139"

--- Runs one forced request to its final answer and returns what was painted.
--- @param world table
--- @return table view
local function painted_view(world)
	world.engine.perform_check(true)
	world.fetches[#world.fetches].on_success({ { to_type = "again", nw = "again", deletes = 0 } }, 120, true, false)
	helpers.assert_true(#world.shown > 0, "the final answer must be painted")
	return world.shown[#world.shown]
end

--- Opens an answer surface and shows one answer on it.
--- @param world table
--- @return boolean shown
local function show_answer(world)
	local session = world.engine.open_answer_surface("Translation")
	helpers.assert_type(session, "number")
	world.dismiss_delays = {}
	return world.engine.show_answers(session, { "hello" }, 1)
end





-- ============================
-- ============================
-- ======= 1/ Info Bar ========
-- ============================
-- ============================

helpers.describe("prediction engine: the info bar line", function()
	for _, case in ipairs({
		{ name = "names the MLX backend", backend = "mlx", expected = "backend-model — MLX 🚀 — Basic" },
		{ name = "names the Ollama backend", backend = "ollama", expected = "backend-model — Ollama 🦙 — Basic" },
		{ name = "names no other backend by itself", backend = "remote", expected = "backend-model — Basic" },
		{ name = "prefers the configured backend label", backend = "mlx", label = "Cerebras",
			expected = "backend-model — Cerebras — Basic" },
		{ name = "reads an empty backend label as none", backend = "ollama", label = "",
			expected = "backend-model — Ollama 🦙 — Basic" },
	}) do
		helpers.it(case.name, function()
			World.run({ backend = case.backend }, function(world)
				world.engine.set_llm_backend_name(case.label)
				helpers.assert_eq(painted_view(world).info_bar, case.expected)
			end)
		end)
	end

	helpers.it("shows the configured model name instead of the backend's identifier", function()
		World.run({}, function(world)
			world.engine.set_llm_display_model_name("Llama 3")
			helpers.assert_eq(painted_view(world).info_bar, "Llama 3 — Ollama 🦙 — Basic")
		end)
	end)

	-- A menu value that is no text must hide the bar, not break the paint.
	for _, case in ipairs({ { name = "an empty model name", value = "" }, { name = "a model name that is no text", value = 3 } }) do
		helpers.it("paints the predictions without a bar for " .. case.name, function()
			World.run({}, function(world)
				world.engine.set_llm_display_model_name(case.value)
				local view = painted_view(world)
				helpers.assert_eq(view.info_bar, nil)
				helpers.assert_eq(#view.predictions, 1)
			end)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 2/ Accept Hint =========
-- ================================
-- ================================

helpers.describe("prediction engine: the accept shortcut hint", function()
	for _, case in ipairs({
		{ name = "one modifier", mods = { "alt" }, expected = "alt" },
		{ name = "several modifiers", mods = { "cmd", "shift" }, expected = "cmd+shift" },
		{ name = "no modifier", mods = {}, expected = INVISIBLE_HINT },
		{ name = "the hidden hint", mods = { "none" }, expected = "none" },
		{ name = "a list that only starts with none", mods = { "none", "alt" }, expected = "none+alt" },
	}) do
		helpers.it("describes " .. case.name, function()
			World.run({}, function(world)
				world.engine.set_llm_val_modifiers(case.mods)
				helpers.assert_eq(show_answer(world), true)
				helpers.assert_eq(world.shown[1].shortcut, case.expected)
			end)
		end)
	end
end)





-- ======================================
-- ======================================
-- ======= 3/ Dismiss Countdown =========
-- ======================================
-- ======================================

helpers.describe("prediction engine: the dismiss countdown", function()
	helpers.it("restarts with the configured delay once the answers are painted", function()
		World.run({}, function(world)
			world.state.DELAYS.llm_prediction = 2.5
			helpers.assert_eq(show_answer(world), true)
			helpers.assert_eq(world.dismiss_delays, { 2.5 })
			helpers.assert_eq(world.dismiss_resets, 1)
			world.assert_logged("debug", "LLM dismiss timer reset (delay: 2.5s).")
			helpers.assert_eq(world.engine.is_visible(), true)
		end)
	end)

	for _, case in ipairs({ { name = "no delay is configured", delays = {} }, { name = "no delays exist", delays = nil } }) do
		helpers.it("keeps the tooltip on screen (delay 0) when " .. case.name, function()
			World.run({}, function(world)
				world.state.DELAYS = case.delays
				helpers.assert_eq(show_answer(world), true)
				helpers.assert_eq(world.dismiss_delays, { 0 })
			end)
		end)
	end

	helpers.it("reports the answers as not shown when the delay cannot be set", function()
		World.run({}, function(world)
			local session = world.engine.open_answer_surface("Translation")
			world.tooltip.set_llm_timeout = function() error("DISMISS_DELAY_THROW") end
			helpers.assert_eq(world.engine.show_answers(session, { "hello" }, 1), false)
			world.assert_logged_prefix("error",
				"LLM dismiss timeout update raised — timer not committed: ", "DISMISS_DELAY_THROW")
			helpers.assert_eq(world.dismiss_resets, 0, "a countdown of unknown length is not started")
			helpers.assert_eq(world.engine.is_visible(), false)
		end)
	end)

	helpers.it("reports the answers as not shown when the countdown raises", function()
		World.run({}, function(world)
			world.tooltip.reset_llm_timer = function() error("DISMISS_RESET_THROW") end
			helpers.assert_eq(show_answer(world), false)
			world.assert_logged_prefix("error",
				"LLM dismiss timer reset raised — timer not committed: ", "DISMISS_RESET_THROW")
			helpers.assert_eq(world.engine.is_visible(), false)
		end)
	end)

	-- Only an exact true proves the native timer runs.
	for _, result in ipairs({ "false", "nil", "started" }) do
		helpers.it("reports the answers as not shown when the countdown answers " .. result, function()
			World.run({}, function(world)
				local answers = { ["false"] = false, started = "started" }
				world.tooltip.reset_llm_timer = function() return answers[result] end
				helpers.assert_eq(show_answer(world), false)
				world.assert_logged("error",
					"LLM dismiss timer reset did not commit (result: " .. result .. ").")
				helpers.assert_eq(world.engine.is_visible(), false)
			end)
		end)
	end
end)

helpers.describe("prediction engine: the countdown of an interrupted or finished request", function()
	-- The final paint of a request goes through the same countdown.
	for _, case in ipairs({
		{ name = "refuses its delay", method = "set_llm_timeout", answer = function() error("DISMISS_DELAY_THROW") end },
		{ name = "raises", method = "reset_llm_timer", answer = function() error("DISMISS_RESET_THROW") end },
		{ name = "does not commit", method = "reset_llm_timer", answer = function() return nil end },
	}) do
		helpers.it("abandons a finished request whose countdown " .. case.name, function()
			World.run({}, function(world)
				world.engine.perform_check(true)
				world.tooltip[case.method] = case.answer
				world.fetches[1].on_success({ { to_type = "again", nw = "again", deletes = 0 } }, 1, true, false)
				world.assert_logged_prefix("error", "LLM request stage 'dismiss timer reset' did not commit",
					"result: false)")
				helpers.assert_eq(world.engine.is_visible(), false)
			end)
		end)
	end

	helpers.it("starts no countdown for a pause that lands while the answers are painted", function()
		World.run({}, function(world)
			local available = true
			world.engine.set_runtime_guard(function() return available end)
			world.on_show = function() available = false end
			helpers.assert_eq(show_answer(world), false)
			helpers.assert_eq(world.dismiss_delays, {}, "the paused tooltip is left alone")
			helpers.assert_eq(world.dismiss_resets, 0)
		end)
	end)
end)
