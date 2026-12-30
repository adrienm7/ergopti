--- tests/unit/onboarding/privacy_settings/test_privacy_settings_drag_panel_mutation.lua

--- ==============================================================================
--- MODULE: Privacy Settings Drag Panel, Exact Behaviour
--- DESCRIPTION:
--- Pins the icon's arguments, moves, ownership of the running process, the
--- relaunch bounds at their boundaries and every log line of its life.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "onboarding.adapters.privacy_settings_drag_panel"
local APP, OTHER = "/Applications/A.app", "/Applications/B.app"
local MODULES = { "core.logger.engine.logger", "onboarding.adapters.privacy_settings_drag_panel",
	"core.process.adapters.shell_runner", "keyboard.adapters.karabiner.lease_helper",
	"core.events.timer_scheduler", "core.timing.engine.timings", "updater.engine.release_installer" }

--- Runs a case against a fresh panel: two early exits allowed, 100 ms backoff, 1000 ms stable run.
--- @param fn function Receives the panel and the world.
local function with_panel(fn)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local w = { lines = lines, now_ms = 5000, children = {}, start_result = true, input_result = true,
			terminate_result = true, launcher = "/L" }
		local function timing(expected)
			return function(category, key)
				assert(category == "ui", "unexpected timing category " .. tostring(category))
				return assert(expected[key], "unexpected timing key " .. tostring(key))
			end
		end
		package.loaded["core.timing.engine.timings"] = {
			count = timing({ permissions_assistant_drag_relaunch_attempts = 2 }),
			ms = timing({ permissions_assistant_drag_relaunch_backoff_ms = 100,
				permissions_assistant_drag_stable_ms = 1000 }),
		}
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return w.now_ms * 1000000 end }
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = {
			resolve = function()
				if w.launcher then return w.launcher, nil, { ENV = "1" } end
				return nil, "not packaged"
			end,
		}
		package.loaded["updater.engine.release_installer"] = { launcher_pid = function() return w.pid end }
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(executable, argv, done, chunk, environment)
				local child = { executable = executable, argv = argv, done = done, chunk = chunk,
					environment = environment, inputs = {}, terminated = 0 }
				w.children[#w.children + 1] = child
				child.handle = {
					start = function() return w.start_result end,
					terminate = function()
						child.terminated = child.terminated + 1
						if w.terminate_raises then error("gone", 0) end
						return w.terminate_result
					end,
					set_input = function(text) child.inputs[#child.inputs + 1] = text; return w.input_result end,
				}
				return child.handle
			end,
		}
		w.Panel = require("onboarding.adapters.privacy_settings_drag_panel")
		fn(w.Panel, w)
	end)
end

local function line(level, text) return level .. "|" .. TAG .. "|" .. text end
local TRIP = "error|" .. TAG .. "|The drag icon exited early 2 times in a row; it is not relaunched again: "





-- ======================================
-- ======================================
-- ======= 1/ Arguments and moves =======
-- ======================================
-- ======================================

