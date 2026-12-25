--- tests/unit/platform/input/devices/test_access_tray.lua

--- ==============================================================================
--- MODULE: The Tray Of A Refused Keyboard
--- DESCRIPTION:
--- A desktop launch without keyboard access keeps an icon whose menu says what is
--- wrong. The cases click each row over the real default actions and check what
--- the desktop is asked to open, and what is written when something refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.input_devices_fixture")

local TEXTS = { label = "Keyboard", title = "No access", body = "Run the setup" }
local OPENER = "apps.adapters.desktop_opener"
local BOOT_READY = "updater.engine.boot_ready"

--- A tray that hands its menu to the case; showing the window answers `shown`.
local function fake_tray(shown)
	local tray = { windows = {}, pumps = 0, destroyed = 0 }
	function tray.start() return true end
	function tray.setFallbackMenu(title, quit_label, on_quit, groups)
		tray.title, tray.quit_label, tray.quit, tray.groups = title, quit_label, on_quit, groups
	end
	function tray.showStatusWindow(title, text)
		tray.windows[#tray.windows + 1] = { title, text }
		return shown
	end
	function tray.pump() tray.pumps = tray.pumps + 1 end
	function tray.destroy() tray.destroyed = tray.destroyed + 1 end
	return tray
end

--- Holds the tray until `click(tray)` was run and Quit was clicked.
--- @param options table { doubles, i18n, actions, shown, click }
--- @return table tray, table lines The log lines written.
local function hold(options)
	local tray, quits, clicked = fake_tray(options.shown ~= false), {}, false
	local doubles = options.doubles or {}
	doubles[BOOT_READY] = doubles[BOOT_READY]
		or { report_quit = function(reason) quits[#quits + 1] = reason; return true end }
	local lines
	Fixture.with_modules(doubles, function()
		local Access = helpers.fresh_module("platform.input.access")
		lines = Fixture.log_lines(function()
			Access.hold_tray({ tray = tray, i18n = options.i18n, actions = options.actions, sleep_ms = function(pause)
				tray.pause = pause
				if options.click and not clicked then
					clicked = true
					options.click(tray)
				else
					tray.quit()
				end
			end }, TEXTS)
		end)
	end)
	tray.quits = quits
	return tray, lines
end

--- Actions that do nothing.
local function idle_actions()
	local nothing = function() end
	return { open_logs = nothing, report_bug = nothing, run_once = nothing }
end

--- The lines of one level.
local function of_level(lines, level)
	local found = {}
	for _, line in ipairs(lines) do
		if line.level == level then found[#found + 1] = line.text end
	end
	return found
end

helpers.describe("access tray: the menu", function()
	helpers.it("names the failure, its details, the logs and the report", function()
		local actions = idle_actions()
		local tray = hold({ actions = actions, i18n = { get = function(key) return "🔧 " .. key end } })
		helpers.assert_eq(tray.title, "Keyboard")
		helpers.assert_eq(tray.quit_label, "menu.global.quit", "the emoji of the full menu is dropped")
		helpers.assert_eq(#tray.groups, 2)
		helpers.assert_eq(#tray.groups[1], 1)
		helpers.assert_eq(tray.groups[1][1].label, "No access")
		helpers.assert_eq(tray.groups[2], {
			{ label = "🔧 menu.debug.open_logs", fn = actions.open_logs },
			{ label = "🔧 menu.debug.report_bug", fn = actions.report_bug },
		})
	end)

	helpers.it("drops only the emoji of a Quit of several words", function()
		local tray = hold({ actions = idle_actions(), i18n = { get = function() return "🚪  Quit the app" end } })
		helpers.assert_eq(tray.quit_label, "Quit the app")
	end)

	helpers.it("shows the keys when the catalogue is absent or fails", function()
		local catalogues = { { get = function() error("lost") end }, { get = function() return nil end },
			{ get = function() return 4 end }, false }
		for _, i18n in ipairs(catalogues) do
			local tray = hold({ actions = idle_actions(), i18n = i18n or nil })
			helpers.assert_eq(tray.quit_label, "menu.global.quit")
			helpers.assert_eq(tray.groups[2][1].label, "menu.debug.open_logs")
			helpers.assert_eq(tray.groups[2][2].label, "menu.debug.report_bug")
		end
	end)
end)

helpers.describe("access tray: its life", function()
	helpers.it("shows the window at once, serves the menu, and leaves at Quit", function()
		local drains, actions = 0, idle_actions()
		actions.run_once = function() drains = drains + 1 end
		local tray, lines = hold({ actions = actions, click = function() end })
		helpers.assert_eq(#tray.windows, 1)
		helpers.assert_contains(tray.windows[1][2], "No access\n\nRun the setup")
		helpers.assert_eq({ tray.pumps, drains, tray.destroyed }, { 2, 2, 1 })
		helpers.assert_true(tray.pause > 0 and tray.pause <= 100, "the menu answers within a tenth of a second")
		helpers.assert_eq(#tray.quits, 1, "an update watcher hears of the Quit once")
		helpers.assert_true(#tray.quits[1] > 0, "and why")
		helpers.assert_eq({ #of_level(lines, "start"), #of_level(lines, "success"), #lines }, { 1, 1, 2 })
	end)

	helpers.it("shows the window again from its row", function()
		local tray = hold({ actions = idle_actions(), click = function(t) t.groups[1][1].fn() end })
		helpers.assert_eq(#tray.windows, 2)
		helpers.assert_eq(tray.windows[2], tray.windows[1])
	end)

	helpers.it("says when the window could not be shown, and stays", function()
		local tray, lines = hold({ actions = idle_actions(), shown = false })
		helpers.assert_eq(#of_level(lines, "error"), 1)
		helpers.assert_eq(tray.destroyed, 1)
	end)

	helpers.it("leaves even when the update watcher cannot be told", function()
		local tray, lines = hold({ actions = idle_actions(),
			doubles = { [BOOT_READY] = { report_quit = function() error("read-only folder") end } } })
		helpers.assert_eq(#of_level(lines, "error"), 1)
		helpers.assert_eq(tray.destroyed, 1)
	end)

	helpers.it("waits on the daemon's own clock when it is given none", function()
		local tray, pauses = fake_tray(true), {}
		Fixture.with_modules({
			[BOOT_READY] = { report_quit = function() return true end },
			["core.events.loop"] = { sleep_ms = function(pause) pauses[#pauses + 1] = pause; tray.quit() end },
		}, function()
			helpers.fresh_module("platform.input.access").hold_tray({ tray = tray, actions = idle_actions() }, TEXTS)
		end)
		helpers.assert_eq(#pauses, 1)
		helpers.assert_true(pauses[1] > 0)
	end)
end)

helpers.describe("access tray: what its rows open", function()
	--- Clicks one row over the default actions with a controlled desktop.
	--- @param row integer Row of the second group.
	--- @param answer function(target, on_done) The desktop opener's answer.
	--- @param more table|nil Further module doubles.
	local function click(row, answer, more)
		local targets, runs = {}, {}
		local doubles = more or {}
		doubles[OPENER] = { open = function(target, on_done)
			targets[#targets + 1] = target
			return answer(target, on_done)
		end }
		if doubles.luv == nil then doubles.luv = { run = function(mode) runs[#runs + 1] = mode end } end
		local tray, lines = hold({ doubles = doubles, click = function(t) t.groups[2][row].fn() end })
		return targets, of_level(lines, "error"), runs, tray
	end

	local function opened(_, on_done) on_done({ ok = true, code = 0 }); return {} end

	helpers.it("opens the logs folder, and lets the desktop helpers progress", function()
		local logs = { ["settings.engine.paths"] = { get_logs_dir = function() return "/home/u/logs" end } }
		local targets, errors, runs, tray = click(1, opened, logs)
		helpers.assert_eq(targets, { "/home/u/logs" })
		helpers.assert_eq(errors, {})
		helpers.assert_eq(runs, { "nowait", "nowait" }, "once beside each serving of the menu, never waiting")
		helpers.assert_eq(tray.pumps, 2)
	end)

	helpers.it("opens the bug form of the repository", function()
		local asked
		local targets, errors = click(2, opened, {
			["diagnostics.ui.healthcheck.bridge"] = { config = function()
				return { templates = "templates", repository = "repository" }
			end },
			["diagnostics.engine.reports.issue_link"] = { build_url = function(...)
				asked = { ... }
				return "https://example.invalid/new"
			end },
		})
		helpers.assert_eq(asked, { "templates", "repository", "bug", {} })
		helpers.assert_eq(targets, { "https://example.invalid/new" })
		helpers.assert_eq(errors, {})
	end)

	helpers.it("writes why the desktop did not open it", function()
		local failures = {
			{ function() return nil, "admission closed" end, "admission closed" },
			{ function(_, on_done) on_done({ ok = false, error = "no helper", code = 3 }); return {} end, "no helper" },
			{ function(_, on_done) on_done({ ok = false, code = 3 }); return {} end, "3" },
		}
		for _, failure in ipairs(failures) do
			local _, errors = click(1, failure[1],
				{ ["settings.engine.paths"] = { get_logs_dir = function() return "/home/u/logs" end } })
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "/home/u/logs", "the line names what was asked")
			helpers.assert_contains(errors[1], failure[2], "and the reason")
		end
	end)

	helpers.it("stays without the native loop its helpers need", function()
		for _, luv in ipairs({ false, true }) do
			local targets, errors, _, tray = click(1, opened, { luv = luv,
				["settings.engine.paths"] = { get_logs_dir = function() return "/home/u/logs" end } })
			helpers.assert_eq(#targets, 1)
			helpers.assert_eq(errors, {})
			helpers.assert_eq(tray.destroyed, 1)
		end
	end)
end)
