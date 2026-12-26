--- tests/unit/ai/engine/prediction/settings/test_model_and_generation_settings.lua

--- ==============================================================================
--- MODULE: Which Model Runs, And With Which Settings
--- DESCRIPTION:
--- A model change tears down what the previous model owned, reaches the setter of
--- the backend in use, and is published only once that backend accepted it. The
--- generation settings refuse what the shared schema refuses and keep the value
--- in force.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

helpers.describe("prediction model: choosing another one", function()
	for _, backend in ipairs({ "mlx", "ollama", "api" }) do
		local used = backend == "mlx" and "mlx model" or "ollama model"
		local unused = backend == "mlx" and "ollama model" or "mlx model"
		helpers.it("reaches the right setter on the " .. backend .. " backend, then warms it", function()
			Runtime.with_engine({}, function(world)
				world.backend = backend
				helpers.assert_eq(world.engine.set_llm_model("new-model"), true)
				helpers.assert_eq(world.args[used][1], "new-model")
				helpers.assert_eq(world.count(used), 1)
				helpers.assert_eq(world.count(unused), 0)
				helpers.assert_eq(world.setting("llm_model"), "new-model")
				helpers.assert_eq(world.args["schedule warmup"][1], "set_llm_model")
				helpers.assert_eq(world.calls[#world.calls], "schedule warmup")
				helpers.assert_eq(world.logged("info",
					"Model set: 'new-model' (backend: " .. backend .. ")."), 1)
			end)
		end)
	end

	helpers.it("clears the previous model's predictions, and keeps them for the same model", function()
		Runtime.with_engine({}, function(world)
			world.show_answer("bonjour")
			helpers.assert_eq(world.engine.set_llm_model("seed-model"), true)
			helpers.assert_eq(world.engine.is_visible(), true)
			helpers.assert_eq(world.count("hide"), 0)
			helpers.assert_eq(world.engine.set_llm_model("new-model"), true)
			helpers.assert_eq(world.engine.is_visible(), false)
		end)
	end)

	helpers.it("changes nothing when the previous model's work cannot be cleared", function()
		Runtime.with_engine({}, function(world)
			world.answers["cancel streaming"] = false
			helpers.assert_eq(world.engine.set_llm_model("new-model"), false)
			helpers.assert_eq(world.count("ollama model"), 0)
			helpers.assert_eq(world.setting("llm_model"), "seed-model")
		end)
	end)
end)

helpers.describe("prediction model: a backend or a warmup that refuses it", function()
	for _, case in ipairs({
		{ name = "refuses", answer = false, text = "Model setter refused 'new-model' for backend ollama: false." },
		{ name = "raises", answer = function() error("registry locked") end, text = "registry locked" },
	}) do
		helpers.it("keeps the previous model when the backend " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.answers["ollama model"] = case.answer
				helpers.assert_eq(world.engine.set_llm_model("new-model"), false)
				helpers.assert_eq(world.setting("llm_model"), "seed-model")
				helpers.assert_eq(world.count("schedule warmup"), 0)
				helpers.assert_eq(world.logged("error", "Model setter refused 'new-model' for backend ollama: "), 1)
				helpers.assert_eq(world.logged("error", case.text), 1)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "refuses", answer = false, text = "Model warmup scheduling was refused: false." },
		{ name = "raises", answer = function() error("no controller") end, text = "no controller" },
	}) do
		helpers.it("reports a warmup that " .. case.name .. ", the model staying chosen", function()
			Runtime.with_engine({}, function(world)
				world.answers["schedule warmup"] = case.answer
				helpers.assert_eq(world.engine.set_llm_model("new-model"), false)
				helpers.assert_eq(world.setting("llm_model"), "new-model")
				helpers.assert_eq(world.logged("error", case.text), 1)
			end)
		end)
	end

	helpers.it("warms nothing while the AI is off, nor for an empty name", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			helpers.assert_eq(world.engine.set_llm_model("new-model"), true)
			helpers.assert_eq(world.count("schedule warmup"), 0)
			helpers.assert_eq(world.engine.set_llm_enabled(true), true)
			world.clear()
			helpers.assert_eq(world.engine.set_llm_model(""), true)
			helpers.assert_eq(world.count("schedule warmup"), 0)
			helpers.assert_eq(world.setting("llm_model"), "")
		end)
	end)

	helpers.it("warms nothing for a model without a name", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.engine.set_llm_model(nil), true)
			helpers.assert_eq(world.count("schedule warmup"), 0)
			helpers.assert_nil(world.setting("llm_model"))
		end)
	end)
