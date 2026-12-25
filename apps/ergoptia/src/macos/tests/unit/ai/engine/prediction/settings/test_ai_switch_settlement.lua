--- tests/unit/ai/engine/prediction/settings/test_ai_switch_settlement.lua

--- ==============================================================================
--- MODULE: Turning The AI Off Stops Everything, And Says So When It Cannot
--- DESCRIPTION:
--- Switching the AI off or hiding its preview must reach every owner that could
--- still run: the runtime gate, the prediction pipeline, each backend's warmup,
--- the agent and the live prompt. One owner that refuses must neither stop its
--- siblings from being told nor let the switch report success.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

helpers.describe("AI switch: turning it off", function()
	helpers.it("tells every owner once and reports success", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.engine.set_llm_enabled(false), true)
			helpers.assert_eq(world.engine.get_llm_enabled(), false)
			helpers.assert_eq(world.args["runtime gate"][1], false)
			for _, owner in ipairs({ "runtime gate", "cancel streaming", "controller stop",
				"mlx stop", "ollama stop", "remote stop" }) do
				helpers.assert_eq(world.count(owner), 1, owner)
			end
			helpers.assert_eq(world.calls[1], "runtime gate", "the gate closes before anything is torn down")
			helpers.assert_eq(world.count("mlx resume"), 0)
			helpers.assert_eq(world.count("schedule warmup"), 0)
			helpers.assert_eq(world.logged("info", "LLM disabled."), 1)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	for _, value in ipairs({ "true", 1 }) do
		helpers.it("treats " .. type(value) .. " as off: only true turns the AI on", function()
			Runtime.with_engine({}, function(world)
				world.engine.set_llm_enabled(value)
				helpers.assert_eq(world.engine.get_llm_enabled(), false)
				helpers.assert_eq(world.args["runtime gate"][1], false)
			end)
		end)
	end

	for _, case in ipairs({
		{ port = "runtime gate", label = "runtime gate" },
		{ port = "cancel streaming", label = "prediction reset" },
		{ port = "controller stop", label = "warmup-controller stop" },
		{ port = "mlx stop", label = "MLX warmup stop" },
		{ port = "ollama stop", label = "Ollama warmup stop" },
		{ port = "remote stop", label = "Remote warmup stop" },
	}) do
		helpers.it("fails, still telling the others, when the " .. case.label .. " refuses", function()
			Runtime.with_engine({}, function(world)
				world.answers[case.port] = false
				helpers.assert_eq(world.engine.set_llm_enabled(false), false)
				helpers.assert_eq(world.logged("error",
					"LLM settlement '" .. case.label .. "' did not commit (result: false)."), 1)
				helpers.assert_eq(world.logged("error", "LLM settlement '"), 1)
				helpers.assert_eq(world.count("remote stop"), 1)
				world.answers[case.port] = nil
				helpers.assert_eq(world.engine.set_llm_enabled(false), true, "a retry can settle it")
			end)
		end)
	end
end)

helpers.describe("AI switch: an owner that is missing, broken or raising", function()
	helpers.it("contains an owner that raises", function()
		Runtime.with_engine({}, function(world)
			world.answers["mlx stop"] = function() error("socket wedged") end
			helpers.assert_eq(world.engine.set_llm_enabled(false), false)
			helpers.assert_eq(world.logged("error", "socket wedged"), 1)
			helpers.assert_eq(world.count("remote stop"), 1)
		end)
	end)

	helpers.it("fails when the core has no runtime gate to close", function()
		Runtime.with_engine({}, function(world)
			world.core.set_runtime_llm_enabled = nil
			helpers.assert_eq(world.engine.set_llm_enabled(false), false)
			helpers.assert_eq(world.logged("error", "LLM settlement 'runtime gate' is unavailable."), 1)
			helpers.assert_eq(world.count("remote stop"), 1)
		end)
	end)

	for _, backend in ipairs({ "mlx", "ollama", "remote" }) do
		helpers.it("fails when the " .. backend .. " backend cannot stop its warmup", function()
			Runtime.with_engine({}, function(world)
				local module = "ai.engine.api." .. backend
				package.loaded[module] = {}
				helpers.assert_eq(world.engine.set_llm_enabled(false), false, "no stop function")
				for _, loader in ipairs({
					function() error("broken install") end,
					function(name) package.loaded[name] = false end,
				}) do
					package.loaded[module] = nil
					package.preload[module] = loader
					local ok, committed = pcall(world.engine.set_llm_enabled, false)
					package.preload[module] = nil
					helpers.assert_true(ok, tostring(committed))
					helpers.assert_eq(committed, false, "an unloadable backend cannot be claimed stopped")
				end
			end)
		end)
	end
end)

