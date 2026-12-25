--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_edges.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Edge Mutation Guards
--- DESCRIPTION:
--- Pins the outcomes of a failed window factory, of late deliveries from a
--- retired window or flow, of refused timers and of unusual token texts.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

--- A factory failure fails the login; nothing may report it as the user's own cancel.
local function assert_failed_not_cancelled(fx)
	helpers.assert_eq(fx.terminals, { false })
	helpers.assert_eq(#fx.labels(), 1)
	helpers.assert_true(fx.labels()[1] ~= "HuggingFace prompt cancellation")
	helpers.assert_eq(fx.settles, 1)
end

helpers.describe("MLX HuggingFace window factory failures", function()
	helpers.it("does not call a created window that is not returned a cancellation", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return false
			end
			fx.prompt()
			fx.timers[1].fire()
			assert_failed_not_cancelled(fx)
		end)
	end)

	helpers.it("does not call a factory that raises after creating a cancellation", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				error("factory boom")
			end
			fx.prompt()
			fx.timers[1].fire()
			assert_failed_not_cancelled(fx)
		end)
	end)

	helpers.it("rolls back no window when the failure precedes it", function()
		with(nil, function(fx)
			fx.app_hook = function() error("lookup boom") end
			fx.prompt()
			fx.timers[1].fire()
			helpers.assert_eq(#fx.errors, 1)
			fixture.assert_logged(fx.messages(), "HuggingFace prompt construction raised: ", "lookup boom")
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("fails the login when the factory returns another window", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return {}
			end
			fx.prompt()
			fx.timers[1].fire()
			fx.options.on_close()
			helpers.assert_eq(fx.terminals, { false })
			helpers.assert_eq(fx.labels(), { "HuggingFace prompt webview identity refusal" })
		end)
	end)
end)

helpers.describe("MLX HuggingFace late deliveries", function()
	helpers.it("keeps the new flow owned when a retired window closes again", function()
		with(nil, function(fx)
			fx.open_prompt()
			local retired_close = fx.options.on_close
			fx.send("cancel")
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.prompt(), true)
			retired_close()
			helpers.assert_eq(fx.prompt(), false, "the second flow still owns the slot")
		end)
	end)

	helpers.it("ignores a page message while the closed window waits for a timer", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.schedule_after(0.5, function() end, "focus")
			fx.cancel_hook = function() return false end
			fx.options.on_close()
			fx.send("open_link")
			helpers.assert_eq(#fx.of("openURL"), 0)
		end)
	end)
end)

helpers.describe("MLX HuggingFace timer refusals", function()
	helpers.it("releases a refused timer as soon as it stops on its own", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.after_hook = function(timer) return timer.handle, false end
			fx.cancel_hook = function() return false end
			fx.options.schedule_after(0.5, function() end, "focus")
			fx.cancel_hook = nil
			fx.timers[2].settle()
			local cancels = fx.timers[2].cancels
			fx.send("cancel")
			helpers.assert_eq(fx.timers[2].cancels, cancels, "nothing is left to cancel")
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("forgets a refused timer once its cancellation succeeds", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.observe_hook = function() return false end
			fx.options.schedule_after(0.5, function() end, "focus")
			fx.observe_hook = nil
			fx.send("cancel")
			helpers.assert_eq(fx.timers[2].cancels, 1)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("reports a refused cancellation even when the timer stopped", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.schedule_after(0.5, function() end, "focus")
			fx.cancel_hook = function(handle)
				handle.record.settle()
				return false
			end
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("cancels no timer that another cancellation already released", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.schedule_after(0.5, function() end, "first")
			fx.options.schedule_after(0.5, function() end, "second")
			fx.cancel_hook = function(handle)
				fx.cancel_hook = nil
				local other = handle == fx.timers[2].handle and fx.timers[3] or fx.timers[2]
				other.settle()
				other.fn()
			end
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.timers[2].cancels + fx.timers[3].cancels, 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace unusual token texts", function()
	for _, case in ipairs({
		{ name = "stores a typed text of any spelling", file = nil, typed = "mutated", sent = "mutated" },
		{ name = "completes a typed tail from the stored text", file = "mutated", typed = "ated",
			sent = "mutated" },
		{ name = "completes a typed tail of any spelling", file = "hf_mutated", typed = "mutated",
			sent = "hf_mutated" },
	}) do
		helpers.it(case.name, function()
			with(nil, function(fx)
				fx.token_file = case.file
				local seen = fx.capture_token()
				fx.open_prompt()
				fx.validate(case.typed)
				helpers.assert_eq(seen[1] and seen[1].token, case.sent)
			end)
		end)
	end

	helpers.it("hands the validation script to the interpreter", function()
		with(nil, function(fx)
			fx.obj._process_hf_token("hf_x", fx.on_done)
			local args = fx.tasks[1].args
			helpers.assert_eq({ args[1], args[2] }, { "-u", "-c" })
			helpers.assert_true(args[3]:find("sys.stdin.readline", 1, true) ~= nil)
			helpers.assert_true(args[3]:find("/api/whoami-v2", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("MLX HuggingFace re-entrant deliveries", function()
	helpers.it("ignores a page message delivered while the closed window cancels a timer", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.schedule_after(0.5, function() end, "focus")
			fx.cancel_hook = function()
				fx.cancel_hook = nil
				fx.send("open_link")
			end
			fx.options.on_close()
			helpers.assert_eq(#fx.of("openURL"), 0)
		end)
	end)

	helpers.it("stays unsettled under a page message after a timer ran inside it", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.schedule_after(0.5, function() end, "focus")
			local during
			fx.open_url_hook = function()
				fx.timers[2].fire()
				during = fx.pause()
			end
			fx.send("open_link")
			helpers.assert_eq(during, false)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("joins a window timer paused while it is being observed", function()
		with(nil, function(fx)
			fx.open_prompt()
			local during
			fx.observe_hook = function()
				fx.observe_hook = nil
				during = fx.pause()
			end
			fx.options.schedule_after(0.5, function() end, "focus")
			helpers.assert_eq(during, true)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("joins the opening timer paused while it is being observed", function()
		with(nil, function(fx)
			local during
			fx.observe_hook = function()
				fx.observe_hook = nil
				during = fx.pause()
			end
			fx.prompt()
			helpers.assert_eq(during, true)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("rolls back no window when the screen lookup raises before it", function()
		with(nil, function(fx)
			fx.screen_hook = function() error("screen boom") end
			fx.set_callback_hook = function(_, fn) if fn == nil then return false end end
			fx.prompt()
			fx.timers[1].fire()
			for _, message in ipairs(fx.messages()) do
				helpers.assert_nil(message:find("rollback", 1, true), message)
			end
		end)
	end)

	helpers.it("falls back to a full HD screen when no screen answers", function()
		with(nil, function(fx)
			fx.screen_hook = function() return nil end
			fx.open_prompt()
			helpers.assert_eq(fx.options.frame, { x = 180, y = 340, w = 1560, h = 400 })
		end)
	end)
end)