end)

helpers.describe("prediction model: the identity configured while the AI is off", function()
	helpers.it("is recorded without reaching a backend or a warmup", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			helpers.assert_eq(world.engine.set_llm_configuration_model("remote-model"), true)
			helpers.assert_eq(world.setting("llm_model"), "remote-model")
			for _, name in ipairs({ "mlx model", "ollama model", "schedule warmup" }) do
				helpers.assert_eq(world.count(name), 0, name)
			end
		end)
	end)

	helpers.it("is refused while the AI runs, and for anything but a name", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.engine.set_llm_configuration_model("remote-model"), false)
			helpers.assert_eq(world.setting("llm_model"), "seed-model")
			world.engine.set_llm_enabled(false)
			for _, bad in ipairs({ 7, false }) do
				helpers.assert_eq(world.engine.set_llm_configuration_model(bad), false)
			end
			helpers.assert_eq(world.engine.set_llm_configuration_model(nil), false)
			helpers.assert_eq(world.setting("llm_model"), "seed-model")
		end)
	end)

	helpers.it("is refused when the pipeline cannot be cleared", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			world.answers["cancel streaming"] = false
			helpers.assert_eq(world.engine.set_llm_configuration_model("remote-model"), false)
			helpers.assert_eq(world.setting("llm_model"), "seed-model")
		end)
	end)

	helpers.it("wins over a model change it interrupts", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			local configured
			world.answers["ollama model"] = function()
				configured = world.engine.set_llm_configuration_model("remote-model")
				return true
			end
			helpers.assert_eq(world.engine.set_llm_model("new-model"), false)
			helpers.assert_eq(configured, true)
			helpers.assert_eq(world.setting("llm_model"), "remote-model")
		end)
	end)

	for _, last in ipairs({ "configured", "chosen" }) do
		helpers.it("loses to nothing older when two changes interrupt one, the last being " .. last, function()
			Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
				world.answers["ollama model"] = function()
					world.answers["ollama model"] = nil
					if last == "configured" then world.engine.set_llm_model("chosen") end
					world.engine.set_llm_configuration_model("configured")
					if last == "chosen" then world.engine.set_llm_model("chosen") end
					return true
				end
				helpers.assert_eq(world.engine.set_llm_model("outer"), false)
				helpers.assert_eq(world.setting("llm_model"), last)
			end)
		end)
	end
end)

helpers.describe("generation settings: what is accepted", function()
	helpers.it("records the labels of the model and backend", function()
		Runtime.with_engine({}, function(world)
			world.engine.set_llm_display_model_name("Llama 3")
			helpers.assert_eq(world.setting("llm_display_model_name"), "Llama 3")
			helpers.assert_eq(world.logged("debug", "Model display name: 'Llama 3'."), 1)
			helpers.assert_eq(world.engine.set_llm_backend_name("Studio"), true)
			helpers.assert_eq(world.setting("llm_backend_name"), "Studio")
			helpers.assert_eq(world.logged("debug", "Backend label: 'Studio'."), 1)
		end)
	end)

	helpers.it("takes a context length as a number or its text, up to the shared limit", function()
		Runtime.with_engine({}, function(world)
			local limit = require("ai.engine.context_limit").MAX_CHARS
			helpers.assert_eq(world.engine.set_llm_context_length("500"), true)
			helpers.assert_eq(world.setting("llm_context_length"), 500)
			helpers.assert_eq(world.logged("debug", "Context window: 500 chars."), 1)
			helpers.assert_eq(world.engine.set_llm_context_length(limit), true)
			for _, bad in ipairs({ limit + 1, "long", 1.5, math.huge }) do
				helpers.assert_eq(world.engine.set_llm_context_length(bad), false)
			end
			helpers.assert_eq(world.setting("llm_context_length"), limit)
			helpers.assert_eq(world.logged("error", "no greater than " .. limit .. "."), 4)
		end)
	end)
end)