helpers.describe("AI switch: what else ends when it is turned off", function()
	helpers.it("fails while the Ollama restart timer cannot be cancelled", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.starts[1].on_settled(false, "spawn refused")
			world.scheduler.cancel = function() return false end
			helpers.assert_eq(world.engine.set_llm_enabled(false), false)
			helpers.assert_eq(world.logged("error",
				"LLM settlement 'Ollama daemon recovery retirement' did not commit (result: false)."), 1)
			world.scheduler.cancel = nil
			helpers.assert_eq(world.engine.set_llm_enabled(false), true)
			helpers.assert_eq(world.logged("debug",
				"Ollama daemon recovery superseded: prediction runtime disabled."), 1)
		end)
	end)

	helpers.it("ends live mode without a notice", function()
		Runtime.with_engine({}, function(world)
			world.core.find_profile = function(id) return { id = id, label = "Live" } end
			world.state.llm_buffer = "bonjour"
			helpers.assert_eq(world.engine.start_live_prompt("polish"), true)
			local notices = 0
			world.tooltip.show = function() notices = notices + 1; return true end
			world.engine.set_llm_enabled(false)
			helpers.assert_nil(world.engine.get_live_prompt())
			helpers.assert_eq(notices, 0)
			helpers.assert_eq(world.logged("info", "Live mode off (AI disabled; prompt was 'polish')."), 1)
		end)
	end)

	helpers.it("tells the loaded AI actions and the agent, and loads neither", function()
		Runtime.with_engine({}, function(world)
			world.engine.set_llm_enabled(false)
			helpers.assert_nil(package.loaded["shortcuts.engine.ai_actions"])
			helpers.assert_nil(package.loaded["ai.engine.agent.runner"])

			local seen, reasons = {}, {}
			package.loaded["shortcuts.engine.ai_actions"] = {
				notify = function() seen[#seen + 1] = world.engine.get_llm_enabled() end,
			}
			package.loaded["ai.engine.agent.runner"] = {
				cancel_typing = function(reason) reasons[#reasons + 1] = reason end,
			}
			world.engine.set_llm_enabled(true)
			helpers.assert_eq(reasons, {}, "turning the AI on cancels no agent")
			world.engine.set_llm_enabled(false)
			helpers.assert_eq(seen, { true, false }, "the keys read the switch already moved")
			helpers.assert_eq(reasons, { "AI off" })
		end)
	end)
end)

helpers.describe("AI switch: turning it on", function()
	helpers.it("resumes MLX before scheduling the warmup", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			helpers.assert_eq(world.engine.set_llm_enabled(true), true)
			helpers.assert_eq(world.calls, { "runtime gate", "mlx resume", "schedule warmup" })
			helpers.assert_eq(world.args["runtime gate"][1], true)
			helpers.assert_eq(world.args["schedule warmup"][1], "set_llm_enabled")
			helpers.assert_eq(world.logged("info", "LLM enabled."), 1)
		end)
	end)

	helpers.it("lets the warmup controller read the switch as it moves", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.warmup_deps.get_llm_enabled(), true)
			world.engine.set_llm_enabled(false)
			helpers.assert_eq(world.warmup_deps.get_llm_enabled(), false)
		end)
	end)

	helpers.it("warms nothing when the runtime gate refuses", function()
		Runtime.with_engine({}, function(world)
			world.answers["runtime gate"] = false
			helpers.assert_eq(world.engine.set_llm_enabled(true), false)
			helpers.assert_eq(world.calls, { "runtime gate" })
		end)
	end)

	for _, case in ipairs({
		{ port = "mlx resume", label = "MLX warmup resume" },
		{ port = "schedule warmup", label = "warmup-controller schedule" },
	}) do
		helpers.it("fails when the " .. case.label .. " refuses", function()
			Runtime.with_engine({}, function(world)
				world.answers[case.port] = false
				helpers.assert_eq(world.engine.set_llm_enabled(true), false)
				helpers.assert_eq(world.logged("error", "LLM settlement '" .. case.label .. "' did not commit"), 1)
				helpers.assert_eq(world.count("schedule warmup"), 1)
			end)
		end)
	end
