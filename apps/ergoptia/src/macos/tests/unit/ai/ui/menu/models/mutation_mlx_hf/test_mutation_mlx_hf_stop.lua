--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_stop.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Login Stop Mutation Guards
--- DESCRIPTION:
--- Pins how a running login task is signalled, joined and left owned on PAUSE.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with


--- Runs token processing on its own direct flow.
local function process(fx, token)
	return fx.obj._process_hf_token(token, fx.on_done)
end

local function started(body)
	with(nil, function(fx)
		process(fx, "hf_x")
		body(fx, fx.tasks[1])
	end)
end

helpers.describe("MLX HuggingFace login PAUSE (1)", function()
	helpers.it("signals once while the accepted signal is pending", function()
		started(function(fx)
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.of("terminate"), { { "terminate", "HuggingFace login pause" } })
		end)
	end)

	helpers.it("signals again after a refused or truthy signal", function()
		for _, receipt in ipairs({ false, "yes" }) do
			started(function(fx)
				fx.terminate_hook = function() return receipt end
				helpers.assert_eq(fx.pause(), false)
				helpers.assert_eq(fx.pause(), false)
				helpers.assert_eq(#fx.of("terminate"), 2)
			end)
		end
	end)

	for label, probe in pairs({
		["is missing"] = function(task) task.isRunning = false end,
		["raises"] = function(task) task.isRunning = function() error("probe") end end,
		["answers nil"] = function(task) task.isRunning = function() end end,
		["answers running"] = function(task) task.isRunning = function() return true end end,
	}) do
		helpers.it("keeps the task whose running probe " .. label, function()
			started(function(fx, task)
				probe(task)
				helpers.assert_eq(fx.pause(), false)
				helpers.assert_true(fx.deps.active_tasks.hf_login == task)
				helpers.assert_eq(fx.settles, 0)
			end)
		end)
	end

	helpers.it("joins a task proven stopped", function()
		started(function(fx, task)
			task.running = false
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_nil(fx.deps.active_tasks.hf_login)
			helpers.assert_eq(fx.settles, 1)
			task:complete(0)
			helpers.assert_eq(fx.notes(), {}, "the joined task's late terminal is inert")
			helpers.assert_eq(fx.terminals, {})
			helpers.assert_eq(#fx.finishes, 0, "a joined flow owes no terminal")
		end)
	end)

	helpers.it("releases a successor's slot after joining a stopped task", function()
		started(function(fx, task)
			task.running = false
			fx.pause()
			fx.authorized = true
			helpers.assert_eq(process(fx, "hf_y"), true)
		end)
	end)

	helpers.it("accepts completion delivered inside the signal", function()
		started(function(fx, task)
			fx.terminate_hook = function()
				task:complete(0)
				return false
			end
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace login PAUSE (2)", function()
	helpers.it("stays unsettled while start is on the stack", function()
		with(nil, function(fx)
			local during
			fx.start_hook = function(task)
				task.running = false
				during = fx.pause()
				helpers.assert_true(fx.deps.active_tasks.hf_login == task)
			end
			process(fx, "hf_x")
			helpers.assert_eq(during, false)
		end)
	end)

	helpers.it("reports a PAUSE from the terminal notification as unsettled", function()
		started(function(fx, task)
			local during
			fx.notify_hook = function() during = fx.pause() end
			task:complete(0)
			helpers.assert_eq(during, false)
			helpers.assert_eq(fx.terminals, {})
			helpers.assert_eq(fx.pause(), true)
		end)
	end)

	helpers.it("reports a PAUSE from the business callback as unsettled", function()
		started(function(fx, task)
			local during, settles
			fx.done_hook = function()
				during = fx.pause()
				settles = fx.settles
			end
			task:complete(0)
			helpers.assert_eq(during, false)
			helpers.assert_eq(settles, 0, "not settled under its own callback")
			helpers.assert_eq(fx.settles, 1)
		end)
	end)
end)