helpers.describe("generation settings: temperature, count and indent", function()
	helpers.it("takes a declared temperature and refuses the rest with the reason", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.engine.set_llm_temperature(0.6), true)
			helpers.assert_eq(world.logged("debug", "Temperature: 0.6."), 1)
			helpers.assert_eq(world.engine.set_llm_temperature("0.9"), false)
			helpers.assert_eq(world.engine.set_llm_temperature(-1), false)
			helpers.assert_eq(world.setting("llm_temperature"), 0.6)
			helpers.assert_eq(world.logged("error", "Temperature '0.9' refused ("), 1)
			helpers.assert_eq(world.logged("error", "Temperature '-1' refused ("), 1)
		end)
	end)

	helpers.it("takes one prediction or more, and refuses none", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.engine.set_llm_num_predictions(1), true)
			helpers.assert_eq(world.setting("llm_num_predictions"), 1)
			helpers.assert_eq(world.logged("debug", "Prediction count: 1."), 1)
			helpers.assert_eq(world.engine.set_llm_num_predictions(5), true)
			for _, bad in ipairs({ 0, 2.5, "3" }) do
				helpers.assert_eq(world.engine.set_llm_num_predictions(bad), false)
			end
			helpers.assert_eq(world.setting("llm_num_predictions"), 5)
			helpers.assert_eq(world.logged("error", "Prediction count '0' refused ("), 1)
		end)
	end)

	helpers.it("records the prediction indent", function()
		Runtime.with_engine({}, function(world)
			world.engine.set_llm_pred_indent(-3)
			helpers.assert_eq(world.setting("llm_pred_indent"), -3)
			helpers.assert_eq(world.logged("debug", "Prediction indent: -3."), 1)
		end)
	end)
end)

helpers.describe("generation settings: the switches", function()
	for _, switch in ipairs({
		{ setter = "set_llm_show_info_bar", key = "llm_show_info_bar",
			on = "Info bar: visible.", off = "Info bar: hidden." },
		{ setter = "set_llm_sequential_mode", key = "llm_sequential_mode",
			on = "Sequential mode: on.", off = "Sequential mode: off." },
		{ setter = "set_llm_auto_raise_temp", key = "llm_auto_raise_temp",
			on = "Auto temperature raise: on.", off = "Auto temperature raise: off." },
		{ setter = "set_llm_streaming", key = "llm_streaming", on = "Streaming: on.", off = "Streaming: off." },
		{ setter = "set_llm_streaming_multi", key = "llm_streaming_multi",
			on = "Streaming multi: on.", off = "Streaming multi: off." },
		{ setter = "set_llm_inline_autotype", key = "llm_inline_autotype",
			on = "Inline auto-type: on.", off = "Inline auto-type: off." },
	}) do
		helpers.it("turns " .. switch.key .. " on for true only", function()
			Runtime.with_engine({}, function(world)
				for _, step in ipairs({ { false, false }, { true, true }, { "true", false } }) do
					world.engine[switch.setter](step[1])
					helpers.assert_eq(world.setting(switch.key), step[2])
				end
				helpers.assert_eq(world.logged("debug", switch.on), 1)
				helpers.assert_eq(world.logged("debug", switch.off), 2)
			end)
		end)
	end

	helpers.it("hands the streaming switch to the backends too", function()
		Runtime.with_engine({}, function(world)
			world.engine.set_llm_streaming(false)
			helpers.assert_eq(world.args["core streaming"][1], false)
			world.engine.set_llm_streaming(true)
			helpers.assert_eq(world.args["core streaming"][1], true)
			helpers.assert_eq(world.count("core streaming"), 2)
		end)
	end)
end)
