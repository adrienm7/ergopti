--- tests/unit/metrics/ui/typing/test_typing_window_opening.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, The Window It Asks For
--- DESCRIPTION:
--- The page, the place and the options of the typing dashboard's window, and the
--- log lines around its opening. A user would otherwise get a blank window, or
--- one that runs off the screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.metrics.typing_scope")
local load_dashboard = require("tests.support.metrics.typing_fixture")
local Probe = require("tests.support.metrics.ui.window_probe")

local scheduler, lines_of, count = Probe.idle_scheduler, Probe.lines_of, Probe.count

--- Keeps the options the window is created with; `answer` replaces the window.
local function record_window(answer)
	local builder = package.loaded["core.ui.ui.builder"]
	local show, asked = builder.show_webview, {}
	builder.show_webview = function(options)
		asked[#asked + 1] = options
		if answer then return answer() end
		return show(options)
	end
	return asked
end

helpers.describe("typing dashboard: its window", function()
	Scope.it("opens inset from the screen's own corner and is destroyed when the user closes it", function()
		local dashboard = load_dashboard(scheduler())
		_G.hs.screen.mainScreen = function()
			return { frame = function() return { x = 1400, y = 25, w = 1200, h = 800 } end }
		end
		local asked = record_window()
		helpers.assert_eq(dashboard.show(), true)
		helpers.assert_eq(asked[1].frame, { x = 1450, y = 75, w = 1100, h = 700 })
		helpers.assert_eq(asked[1].style_masks, 15, "titled, closable, minimizable and resizable")
		helpers.assert_eq(asked[1].delete_on_close, true)
		helpers.assert_eq(asked[1].title, package.loaded["core.i18n.engine.i18n"].get("metrics_apps.title"))
	end)

	Scope.it("logs an opening from its start to its success", function()
		local dashboard = load_dashboard(scheduler())
		local started, succeeded = lines_of("start"), lines_of("success")
		helpers.assert_eq(dashboard.show(), true)
		helpers.assert_eq(started, { "Opening typing metrics dashboard…" })
		helpers.assert_eq(succeeded, { "Typing metrics dashboard window opened." })
	end)

	Scope.it("says so when macOS creates no window", function()
		local dashboard = load_dashboard(scheduler())
		record_window(function() return nil end)
		local errors = lines_of("error")
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq(errors, { "Typing metrics dashboard webview creation failed." })
	end)
end)

helpers.describe("typing dashboard: where its page comes from", function()
	Scope.it("opens the typing page of the shared folder", function()
		local dashboard = load_dashboard(scheduler().port)
		local builder = package.loaded["core.ui.ui.builder"]
		local show, folder = builder.show_webview, nil
		builder.show_webview = function(options)
			folder = options.assets_dir
			return show(options)
		end
		local said = lines_of("debug")
		helpers.assert_eq(dashboard.show(), true)
		local page = io.open(folder .. "index.html", "r")
		helpers.assert_true(page ~= nil, "no page in " .. tostring(folder))
		page:close()
		helpers.assert_eq(folder:match("([^/]+/[^/]+/)$"), "ui/metrics_typing/")
		helpers.assert_eq(count(said, "resolve_ui_assets_dir('metrics_typing'): resolved"), 1)
	end)

	Scope.it("names the folder it could not find", function()
		local dashboard = load_dashboard(scheduler().port)
		package.loaded["hs.fs"].dir = function() return nil end
		local errors = lines_of("error")
		helpers.assert_eq(dashboard.show(), false)
		helpers.assert_eq(errors, { "resolve_ui_assets_dir('metrics_typing'): directory not found after all attempts.",
			"Cannot open dashboard — shared UI assets not found." })
	end)
end)
