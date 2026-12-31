--- tests/unit/ai/engine/prediction/check/test_perform_check_hotstring_wait.lua

--- ==============================================================================
--- MODULE: Prediction Check Beside A Hotstring Tooltip
--- DESCRIPTION:
--- An automatic prediction never covers a hotstring preview that can still
--- expand: it is dropped, or asked again later when the user chained the two.
--- Drives the real engine with its real debounce timer over the native stub.
---
--- FEATURES & RATIONALE:
--- 1. Both callers of the shared deferral are covered: a check run by the
---    debounce timer (which re-arms itself once its callback returned) and a
---    check run directly (which replaces the timer).
--- 2. A deferral that cannot be armed is reported, and its profile label never
---    reaches the next, unrelated check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("tests.support.ai.perform_check_fixture")

local CHAIN_KEY = require("settings._generated.keys").COMMAND.LLM_AFTER_HOTSTRING

--- Shows hotstring rows, and chains the prediction after them when asked.
--- @param fx table
--- @param chained boolean|nil Whether the prediction follows the hotstring.
local function show_rows(fx, chained)
	fx.rows_visible = true
	fx.tooltip.has_visible_hotstring_rows = function()
		fx.stages[#fx.stages + 1] = "rows"
		return fx.rows_visible
	end
	if chained == nil then return end
	package.loaded["ai.engine.bridge"] = {
		get_llm_runtime_setting = function(key)
			fx.asked_setting = key
			return true, chained
		end,
	}
end

--- Returns the only armed native timer.
--- @param fx table
--- @return table timer
local function only_timer(fx)
	local armed = fx.armed_timers()
	helpers.assert_eq(#armed, 1, "exactly one timer waits")
	return armed[1]
end


helpers.describe("perform_check beside hotstring rows", function()
	helpers.it("drops the request when the prediction does not follow the hotstring", function()
		Check.run({}, function(fx)
			show_rows(fx, false)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.stages, { "rows" })
			helpers.assert_eq(#fx.armed_timers(), 0, "nothing asks again")
			helpers.assert_eq(fx.asked_setting, CHAIN_KEY)
			helpers.assert_eq(fx.engine.has_pending_work(), false)
			helpers.assert_eq(fx.logged("debug", "Hotstring tooltip shown — request skipped."), 1)
		end)
	end)

	for name, bridge in pairs({
		["no bridge is loaded"] = false,
		["the bridge is not a module table"] = "loading",
		["the bridge has no settings yet"] = {},
		["the setting is unknown"] = { get_llm_runtime_setting = function() return false, true end },
		["the setting is not a true boolean"] = { get_llm_runtime_setting = function() return true, "on" end },
		["the lookup is not a true boolean"] = { get_llm_runtime_setting = function() return 1, true end },
	}) do
		helpers.it("drops the request when " .. name, function()
			Check.run({}, function(fx)
				show_rows(fx)
				if bridge then package.loaded["ai.engine.bridge"] = bridge end
				fx.engine.perform_check(false)
				helpers.assert_eq(fx.stages, { "rows" })
				helpers.assert_eq(#fx.armed_timers(), 0)
				helpers.assert_eq(fx.logged("error"), 0)
			end)
		end)
	end
end)


helpers.describe("perform_check chained after hotstring rows", function()
	helpers.it("asks again after the configured pause, keeping the profile label", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_debounce(0.4)
			show_rows(fx, true)
			fx.engine.perform_check(false, "Kept label")
			helpers.assert_eq(fx.fetches, 0)
			local timer = only_timer(fx)
			helpers.assert_eq(timer.delay, 0.4)
			helpers.assert_eq(fx.logged("debug", "the request waits for it"), 1)
			fx.rows_visible = false
			timer:fire()
			helpers.assert_eq(fx.fetches, 1, "the request leaves once the rows are gone")
			helpers.assert_eq(fx.args.callbacks[1].profile_name, "Kept label")
			helpers.assert_eq(#fx.armed_timers(), 0)
		end)
	end)

	helpers.it("replaces a debounce already armed instead of adding a second timer", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_debounce(0.4)
			helpers.assert_eq(fx.engine.start_timer(3), true)
			show_rows(fx, true)
			fx.engine.perform_check(false)
			helpers.assert_eq(only_timer(fx).delay, 0.4)
			helpers.assert_eq(fx.logged("error"), 0)
		end)
	end)

	helpers.it("lets the debounce timer re-arm itself after its own callback", function()
		Check.run({}, function(fx)
			fx.engine.set_llm_debounce(0.4)
			show_rows(fx, true)
			fx.engine.perform_check(false, "Kept label")
			only_timer(fx):fire()
			helpers.assert_eq(fx.logged("error"), 0, "a running timer is not asked to stop itself")
			local successor = only_timer(fx)
			helpers.assert_eq(successor.delay, 0.4)
			fx.rows_visible = false
			successor:fire()
			helpers.assert_eq(fx.fetches, 1)
			helpers.assert_eq(fx.args.callbacks[1].profile_name, "Kept label", "the label survives both waits")
		end)
	end)
end)


helpers.describe("perform_check whose hotstring wait is lost", function()
	helpers.it("reports the abandoned wait when the timer lost the check meanwhile", function()
		Check.run({}, function(fx)
			show_rows(fx, true)
			fx.engine.start_timer(1)
			local probe = fx.tooltip.has_visible_hotstring_rows
			fx.tooltip.has_visible_hotstring_rows = function()
				fx.engine.revoke_for_activity()
				return probe()
			end
			only_timer(fx):fire()
			helpers.assert_eq(#fx.armed_timers(), 0, "a revoked check asks for nothing")
			helpers.assert_eq(fx.logged("error", "Hotstring wait timer did not commit"), 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "the running timer cannot be stopped", break_it = function(fx)
			fx.engine.start_timer(3)
			local cancel = fx.scheduler.cancel
			fx.scheduler.cancel = function() return false end
			return function() fx.scheduler.cancel = cancel end
		end },
		{ name = "the new timer cannot be created", break_it = function(fx)
			local new = fx.hs.timer.new
			fx.hs.timer.new = function() return nil end
			return function() fx.hs.timer.new = new end
		end },
	}) do
		helpers.it("abandons the request and its label when " .. case.name, function()
			Check.run({}, function(fx)
				show_rows(fx, true)
				local repair = case.break_it(fx)
				fx.forget()
				fx.engine.perform_check(false, "Abandoned label")
				helpers.assert_eq(fx.logged("error", "Hotstring wait timer did not commit"), 1)
				repair()
				fx.rows_visible = false
				helpers.assert_eq(fx.engine.start_timer(0.5), true)
				only_timer(fx):fire()
				helpers.assert_eq(fx.fetches, 1)
				helpers.assert_nil(fx.args.callbacks[1].profile_name,
					"the next check must not run under the abandoned label")
			end)
		end)
	end
end)


helpers.describe("perform_check reading the hotstring rows", function()
	helpers.it("reports a rows probe that raises and sends nothing", function()
		Check.run({}, function(fx)
			fx.tooltip.has_visible_hotstring_rows = function() error("rows unreadable") end
			fx.engine.perform_check(false)
			helpers.assert_eq(#fx.stages, 0)
			helpers.assert_eq(fx.logged("error", "rows unreadable"), 1)
			helpers.assert_eq(#fx.armed_timers(), 0)
		end)
	end)

	for name, prepare in pairs({
		["no rows are shown"] = function(fx) show_rows(fx, true); fx.rows_visible = false end,
		["the rows probe does not answer true"] = function(fx) show_rows(fx, true); fx.rows_visible = "yes" end,
		["the tooltip has no rows probe"] = function(fx) fx.tooltip.has_visible_hotstring_rows = nil end,
	}) do
		helpers.it("sends at once when " .. name, function()
			Check.run({}, function(fx)
				prepare(fx)
				fx.engine.perform_check(false)
				helpers.assert_eq(fx.fetches, 1)
				helpers.assert_eq(#fx.armed_timers(), 0)
			end)
		end)
	end

	helpers.it("does not ask for the rows when both are shown together", function()
		Check.run({}, function(fx)
			helpers.assert_eq(fx.engine.set_llm_while_hotstring_tooltip("both"), true)
			show_rows(fx, true)
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.count("rows"), 0)
			helpers.assert_eq(fx.fetches, 1)
		end)
	end)

	helpers.it("does not hold a request the user asked for", function()
		Check.run({}, function(fx)
			show_rows(fx, true)
			fx.engine.perform_check(true)
			helpers.assert_eq(fx.count("rows"), 0)
			helpers.assert_eq(fx.fetches, 1)
		end)
	end)
end)


helpers.describe("live perform_check beside a hotstring tooltip", function()
	--- Runs a body with live mode on.
	--- @param body function
	local function live(body)
		Check.run({ profiles = { fix = { id = "fix", label = "Fix" } } }, function(fx)
			helpers.assert_eq(fx.engine.start_live_prompt("fix"), true)
			show_rows(fx, false)
			fx.forget()
			body(fx)
		end)
	end

	helpers.it("waits the live pause, then translates what is typed by then", function()
		live(function(fx)
			-- The menu's own pause is longer: a live wait must not take it.
			fx.engine.set_llm_debounce(0.9)
			local visible = true
			fx.tooltip.is_hotstring_visible = function() return visible end
			fx.engine.perform_check(false)
			helpers.assert_eq(#fx.stages, 0, "neither the prompt nor the rows are looked up while it waits")
			helpers.assert_eq(fx.logged("debug", "live request waits for it"), 1)
			local timer = only_timer(fx)
			helpers.assert_true(math.abs(timer.delay - 0.08) < 1e-9, "the pause of live.json")
			visible = false
			fx.state.buffer = "hello there"
			timer:fire()
			helpers.assert_eq(fx.fetches, 1)
			helpers.assert_eq(fx.last_fetch.context, "hello there")
			helpers.assert_eq(fx.last_fetch.profile_override.id, "fix")
		end)
	end)

	helpers.it("names the live wait when its timer cannot be armed", function()
		live(function(fx)
			fx.tooltip.is_hotstring_visible = function() return true end
			fx.hs.timer.new = function() return nil end
			fx.engine.perform_check(false)
			helpers.assert_eq(fx.logged("error", "Live hotstring wait timer did not commit"), 1)
		end)
	end)

	helpers.it("reports a tooltip probe that raises and sends nothing", function()
		live(function(fx)
			fx.tooltip.is_hotstring_visible = function() error("tooltip unreadable") end
			fx.engine.perform_check(false)
			helpers.assert_eq(#fx.stages, 0)
			helpers.assert_eq(fx.logged("error", "tooltip unreadable"), 1)
			helpers.assert_eq(#fx.armed_timers(), 0)
		end)
	end)

	for name, probe in pairs({
		["is hidden"] = function() return false end,
		["does not answer true"] = function() return 1 end,
		["has no probe"] = false,
	}) do
		helpers.it("asks at once when the hotstring tooltip " .. name, function()
			live(function(fx)
				fx.tooltip.is_hotstring_visible = probe or nil
				fx.engine.perform_check(false)
				helpers.assert_eq(fx.fetches, 1)
				helpers.assert_eq(fx.count("rows"), 0, "live mode has its own tooltip check")
			end)
		end)
	end
end)
