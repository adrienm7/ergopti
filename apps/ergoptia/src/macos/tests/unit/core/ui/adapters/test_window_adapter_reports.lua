--- tests/unit/core/ui/adapters/test_window_adapter_reports.lua

--- ==============================================================================
--- MODULE: Window Adapter Lookups And Reports
--- DESCRIPTION:
--- Proves how a native window number leads to this process's own window, and the
--- exact error each window adapter raises or logs, at the line that called it.
---
--- WHY:
--- These adapters stand between the interface and calls that fail on a user's Mac
--- only. An error that names no call, or the wrong line, hides which one did.
--- ==============================================================================

local helpers = require("tests.helpers")

local THIS_FILE = "test_window_adapter_reports.lua:"
local OWN_WINDOW = "core.ui.adapters.own_window"
local FILE_PANEL = "core.ui.adapters.file_panel"
local FIRST_PAINT = "core.ui.adapters.first_paint"
local MODULES = {
	OWN_WINDOW, FILE_PANEL, FIRST_PAINT, "core.ui.adapters.webview_channel", "core.ui.adapters.modal_javascript",
	"core.logger.engine.logger", "core.timing.engine.timings", "core.timing.engine.deferred_work",
	"core.ui._generated.window_titles", "platform.focus.running_application",
}

--- Runs a scenario with recording ports.
local function with_ports(body)
	helpers.with_stub_scope(MODULES, function()
		local f = { warnings = {}, labels = {}, windows = {} }
		local logger = helpers.make_logger_stub()
		logger.warn = function(tag, message, ...) f.warnings[#f.warnings + 1] = { tag, string.format(message, ...) } end
		logger.run_modal = function(call, script) return call(script) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = { sec = function() return 1 end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(_, fn, label)
			f.labels[#f.labels + 1] = label
			f.next = fn
			return not f.refuse
		end }
		package.loaded["core.ui._generated.window_titles"] = { compose = function(title) return title end }
		package.loaded["platform.focus.running_application"] = { current = function() return f.app end }
		f.app = { allWindows = function() return f.windows end }
		_G.hs = {
			host = { interfaceStyle = function() return "Dark" end },
			osascript = { applescript = function(script) f.script = script; return false end },
			window = { windowForID = function() return "native" end },
			console = { hswindow = function() return hs.window.windowForID(f.console_number) end },
		}
		body(f)
	end)
end

--- A webview whose native call asks for a window number.
local function view(number) return { hswindow = function() return hs.window.windowForID(number) end } end

local function window(id) return { id = function() return id end } end

--- The error of a call.
local function refusal(call)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false)
	return err
end

helpers.describe("own_window: a window by its number", function()
	helpers.it("finds the one of this process that carries it, for a page and for the console", function()
		with_ports(function(f)
			local own = require(OWN_WINDOW)
			f.windows = { window(3), window(1), window(0) }
			helpers.assert_true(rawequal(own.for_webview(view(1)), f.windows[2]))
			helpers.assert_true(rawequal(own.for_webview(view(3)), f.windows[1]))
			helpers.assert_nil(own.for_webview(view(4)))
			helpers.assert_nil(own.for_webview(view(0)), "0 is no window number")
			f.console_number = 1
			helpers.assert_true(rawequal(own.console(), f.windows[2]))
			hs.window.focusedWindow = function() return window(1) end
			helpers.assert_eq({ own.is_webview_focused(view(1)), own.is_webview_focused(view(3)) }, { true, false })
		end)
	end)

	helpers.it("raises plain errors that name the module", function()
		with_ports(function(f)
			local own = require(OWN_WINDOW)
			f.app = nil
			local unavailable = "own_window: the running Hammerspoon process is unavailable"
			helpers.assert_eq(refusal(function() own.for_webview(view(1)) end), unavailable)
			helpers.assert_eq(refusal(own.focused_window_id), unavailable)
			helpers.assert_eq(refusal(function() own.for_webview(view("7")) end),
				"own_window: hswindow() passed a non-numeric window number")
			helpers.assert_eq(refusal(function()
				own.for_webview({ hswindow = function() return own.for_webview(view(1)) end })
			end), "own_window: re-entrant window number read")
			helpers.assert_eq(refusal(function() own.for_webview({ hswindow = function() error("closed", 0) end }) end), "closed")
		end)
	end)
end)

helpers.describe("file panels: a panel that fails", function()
	helpers.it("names the panel, at the line that asked for it", function()
		with_ports(function()
			local panel = require(FILE_PANEL)
			for name, call in pairs({
				choose_file = function() local path = panel.choose_file("t", "png"); return path end,
				choose_folder = function() local path = panel.choose_folder("t"); return path end,
				choose_files = function() local paths = panel.choose_files("t"); return paths end,
				save_file = function() local path = panel.save_file("t", "n"); return path end,
			}) do
				local err = refusal(call)
				helpers.assert_contains(err, THIS_FILE)
				helpers.assert_eq(err:match(": (.*)$"), "file_panel." .. name .. ": the native panel failed")
			end
			helpers.assert_contains(refusal(function() panel.choose_file("t", "exe") end), "file_panel.choose_file: unknown kind")
		end)
	end)

	helpers.it("opens at the root of the disk when the session names no home", function()
		with_ports(function(f)
			local getenv = os.getenv
			os.getenv = function(name) if name == "HOME" then return nil end; return getenv(name) end
			local ok, panel = pcall(require, FILE_PANEL)
			os.getenv = getenv
			helpers.assert_eq(ok, true)
			pcall(panel.choose_folder, "t")
			helpers.assert_contains(f.script, 'fileURLWithPath:"/")')
		end)
	end)
end)

helpers.describe("window adapters: their reports", function()
	helpers.it("names the owner of each first-paint wait, and why there was none", function()
		with_ports(function(f)
			local page = { alpha = function() end, loading = function() return true end }
			local paint = require(FIRST_PAINT)
			helpers.assert_eq(paint.hold(page), true)
			f.next()
			helpers.assert_eq({ f.labels, f.warnings }, { { "webview first paint", "webview first paint" }, {} })
			f.refuse = true
			helpers.assert_eq(paint.hold(page), false)
			helpers.assert_eq({ #f.warnings, f.warnings[1][1] }, { 1, FIRST_PAINT })
			helpers.assert_contains(f.warnings[1][2], "the wait was refused")
		end)
	end)

	helpers.it("says what a bridge and a modal script need", function()
		with_ports(function()
			helpers.assert_contains(refusal(function() require("core.ui.adapters.webview_channel").new("") end),
				"webview channel: a bridge name is required")
			helpers.assert_contains(refusal(function() require("core.ui.adapters.modal_javascript").run("") end),
				"modal_javascript.run: the script must be a non-empty string")
		end)
	end)
end)

return true
