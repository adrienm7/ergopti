--- tests/unit/ai/ui/menu/startup/test_warmup_controller_outcomes.lua

--- ==============================================================================
--- MODULE: Warmup Controller Outcomes
--- DESCRIPTION:
--- Drives both entry points of the menu warmup controller through every
--- outcome and asserts the returned value, the exact warmup request and the
--- log lines: a warmup nobody can see fail is why this module exists.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

--- Loads the real controller over scripted ports.
--- @param body function Receives the fixture; `run(entry)` calls one entry point.
local function with_warmup(body)
	Fixture.with_ports(function(f)
		f.engine = {
			get_runtime_llm_enabled = f.port("enabled", true),
			get_current_model = f.port("current_model", "model-a"),
			warmup_model = f.port("warmup", true),
		}
		package.loaded["ai.engine"] = f.engine
		package.loaded["shortcuts.engine.script_control"] = f.script_control
		package.loaded["ai.engine.local_servers.warmup_controller"] = {
			defer_to_resume = f.port("defer", true),
		}
		local controller = helpers.load_with_stubs("ai.ui.menu.warmup_controller")
		--- @param entry string Entry point.
		--- @param model any Model of warmup_model(), or what the engine reports.
		function f.run(entry, model)
			if entry == "warmup_model" then return controller.warmup_model(model, "panel") end
			f.answers.current_model = function() return model end
			return controller.warmup("panel")
		end
		--- The journal without the model lookup only warmup() makes.
		function f.requests()
			local kept = {}
			for _, call in ipairs(f.take_calls()) do
				if call ~= "current_model" then kept[#kept + 1] = call end
			end
			return kept
		end
		body(f)
	end)
end





-- ======================================
-- ======================================
-- ======= 1/ Shared Entry Rules ========
-- ======================================
-- ======================================

for _, entry in ipairs({ "warmup", "warmup_model" }) do
	helpers.describe("menu warmup controller: " .. entry .. "()", function()
		helpers.it(entry .. " sends the exact model once and brackets it in the log", function()
			with_warmup(function(f)
				helpers.assert_eq(f.run(entry, "model-b"), true)
				helpers.assert_eq(f.requests(), { "enabled", "warmup model-b" })
				helpers.assert_eq(f.take_lines(), {
					"trace Warming up model 'model-b' (panel)…",
					"done Warmup complete for 'model-b' (panel).",
				})
				helpers.assert_eq(f.tags, { ["menu_llm.warmup"] = true })
			end)
		end)

		helpers.it(entry .. " reports every answer that is not literally true", function()
			for _, case in ipairs({
				{ answer = false, detail = "false" },
				{ answer = Fixture.silent, detail = "nil" },
				{ answer = "yes", detail = "yes" },
				{ answer = Fixture.raises("port closed"), detail = "port closed" },
			}) do
				with_warmup(function(f)
					f.answers.warmup = case.answer
					helpers.assert_eq(f.run(entry, "model-b"), false, case.detail)
					helpers.assert_eq(f.requests(), { "enabled", "warmup model-b" }, case.detail)
					helpers.assert_eq(f.take_lines(), {
						"trace Warming up model 'model-b' (panel)…",
						"error Warmup failed for 'model-b' (panel): " .. case.detail,
					})
				end)
			end
		end)

		helpers.it(entry .. " reports a failure whose raised value is true", function()
			with_warmup(function(f)
				f.answers.warmup = function() error(true, 0) end
				helpers.assert_eq(f.run(entry, "model-b"), false, "a raise is no success, whatever it carries")
			end)
		end)
	end)
end

for _, entry in ipairs({ "warmup", "warmup_model" }) do
	helpers.describe("menu warmup controller: " .. entry .. "() skips", function()
		helpers.it(entry .. " skips quietly while the AI is off", function()
			with_warmup(function(f)
				f.answers.enabled = false
				helpers.assert_eq(f.run(entry, "model-b"), true)
				helpers.assert_eq(f.take_calls(), { "enabled" })
				helpers.assert_eq(f.take_lines(),
					{ "debug " .. entry .. "('panel'): runtime LLM disabled — skipping." })
			end)
		end)

		helpers.it(entry .. " warms up when the engine has no runtime flag", function()
			with_warmup(function(f)
				f.engine.get_runtime_llm_enabled = nil
				helpers.assert_eq(f.run(entry, "model-b"), true)
				helpers.assert_eq(f.requests(), { "warmup model-b" })
			end)
		end)

		helpers.it(entry .. " skips without a usable model name", function()
			local reason = entry == "warmup" and "no active model" or "empty model name"
			for _, model in ipairs({ "", 42, false }) do
				with_warmup(function(f)
					helpers.assert_eq(f.run(entry, model), true)
					helpers.assert_eq(f.requests(), { "enabled" })
					helpers.assert_eq(f.take_lines(),
						{ "debug " .. entry .. "('panel'): " .. reason .. " — skipping." })
				end)
			end
		end)
	end)
end

for _, entry in ipairs({ "warmup", "warmup_model" }) do
	helpers.describe("menu warmup controller: " .. entry .. "() while paused", function()
		helpers.it(entry .. " hands a paused request to resume and reports a refused hand-over", function()
			for _, case in ipairs({ { true, true }, { false, false }, { "queued", false } }) do
				with_warmup(function(f)
					f.paused = true
					f.answers.defer = case[1]
					helpers.assert_eq(f.run(entry, "model-b"), case[2])
					helpers.assert_eq(f.take_calls(), { "defer menu panel" })
					helpers.assert_eq(f.take_lines(), {})
				end)
			end
		end)

		helpers.it(entry .. " refuses when the pause state cannot be read", function()
			local function raises() error("no pause owner", 0) end
			local function raises_false() error(false, 0) end
			for _, unreadable in ipairs({ raises, raises_false, Fixture.silent, "paused" }) do
				with_warmup(function(f)
					f.paused = unreadable
					helpers.assert_eq(f.run(entry, "model-b"), false)
					helpers.assert_eq(f.take_calls(), {})
					helpers.assert_eq(f.take_lines(),
						{ "error warmup('panel'): the pause state is unreadable — refused." })
				end)
			end
		end)
	end)
end





-- =====================================
-- =====================================
-- ======= 2/ Current Model Only =======
-- =====================================
-- =====================================

helpers.describe("menu warmup controller: the active model lookup", function()
	helpers.it("skips when the engine exposes no model lookup", function()
		with_warmup(function(f)
			f.engine.get_current_model = nil
			helpers.assert_eq(f.run("warmup", "model-b"), true)
			helpers.assert_eq(f.take_calls(), { "enabled" })
			helpers.assert_eq(f.take_lines(), { "debug warmup('panel'): no active model — skipping." })
		end)
	end)

	helpers.it("never asks the engine for its model when one is given", function()
		with_warmup(function(f)
			helpers.assert_eq(f.run("warmup_model", "model-b"), true)
			helpers.assert_eq(f.take_calls(), { "enabled", "warmup model-b" })
		end)
	end)
end)