helpers.describe("drag panel: points and arguments", function()
	helpers.it("formats finite points with one decimal", function()
		with_panel(function(Panel)
			helpers.assert_eq(Panel.point(-1.26, 1000), "-1.3,1000.0")
			local inf, nan = math.huge, 0 / 0
			for _, bad in ipairs({ { "1", 2 }, { 1, "2" }, { nan, 2 }, { 1, nan }, { inf, 2 }, { 1, inf },
				{ -inf, 2 }, { 1, -inf } }) do
				local err = Log.raised(function() Panel.point(bad[1], bad[2]) end)
				helpers.assert_contains(err, ": privacy_settings_drag_panel.point: x and y must be finite numbers")
				helpers.assert_contains(err, "test_privacy_settings_drag_panel_mutation.lua:")
			end
		end)
	end)

	helpers.it("accepts only an absolute .app path, blamed on the caller", function()
		with_panel(function(Panel, w)
			for _, bad in ipairs({ 3, "a.app", "/.app", "/a.apps", "/a.app/x", "/aapp" }) do
				local err = Log.raised(function() Panel.show(bad, 1, 2) end)
				helpers.assert_contains(err, ": privacy_settings_drag_panel.show: app_path must be an absolute .app path")
				helpers.assert_contains(err, "test_privacy_settings_drag_panel_mutation.lua:")
			end
			helpers.assert_eq(#w.children, 0)
		end)
	end)

	helpers.it("keeps the two refusal texts apart", function()
		with_panel(function(Panel)
			helpers.assert_eq(Panel.WAITING, "the icon waits before its next launch")
			helpers.assert_eq(Panel.GAVE_UP, "the icon exited early too often and is not launched again")
		end)
	end)

	helpers.it("spawns the launcher role with its environment and streams it", function()
		with_panel(function(Panel, w)
			helpers.assert_eq(table.pack(Panel.show(APP, 1, 2)), { n = 1, true })
			local child = w.children[1]
			helpers.assert_eq(child.executable, "/L")
			helpers.assert_eq(child.argv, { "--permission-drag-panel", "--app", APP, "--at", "1.0,2.0" })
			helpers.assert_eq(child.environment, { ENV = "1" })
			helpers.assert_eq(child.chunk(nil, nil, nil), true)
			helpers.assert_eq(Panel.is_shown(), true)
			helpers.assert_eq(w.lines, { line("start", "Showing the drag icon of " .. APP .. "…"),
				line("success", "The drag icon of " .. APP .. " is shown.") })
		end)
	end)

	helpers.it("moves the running icon only when its point changes", function()
		with_panel(function(Panel, w)
			helpers.assert_eq(Panel.move(1, 2), false)
			Panel.show(APP, 1, 2)
			helpers.assert_eq(Panel.move(1, 2), true)
			helpers.assert_eq(Panel.show(APP, 1.01, 2), true)
			helpers.assert_eq(w.children[1].inputs, {})
			helpers.assert_eq(Panel.move(3, 4), true)
			helpers.assert_eq(Panel.move(3, 4), true)
			helpers.assert_eq(w.children[1].inputs, { "at 3.0,4.0\n" })
			helpers.assert_eq(#w.children, 1)
		end)
	end)

	helpers.it("reports a refused move and tries the same point again", function()
		with_panel(function(Panel, w)
			Panel.show(APP, 1, 2)
			w.input_result = "queued"
			helpers.assert_eq(Panel.move(3, 4), false)
			helpers.assert_eq(w.lines[#w.lines], line("error", "The drag icon of " .. APP .. " could not be moved."))
			w.input_result = true
			helpers.assert_eq(Panel.move(3, 4), true)
			helpers.assert_eq(#w.children[1].inputs, 2)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Process ownership =======
-- ====================================
-- ====================================

--- Registers the cases of "ownership, exits and bounds" (part 1 of 3).
local function cases_ownership_exits_and_bounds_1()
	helpers.it("hides once, logs it and names the exit it asked for", function()
		with_panel(function(Panel, w)
			Panel.hide()
			helpers.assert_eq(w.lines, {})
			Panel.show(APP, 1, 2)
			Panel.hide()
			Panel.hide()
			local child = w.children[1]
			helpers.assert_eq(child.terminated, 1)
			helpers.assert_eq(Panel.is_shown(), false)
			helpers.assert_eq(w.lines[#w.lines], line("info", "The drag icon of " .. APP .. " was hidden."))
			child.done(15, "", "")
			helpers.assert_eq(w.lines[#w.lines], line("info", "The drag icon of " .. APP .. " exited with 15."))
		end)
	end)

	helpers.it("warns when termination is refused or raises", function()
		for _, case in ipairs({ { result = "maybe", detail = "maybe" }, { raises = true, detail = "gone" } }) do
			with_panel(function(Panel, w)
				Panel.show(APP, 1, 2)
				w.terminate_result, w.terminate_raises = case.result, case.raises
				Panel.hide()
				helpers.assert_eq(w.lines[#w.lines], line("warn",
					"The drag icon of " .. APP .. " did not accept termination: " .. case.detail .. "."))
			end)
		end
	end)

	helpers.it("shows another bundle at once, and the retired exit touches nothing", function()
		with_panel(function(Panel, w)
			Panel.show(APP, 1, 2)
			helpers.assert_eq(Panel.show(OTHER, 1, 2), true)
			helpers.assert_eq(w.children[1].terminated, 1)
			w.children[1].done(0, "", "")
			helpers.assert_eq(Panel.is_shown(), true, "the new icon is still owned")
			w.children[2].done(0, "", "")
			helpers.assert_eq(Panel.is_shown(), false)
			helpers.assert_eq({ Panel.show(OTHER, 1, 2) }, { false, Panel.WAITING },
				"the new icon's early exit counted: the retired exit did not settle it")
		end)
	end)

	helpers.it("passes the launcher's process id on", function()
		with_panel(function(Panel, w)
			w.pid = "99"
			Panel.show(APP, 1, 2)
			helpers.assert_eq(table.concat(w.children[1].argv, "|"),
				"--permission-drag-panel|--app|" .. APP .. "|--at|1.0,2.0|--launcher|99")
		end)
	end)
end

--- Registers the cases of "ownership, exits and bounds" (part 2 of 3).
local function cases_ownership_exits_and_bounds_2()
	helpers.it("names what the exit said, else the last streamed line, trimmed", function()
		local cases = {
			{ said = { "first\n", "last \n\n" }, stderr = "", detail = "last" },
			{ said = { "streamed", "" }, stderr = nil, detail = "streamed" },
			{ said = { "streamed" }, stderr = "final\n", detail = "final" },
			{ said = {}, stderr = "", detail = "the role gave no reason" },
			{ said = { " \n" }, stderr = "", detail = "the role gave no reason" },
		}
		for _, case in ipairs(cases) do
			with_panel(function(Panel, w)
				Panel.show(APP, 1, 2)
				local child = w.children[1]
				for _, text in ipairs(case.said) do helpers.assert_eq(child.chunk(nil, "", text), true) end
				child.done(3, "", case.stderr)
				helpers.assert_eq(w.lines[#w.lines], line("error",
					"The drag icon of " .. APP .. " exited by itself with 3: " .. case.detail .. "."))
			end)
		end
	end)

	helpers.it("backs off, then gives up after two early exits, naming the last reason", function()
		with_panel(function(Panel, w)
			Panel.show(APP, 1, 2)
			w.children[1].done(1, "", "no window")
			w.now_ms = w.now_ms + 99
			helpers.assert_eq({ Panel.show(APP, 1, 2) }, { false, Panel.WAITING })
			w.now_ms = w.now_ms + 1
			helpers.assert_eq(Panel.show(APP, 1, 2), true)
			w.now_ms = w.now_ms + 999
			w.children[2].done(1, "", "no window")
			helpers.assert_eq(Panel.gave_up(), true)
			helpers.assert_eq(Log.level(w.lines, "error")[2], TRIP .. "no window.")
			local lines = #w.lines
			helpers.assert_eq({ Panel.show(APP, 1, 2) }, { false, Panel.GAVE_UP })
			helpers.assert_eq(#w.lines, lines)
			helpers.assert_eq(#w.children, 2)
		end)
	end)

	helpers.it("a run of the stable duration clears the count", function()
		with_panel(function(Panel, w)
			helpers.assert_eq(Panel.gave_up(), false)
			for i = 1, 4 do
				helpers.assert_eq(Panel.show(APP, 1, 2), true)
				w.now_ms = w.now_ms + 1000
				w.children[i].done(1, "", "")
			end
			helpers.assert_eq(Panel.gave_up(), false)
		end)
	end)

	helpers.it("reports an unavailable launcher and may try again at once", function()
		with_panel(function(Panel, w)
			w.launcher = nil
			for _ = 1, 3 do
				helpers.assert_eq({ Panel.show(APP, 1, 2) }, { false, "launcher unavailable: not packaged" })
			end
			helpers.assert_eq(w.lines[1], line("error",
				"The drag icon of " .. APP .. " cannot start: launcher unavailable: not packaged."))
			helpers.assert_eq(#w.children, 0)
		end)
	end)
end

--- Registers the cases of "ownership, exits and bounds" (part 3 of 3).
local function cases_ownership_exits_and_bounds_3()
	helpers.it("owns no process that did not start and may try again at once", function()
		with_panel(function(Panel, w)
			w.start_result = "pending"
			for _ = 1, 3 do
				helpers.assert_eq({ Panel.show(APP, 1, 2) }, { false, "the icon process could not start" })
			end
			helpers.assert_eq(#w.children, 3)
			helpers.assert_eq(Panel.is_shown(), false)
			helpers.assert_eq(w.lines[2], line("error", "The drag icon of " .. APP .. " could not start."))
		end)
	end)

	helpers.it("a reset hides the icon, forgets the exits and disowns the old generation", function()
		with_panel(function(Panel, w)
			Panel.show(APP, 1, 2)
			w.children[1].done(1, "", "x")
			w.now_ms = w.now_ms + 100
			Panel.show(APP, 1, 2)
			Panel.reset()
			helpers.assert_eq(w.children[2].terminated, 1)
			helpers.assert_eq(Panel.gave_up(), false)
			helpers.assert_eq(Panel.show(APP, 1, 2), true)
			w.children[3].done(1, "", "x")
			helpers.assert_eq(Panel.gave_up(), false, "one early exit since the reset")
			w.now_ms = w.now_ms + 100
			helpers.assert_eq(Panel.show(APP, 1, 2), true)
		end)
	end)

	helpers.it("an exit from before a reset is not counted by the new breaker", function()
		with_panel(function(Panel, w)
			Panel.show(APP, 1, 2)
			local old = w.children[1]
			Panel.reset()
			Panel.show(OTHER, 1, 2)
			old.done(1, "", "")
			w.children[2].done(1, "", "x")
			helpers.assert_eq({ Panel.show(OTHER, 1, 2) }, { false, Panel.WAITING })
		end)
	end)
end

helpers.describe("drag panel: ownership, exits and bounds", function()
	cases_ownership_exits_and_bounds_1()
	cases_ownership_exits_and_bounds_2()
	cases_ownership_exits_and_bounds_3()
end)
