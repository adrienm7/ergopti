--- tests/unit/metrics/ui/typing/test_typing_window_lifecycle.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Window Lifecycle Answers
--- DESCRIPTION:
--- What opening and closing the typing dashboard answers and records when a
--- native step is refused: the caller learns it did not commit, and the log
--- names what is still held.
--- ==============================================================================

local helpers = require("tests.helpers")
local load_dashboard = require("tests.support.metrics.typing_fixture")
local Scope = require("tests.support.metrics.typing_scope")
local Page = require("tests.support.metrics.ui.typing_page")

--- A scheduler whose cancellations `refused(handle)` can turn down.
local function scheduler(refused)
	local state = { after = {}, delays = {} }
	state.port = {
		after = function(delay, run)
			local handle = { timer = {} }
			state.delays[#state.delays + 1] = delay
			state.after[#state.after + 1] = { handle = handle, run = run }
			return handle, true
		end,
		every = function()
			state.poller = { timer = {} }
			return state.poller, true
		end,
		cancel = function(handle)
			if refused and refused(handle, state) then return false end
			handle.timer = nil
			return true
		end,
	}
	return state
end

--- Collects the error lines the loaded dashboard writes.
local function errors_of()
	local errors = {}
	package.loaded["core.logger.engine.logger"].error = function(_, template, ...)
		errors[#errors + 1] = string.format(template, ...)
	end
	return errors
end

local function logged(lines, text)
	for _, line in ipairs(lines) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

helpers.describe("typing dashboard: refused openings", function()
	Scope.it("names the missing ingest subscription", function()
		local dashboard = load_dashboard(scheduler().port)
		local errors = errors_of()
		package.loaded["metrics.engine.journal.log_manager"] = {}
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_true(logged(errors, "LogManager.on_ingest_done is unavailable"),
			table.concat(errors, " | "))
	end)

	Scope.it("opens nothing without its page assets", function()
		local dashboard, context = load_dashboard(scheduler().port)
		package.loaded["hs.fs"].dir = function() return nil end
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq(context.webviews_created, 0)
	end)

	Scope.it("records a refused startup window it cannot delete", function()
		local port = scheduler().port
		port.after = function() return nil, false end
		local dashboard = load_dashboard(port, nil, { delete_throws = true })
		local errors = errors_of()
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_true(logged(errors, "startup cleanup did not commit; exact WebView retained"),
			table.concat(errors, " | "))
	end)
end)

helpers.describe("typing dashboard: refused closings", function()
	Scope.it("answers false while a pending paint cannot be stopped", function()
		local state = scheduler(function(handle, own) return handle ~= own.poller end)
		local dashboard = load_dashboard(state.port)
		local errors = errors_of()
		helpers.assert_eq(dashboard.show(), true)
		helpers.assert_eq(dashboard.close(), false)
		helpers.assert_true(logged(errors, "close retained timer cleanup debt"),
			table.concat(errors, " | "))
	end)

	Scope.it("records a window it cannot delete", function()
		local controls = {}
		local dashboard = load_dashboard(scheduler().port, nil, controls)
		local errors = errors_of()
		helpers.assert_eq(dashboard.show(), true)
		controls.delete_throws = true
		helpers.assert_eq(dashboard.close(), false)
		helpers.assert_true(logged(errors, "close did not commit; exact WebView retained"),
			table.concat(errors, " | "))
	end)

	Scope.it("reports a poller it cannot stop when the user closes the window", function()
		local state = scheduler(function(handle, own) return handle == own.poller end)
		local dashboard, context = load_dashboard(state.port)
		local errors = errors_of()
		helpers.assert_eq(dashboard.show(), true)
		context.on_close()
		helpers.assert_true(logged(errors, "close retained timer cleanup debt"),
			table.concat(errors, " | "))
	end)

	Scope.it("reports a fired timer that could not be stopped, and still paints", function()
		local state = scheduler()
		local dashboard = load_dashboard(state.port)
		local errors = errors_of()
		helpers.assert_eq(dashboard.show(), true)
		local armed = #state.after
		state.after[1].run()
		helpers.assert_true(logged(errors, "Dashboard bootstrap continuation retained timer cleanup debt."),
			table.concat(errors, " | "))
		helpers.assert_true(#state.after > armed, "the fresh figures are still requested")
	end)

	Scope.it("answers false when a log sink closes the dashboard being toggled", function()
		local dashboard, context = load_dashboard(scheduler().port, nil, { focused = true })
		helpers.assert_eq(dashboard.show(), true)
		local logger = package.loaded["core.logger.engine.logger"]
		local nested = false
		logger.debug = function(_, template)
			if template:find("already focused", 1, true) and not nested then
				nested = true
				logger.debug = function() end
				dashboard.close()
			end
		end
		helpers.assert_eq(dashboard.show(), false, "the outer toggle no longer owns a window")
		helpers.assert_eq(context.deleted, 1)
	end)

	Scope.it("refreshes on the next turn after an ingest", function()
		local state = scheduler()
		local dashboard = load_dashboard(state.port)
		helpers.assert_eq(dashboard.show(), true)
		helpers.assert_eq(dashboard.push_live_update(), true)
		helpers.assert_eq(state.delays[#state.delays], 0)
	end)
end)

helpers.describe("typing dashboard: refused reopenings", function()
	helpers.it("refuses to reopen while the earlier projection cannot be stopped", function()
		Page.run(function(desk)
			local cancel = desk.scheduler.cancel
			desk.timers[1]()
			desk.scheduler.cancel = function() return false end
			desk.dashboard.close()
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_true(logged(desk.errors, "prior projection cleanup remains pending"),
				table.concat(desk.errors, " | "))
			desk.scheduler.cancel = cancel
		end)
	end)
end)
