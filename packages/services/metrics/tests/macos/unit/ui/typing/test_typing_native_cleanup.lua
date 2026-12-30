--- tests/unit/metrics/ui/typing/test_typing_native_cleanup.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, Timers And Windows Given Back
--- DESCRIPTION:
--- What the dashboard returns to macOS when it closes, and what the log says
--- when macOS refuses. A timer that is kept would go on reading the history of
--- a user who closed the window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.metrics.typing_scope")
local load_dashboard = require("tests.support.metrics.typing_fixture")
local Probe = require("tests.support.metrics.ui.window_probe")

local lines_of, count = Probe.lines_of, Probe.count

--- A scheduler that counts how often each timer is stopped.
local function scheduler(cancel)
	local state = { stops = {}, most = 0 }
	state.port = {
		after = function() return { timer = {} }, true end,
		every = function() return { timer = {} }, true end,
		cancel = function(handle)
			if cancel then return cancel(handle) end
			state.stops[handle] = (state.stops[handle] or 0) + 1
			state.most = math.max(state.most, state.stops[handle])
			handle.timer = nil
			return true
		end,
	}
	return state
end

helpers.describe("typing dashboard: what closing gives back", function()
	Scope.it("stops each timer once, however often the window is opened and closed", function()
		local state = scheduler()
		local dashboard = load_dashboard(state.port)
		for _ = 1, 3 do
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(dashboard.close(), true)
		end
		helpers.assert_eq(state.most, 1)
	end)

	Scope.it("does not stop a timer that has already fired", function()
		local state = scheduler()
		local fired = {}
		state.port.after = function(_, run)
			local handle = { timer = {} }
			fired[#fired + 1] = { handle = handle, run = run }
			return handle, true
		end
		local dashboard = load_dashboard(state.port)
		helpers.assert_eq(dashboard.show(), true)
		helpers.assert_eq(dashboard.push_live_update(), true)
		fired[2].handle.timer = nil
		fired[2].run()
		helpers.assert_eq(dashboard.close(), true)
		helpers.assert_nil(state.stops[fired[2].handle])
		helpers.assert_eq(state.stops[fired[1].handle], 1, "the one still waiting is stopped")
	end)

	Scope.it("says the window is closed once, even when macOS confirms it afterwards", function()
		local dashboard, context = load_dashboard(scheduler().port)
		local said = lines_of("info")
		helpers.assert_eq(dashboard.show(), true)
		helpers.assert_eq(dashboard.close(), true)
		context.on_close()
		helpers.assert_eq(count(said, "Typing metrics dashboard closed."), 1)
	end)
end)

helpers.describe("typing dashboard: closing the window itself", function()
	Scope.it("counts one closing when macOS reports it from inside the deletion", function()
		local dashboard, context = load_dashboard(scheduler().port)
		local said = lines_of("info")
		helpers.assert_eq(dashboard.show(), true)
		helpers.assert_true(dashboard.window() == context.webview)
		context.webview.delete = function() context.on_close() end
		helpers.assert_eq(dashboard.close(), true)
		helpers.assert_nil(dashboard.window())
		helpers.assert_eq(count(said, "Typing metrics dashboard closed."), 1)
	end)

	Scope.it("counts one closing when macOS reports the user's click twice", function()
		local dashboard, context = load_dashboard(scheduler().port)
		local said = lines_of("info")
		helpers.assert_eq(dashboard.show(), true)
		context.on_close()
		context.on_close()
		helpers.assert_eq(count(said, "Typing metrics dashboard closed."), 1)
	end)

	Scope.it("keeps a window that cannot be deleted at all, and says so", function()
		local dashboard, context = load_dashboard(scheduler().port)
		local errors = lines_of("error")
		helpers.assert_eq(dashboard.show(), true)
		context.webview.delete = nil
		helpers.assert_eq(dashboard.close(), false)
		helpers.assert_true(dashboard.window() == context.webview)
		helpers.assert_eq(errors, { "Typing metrics close refused; owned WebView has no delete method." })
	end)
end)

helpers.describe("typing dashboard: what macOS refuses to take back", function()
	for label, case in pairs({
		["answers no"] = { cancel = function() return false end, said = "exact handle retained: false." },
		["answers nothing"] = { cancel = function() return nil end, said = "exact handle retained: nil." },
		["raises"] = { cancel = function() error("the run loop is gone") end, said = "the run loop is gone" },
	}) do
		Scope.it("names a timer whose stop " .. label, function()
			local dashboard = load_dashboard(scheduler(case.cancel).port)
			local errors = lines_of("error")
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_true(count(errors, "Dashboard timer cleanup failed") > 0)
			helpers.assert_true(count(errors, case.said) > 0, table.concat(errors, " | "))
		end)
	end

	Scope.it("names what a refused opening could not give back", function()
		local state = scheduler(function() return false end)
		state.port.every = function() return nil, false end
		local dashboard = load_dashboard(state.port, nil, { delete_throws = true })
		local errors = lines_of("error")
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq(count(errors, "startup rollback retained timer cleanup debt."), 1)
		helpers.assert_eq(count(errors, "startup rollback retained WebView cleanup debt."), 1)
	end)

	Scope.it("names a refused opening whose window cannot be deleted at all", function()
		local state = scheduler()
		state.port.after = function() return nil, false end
		local dashboard, context = load_dashboard(state.port)
		context.webview.delete = nil
		local errors = lines_of("error")
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq(dashboard.close(), false)
		helpers.assert_eq(count(errors, "WebView has no delete method."), 2, table.concat(errors, " | "))
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_contains(errors[#errors], "startup refused: prior WebView cleanup remains pending.")
	end)
end)

helpers.describe("typing dashboard: after a refused opening", function()
	Scope.it("ignores a first paint that fires while macOS refuses its timer", function()
		local state = scheduler()
		state.port.after = function(_, run)
			run()
			return nil, false
		end
		local dashboard, context = load_dashboard(state.port)
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq(context.evaluated, 0)
	end)

	Scope.it("still notices when the user closes the next window", function()
		local state = scheduler()
		local after = state.port.after
		state.port.after = function() return nil, false end
		local dashboard, context = load_dashboard(state.port)
		helpers.assert_eq(dashboard.show(), false)
		state.port.after = after
		helpers.assert_eq(dashboard.show(), true)
		context.on_close()
		helpers.assert_nil(dashboard.window())
	end)
end)

helpers.describe("typing dashboard: a live refresh whose timer is refused", function()
	for label, case in pairs({
		["is not running"] = { answer = function(handle) return handle, false end, said = "false.", stops = 1 },
		["was never given"] = { answer = function() return nil, true end, said = "true." },
		["raises"] = { answer = function() error("the run loop is gone") end, said = "the run loop is gone" },
	}) do
		Scope.it("is reported, and a timer that " .. label .. " is not kept", function()
			local state = scheduler()
			local dashboard = load_dashboard(state.port)
			helpers.assert_eq(dashboard.show(), true)
			local handle = { timer = {} }
			state.port.after = function() return case.answer(handle) end
			local errors = lines_of("error")
			helpers.assert_eq(dashboard.push_live_update(), false)
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "Live metrics manifest refresh continuation timer was not committed: ")
			helpers.assert_contains(errors[1], case.said)
			helpers.assert_eq(state.stops[handle], case.stops)
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_eq(state.stops[handle], case.stops, "closing has nothing left to stop")
		end)
	end
end)