end)

helpers.describe("AI switch: turning it on without MLX, or during a pause", function()
	helpers.it("fails when MLX cannot be resumed or loaded", function()
		Runtime.with_engine({}, function(world)
			package.loaded["ai.engine.api.mlx"] = {}
			helpers.assert_eq(world.engine.set_llm_enabled(true), false)
			for _, loader in ipairs({
				function() error("broken install") end,
				function(name) package.loaded[name] = false end,
			}) do
				package.loaded["ai.engine.api.mlx"] = nil
				package.preload["ai.engine.api.mlx"] = loader
				local ok, committed = pcall(world.engine.set_llm_enabled, true)
				package.preload["ai.engine.api.mlx"] = nil
				helpers.assert_true(ok, tostring(committed))
				helpers.assert_eq(committed, false)
			end
		end)
	end)

	helpers.it("leaves the warmup parked while the driver is paused, and keeps the gate's answer", function()
		Runtime.with_engine({}, function(world)
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
			helpers.assert_eq(world.engine.set_llm_enabled(true), true)
			helpers.assert_eq(world.calls, { "runtime gate" })
			helpers.assert_eq(world.logged("debug", "while paused"), 1)
			world.answers["runtime gate"] = false
			helpers.assert_eq(world.engine.set_llm_enabled(true), false)
		end)
	end)

	helpers.it("warms up when the pause owner is loaded but not paused, or cannot tell", function()
		Runtime.with_engine({}, function(world)
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return false end }
			world.engine.set_llm_enabled(true)
			helpers.assert_eq(world.count("schedule warmup"), 1)
			package.loaded["shortcuts.engine.script_control"] = {}
			world.engine.set_llm_enabled(true)
			helpers.assert_eq(world.count("schedule warmup"), 2)
		end)
	end)
end)

helpers.describe("AI preview", function()
	helpers.it("clears what is shown when hidden, and only then", function()
		Runtime.with_engine({}, function(world)
			world.show_answer("bonjour")
			helpers.assert_eq(world.engine.set_preview_ai_enabled(true), true)
			helpers.assert_eq(world.engine.is_visible(), true)
			helpers.assert_eq(world.logged("debug", "AI preview: on."), 1)
			helpers.assert_eq(world.engine.set_preview_ai_enabled(false), true)
			helpers.assert_eq(world.engine.is_visible(), false)
			helpers.assert_eq(world.count("hide"), 1)
			helpers.assert_eq(world.logged("debug", "AI preview: off."), 1)
		end)
	end)

	helpers.it("reports a teardown that did not settle", function()
		Runtime.with_engine({}, function(world)
			world.answers["cancel streaming"] = false
			helpers.assert_eq(world.engine.set_preview_ai_enabled(false), false)
		end)
	end)

	helpers.it("hands its colour to the tooltip, nil included", function()
		Runtime.with_engine({}, function(world)
			local color = { red = 0.1, green = 0.2, blue = 0.3, alpha = 1 }
			world.engine.set_preview_ai_color(color)
			helpers.assert_eq(world.args["accent color"][1], "ai_prediction")
			helpers.assert_eq(world.args["accent color"][2], color)
			world.engine.set_preview_ai_color(nil)
			helpers.assert_eq(world.count("accent color"), 2)
			helpers.assert_nil(world.args["accent color"][2])
		end)
	end)
end)
