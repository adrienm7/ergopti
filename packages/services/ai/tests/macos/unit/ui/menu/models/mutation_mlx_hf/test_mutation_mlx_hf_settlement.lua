--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_settlement.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Settlement Mutation Guards
--- DESCRIPTION:
--- Pins what PAUSE answers when a boundary refuses first and frees later, how
--- often a refused settlement is retried, and a login relaunched on its own flow.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local CLOSE = "HuggingFace prompt close"

local function refuse() return false end

--- Refuses to release the script callback, but accepts its installation.
local function refuse_bridge_release(_, fn)
	if fn == nil then return false end
end

--- Refuses the first settlement only.
local function refuse_one_settlement(fx)
	fx.settle_hook = function()
		fx.settle_hook = nil
		return false
	end
end

--- Arms one owned window timer.
local function arm(fx, callback)
	return fx.options.schedule_after(0.5, callback or function() end, "focus")
end

helpers.describe("MLX HuggingFace PAUSE answers", function()
	helpers.it("answers unsettled when a closed window's timer ended only during the PAUSE", function()
		with(nil, function(fx)
			fx.open_prompt()
			arm(fx)
			fx.cancel_hook, fx.set_callback_hook = refuse, refuse_bridge_release
			fx.options.on_close()
			fx.cancel_hook, fx.set_callback_hook = nil, nil
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.pause(), true)
		end)
	end)

	helpers.it("answers unsettled when the provenance refuses a closed window's settlement", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.set_callback_hook = refuse_bridge_release
			fx.options.on_close()
			fx.set_callback_hook, fx.settle_hook = nil, refuse
			helpers.assert_eq(fx.pause(), false)
			fx.settle_hook = nil
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("answers unsettled when the opening timer's stop was refused yet reported", function()
		with(nil, function(fx)
			fx.prompt()
			fx.cancel_hook = function(handle)
				handle.record.settle()
				return false
			end
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("signals again when a second PAUSE lands inside the post-start signal", function()
		with(nil, function(fx)
			fx.start_hook = function()
				fx.pause()
				return true
			end
			fx.terminate_hook = function()
				if #fx.of("terminate") == 2 then fx.pause() end
				return true
			end
			fx.obj._process_hf_token("hf_x", fx.on_done)
			helpers.assert_eq(fx.of("terminate"), {
				{ "terminate", "HuggingFace login pause" },
				{ "terminate", "HuggingFace login reentrant pause" },
				{ "terminate", "HuggingFace login pause" },
			})
		end)
	end)
end)

helpers.describe("MLX HuggingFace settlement retries", function()
	helpers.it("settles within the PAUSE that destroys the window after one refusal", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.delete_hook = function(view)
				setmetatable(view, nil)
				return nil
			end
			refuse_one_settlement(fx)
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("settles a window revoked as it opened after one refusal", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				local view = fixture.new_webview(fx, options)
				options.on_webview_created(view)
				fx.authorized = false
				return view
			end
			refuse_one_settlement(fx)
			fx.open_prompt()
			helpers.assert_eq(fx.webview.deletes, 1)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("delivers a held terminal when the next token request finds the bridge free", function()
		with(nil, function(fx)
			fx.set_callback_hook = refuse
			fx.open_prompt()
			helpers.assert_eq(fx.terminals, {})
			fx.set_callback_hook = nil
			helpers.assert_eq(fx.obj._process_hf_token("", fx.on_done, fx.child), false)
			helpers.assert_eq(fx.labels(), { "HuggingFace prompt bridge callback refusal" })
			helpers.assert_eq(fx.terminals, { false })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	--- Fires one more window timer and returns how many settlements it attempted.
	local function attempts_of_a_late_timer(fx)
		local before = #fx.of("settle")
		helpers.assert_eq(arm(fx), true)
		fx.timers[#fx.timers].fire()
		return #fx.of("settle") - before
	end

	helpers.it("attempts one settlement per late timer once a retry closed the prompt", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.set_callback_hook = refuse_bridge_release
			fx.options.on_close()
			fx.set_callback_hook, fx.settle_hook = nil, refuse
			helpers.assert_eq(fx.prompt(), false)
			helpers.assert_eq(fx.labels(), { CLOSE })
			helpers.assert_eq(attempts_of_a_late_timer(fx), 1)
		end)
	end)

	helpers.it("attempts one settlement per late timer once a timer closed the prompt", function()
		with(nil, function(fx)
			fx.open_prompt()
			arm(fx)
			fx.cancel_hook, fx.settle_hook = refuse, refuse
			fx.options.on_close()
			fx.cancel_hook = nil
			fx.timers[2].settle()
			helpers.assert_eq(fx.labels(), { CLOSE })
			helpers.assert_eq(attempts_of_a_late_timer(fx), 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace work started by the business callback", function()
	--- Relaunches one login on the flow whose terminal is being delivered.
	local function relaunch_on_done(fx)
		fx.done_hook = function()
			fx.done_hook = nil
			helpers.assert_eq(fx.obj._process_hf_token("hf_again", fx.on_done, fx.child), true)
		end
	end

	helpers.it("waits for a window timer armed by the callback", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.done_hook = function() arm(fx) end
			fx.send("cancel")
			helpers.assert_eq(fx.terminals, { false })
			helpers.assert_eq(fx.settles, 0, "the timer is still armed")
			fx.timers[2].fire()
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("stays unsettled under the notification of a relaunched login", function()
		with(nil, function(fx)
			fx.open_prompt()
			relaunch_on_done(fx)
			fx.send("cancel")
			local during
			fx.notify_hook = function() during = fx.pause() end
			fx.tasks[1]:complete(0)
			helpers.assert_eq(during, false)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("signals a relaunched login on PAUSE", function()
		with(nil, function(fx)
			fx.obj._process_hf_token("hf_x", fx.on_done)
			relaunch_on_done(fx)
			fx.tasks[1]:complete(0)
			helpers.assert_eq(#fx.tasks, 2)
			fx.pause()
			helpers.assert_eq(fx.of("terminate"), { { "terminate", "HuggingFace login pause" } })
		end)
	end)

	helpers.it("signals a relaunched login although the first one was already signaled", function()
		with(nil, function(fx)
			fx.input_hook = function(task)
				task.running = true
				return false
			end
			fx.obj._process_hf_token("hf_x", fx.on_done)
			fx.input_hook = nil
			relaunch_on_done(fx)
			fx.tasks[1]:complete(1)
			helpers.assert_eq(#fx.tasks, 2)
			fx.pause()
			helpers.assert_eq(fx.of("terminate"), {
				{ "terminate", "HuggingFace login stdin refusal" },
				{ "terminate", "HuggingFace login pause" },
			})
		end)
	end)
end)
