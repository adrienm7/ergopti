--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_stopped_timers.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Stopped Window Timer Mutation Guards
--- DESCRIPTION:
--- Pins who releases a window timer that reported its stop while the scheduler
--- still refuses its cancellation: a later accepted cancellation, never the
--- timer's own late callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local function refuse() return false end

--- Runs the late callback of a revoked window timer whose cancellation was
--- refused, then closes the window, and asserts that only the next accepted
--- PAUSE settles the login.
local function assert_only_pause_settles(fx, ran)
	fx.timers[2].fn()
	fx.options.on_close()
	helpers.assert_eq(ran.count, 0, "a revoked timer runs nothing")
	helpers.assert_eq(fx.settles, 0, "its callback is no accepted cancellation")
	fx.cancel_hook = nil
	helpers.assert_eq(fx.pause(), true)
	helpers.assert_eq(fx.settles, 1)
end

--- Counts the runs of one window timer callback.
local function counted()
	local ran = { count = 0 }
	return ran, function() ran.count = ran.count + 1 end
end

helpers.describe("MLX HuggingFace stopped window timers", function()
	helpers.it("keeps a login owned when PAUSE could not cancel a timer stopped before its callback", function()
		with(nil, function(fx)
			local ran, callback = counted()
			fx.open_prompt()
			helpers.assert_eq(fx.options.schedule_after(0.5, callback, "focus"), true)
			fx.timers[2].settle()
			fx.cancel_hook = refuse
			helpers.assert_eq(fx.pause(), false)
			assert_only_pause_settles(fx, ran)
		end)
	end)

	helpers.it("keeps a login owned when a stopped timer was refused and not canceled", function()
		with(nil, function(fx)
			local ran, callback = counted()
			fx.open_prompt()
			fx.after_hook = function(timer)
				timer.settle()
				return timer.handle, false
			end
			fx.cancel_hook = refuse
			helpers.assert_eq(fx.options.schedule_after(0.5, callback, "focus"), false)
			assert_only_pause_settles(fx, ran)
		end)
	end)
end)
