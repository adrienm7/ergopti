--- tests/unit/ai/engine/prediction/settings/test_recovery_and_model_overtaken.lua

--- ==============================================================================
--- MODULE: A Daemon That Did Start, And A Model Change Overtaken
--- DESCRIPTION:
--- A daemon that was published never counts as a failed start, however often its
--- identity cannot be read afterwards, and a stop notice that was shown is no
--- error. A model change overtaken while the pipeline is being cleared leaves
--- the backend with the newer model.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

local function attempts()
	return require("core.timing.engine.timings").count("llm", "ollama_daemon_restart_attempts")
end

helpers.describe("Ollama recovery: a daemon that did start", function()
	helpers.it("never stops the recovery, although its identity stays unreadable", function()
		Runtime.with_engine({}, function(world)
			local readable = world.core.get_backend
			world.engine.on_ollama_daemon_exit()
			for attempt = 1, attempts() + 1 do
				helpers.assert_eq(#world.starts, attempt)
				world.core.get_backend = function() error("backend exploded") end
				world.starts[attempt].on_settled(true, "published")
				world.core.get_backend = readable
				world.timers[attempt].callback()
			end
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("logs no failure of a stop notice that was shown", function()
		Runtime.with_engine({}, function(world)
			world.on_start = function() return false end
			world.engine.on_ollama_daemon_exit()
			for attempt = 1, attempts() - 1 do world.timers[attempt].callback() end
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.logged("error", "could not be shown"), 0)
		end)
	end)
end)

helpers.describe("prediction engine: a model change overtaken while the pipeline is cleared", function()
	helpers.it("never reaches the backend", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			local reset, overtaken = world.engine.reset, false
			world.engine.reset = function(...)
				local cleared = reset(...)
				if not overtaken then
					overtaken = true
					helpers.assert_eq(world.engine.set_llm_model("newer"), true)
				end
				return cleared
			end
			helpers.assert_eq(world.engine.set_llm_model("older"), false)
			helpers.assert_eq(world.count("ollama model"), 1)
			helpers.assert_eq(world.args["ollama model"][1], "newer")
			helpers.assert_eq(world.setting("llm_model"), "newer")
		end)
	end)
end)
