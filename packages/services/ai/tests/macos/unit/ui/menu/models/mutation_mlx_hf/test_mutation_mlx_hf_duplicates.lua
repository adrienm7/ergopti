--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_duplicates.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Duplicate And Early Delivery Mutation Guards
--- DESCRIPTION:
--- Pins timers that report twice or too late, a scheduler that hands back no
--- timer, and page actions landing while the window factory is still running.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local CLOSE = "HuggingFace prompt close"

local function refuse() return false end

--- Opens the window, then arms one owned timer whose stop can be reported again.
--- @return function report_stop Reports the native stop of that timer once more.
local function armed_with_observer(fx, callback)
	fx.open_prompt()
	local report_stop
	fx.observe_hook = function(_, observer) report_stop = observer end
	helpers.assert_eq(fx.options.schedule_after(0.5, callback, "focus"), true)
	return report_stop
end

helpers.describe("MLX HuggingFace repeated timer reports", function()
	helpers.it("holds the typed token until the running timer callback returns", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			local report_stop, during
			report_stop = armed_with_observer(fx, function()
				report_stop()
				fx.validate("hf_typed")
				during = #seen
			end)
			fx.timers[2].fire()
			helpers.assert_eq(during, 0)
			helpers.assert_eq(#seen, 1)
			helpers.assert_eq(seen[1].token, "hf_typed")
		end)
	end)

	helpers.it("cancels no timer that reported its stop again while its failure is logged", function()
		with(nil, function(fx)
			local during
			local report_stop = armed_with_observer(fx, function() error("timer boom") end)
			fx.error_hook = function()
				fx.error_hook = nil
				report_stop()
				during = fx.pause()
			end
			fx.timers[2].fire()
			helpers.assert_eq(during, true)
			helpers.assert_eq(fx.of("cancel"), {})
		end)
	end)

	helpers.it("does nothing when the opening timer fires a second time", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.settle_hook = refuse
			fx.send("cancel")
			local before = #fx.events
			fx.timers[1].fn()
			helpers.assert_eq(#fx.events, before)
		end)
	end)

	helpers.it("does nothing when a refused opening timer fires after its stop", function()
		with(nil, function(fx)
			fx.after_hook = function(timer) return timer.handle, false end
			fx.cancel_hook, fx.settle_hook = refuse, refuse
			helpers.assert_eq(fx.prompt(), false)
			fx.timers[1].settle()
			helpers.assert_eq(fx.labels(), { "HuggingFace prompt timer start refusal" })
			local before = #fx.events
			fx.timers[1].fn()
			helpers.assert_eq(#fx.events, before)
		end)
	end)
end)

helpers.describe("MLX HuggingFace scheduler without a timer", function()
	helpers.it("observes no opening timer when the scheduler gave none", function()
		with(nil, function(fx)
			fx.after_hook = function() return nil, true end
			helpers.assert_eq(fx.prompt(), false)
			helpers.assert_eq(fx.of("onSettled"), {})
		end)
	end)

	helpers.it("cancels no window timer when the scheduler gave none", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.after_hook = function() return nil, true end
			helpers.assert_eq(fx.options.schedule_after(0.5, function() end, "focus"), false)
			helpers.assert_eq(fx.of("cancel"), {})
		end)
	end)
end)

helpers.describe("MLX HuggingFace early window events", function()
	helpers.it("does not look the application up once authority is lost at the handoff", function()
		with(nil, function(fx)
			-- Read once at admission and once by the timer; the prompt reads it third
			fx.authorized_hook = function(read) return read < 3 end
			fx.open_prompt()
			helpers.assert_eq(fx.of("app_lookup"), {})
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("ends the login as soon as the window closes, even inside its factory", function()
		with(nil, function(fx)
			local during
			fx.show_hook = function(options)
				local view = fixture.new_webview(fx, options)
				options.on_webview_created(view)
				options.on_close()
				during = #fx.terminals
				return view
			end
			fx.open_prompt()
			helpers.assert_eq(during, 1)
			helpers.assert_eq(fx.labels(), { CLOSE })
		end)
	end)
end)

--- Opens a window whose factory fails after `act`, while its delete is refused.
local function fail_factory_after(fx, act)
	fx.show_hook = function(options)
		options.on_webview_created(fixture.new_webview(fx, options))
		fx.delete_hook = refuse
		act()
		fx.delete_hook = nil
		return false
	end
	fx.open_prompt()
	helpers.assert_eq(fx.webview.deletes, 2)
end

helpers.describe("MLX HuggingFace window factory that failed", function()
	helpers.it("drops a token typed in a window whose factory then failed", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			fail_factory_after(fx, function() fx.validate("hf_typed") end)
			helpers.assert_eq(seen, {})
			helpers.assert_eq(fx.terminals, { false })
		end)
	end)

	helpers.it("reports a failed factory as a close even after a cancel click", function()
		with(nil, function(fx)
			fail_factory_after(fx, function() fx.send("cancel") end)
			helpers.assert_eq(fx.labels(), { CLOSE })
		end)
	end)

	helpers.it("does not call the rollback of an unreadable failure a cancellation", function()
		with(nil, function(fx)
			local reads = 0
			local failure = {}
			setmetatable(failure, { __tostring = function()
				reads = reads + 1
				-- Unreadable for the deletion log and for the log of its caller
				if reads <= 2 then error(failure) end
				return "readable"
			end })
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return false
			end
			fx.delete_hook = function()
				fx.delete_hook = nil
				error(failure)
			end
			fx.open_prompt()
			fixture.assert_logged(fx.messages(), "HuggingFace prompt construction raised: ", "readable")
			helpers.assert_eq(fx.webview.deletes, 2)
			helpers.assert_eq(fx.labels(), { CLOSE })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)
end)
