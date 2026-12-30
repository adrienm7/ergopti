--- tests/unit/core/ui/adapters/test_own_window_edges.lua

--- ==============================================================================
--- MODULE: Own Window Lookup Edges
--- DESCRIPTION:
--- The branches beside the webview lookup: a double answering without a window
--- number, the window number alone, the console's title, focus, and the focused
--- window read only while this process is in front.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.own_window", "platform.focus.running_application" }

local function with_window(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { listed = {} }
		f.app = {
			pid = function() return 10 end,
			allWindows = function() return f.listed end,
			focusedWindow = function() return f.own_focused end,
		}
		package.loaded["platform.focus.running_application"] = { current = function() return f.app end }
		local previous = rawget(_G, "hs")
		_G.hs = {
			window = { windowForID = function() return "native" end, focusedWindow = function() return f.focused end },
			application = { frontmostApplication = function() return f.front end },
			console = {
				hswindow = function() return f.console_answer() end,
				titleVisibility = function(value) f.title = value end,
			},
		}
		local ok, err = xpcall(function()
			f.own = require("core.ui.adapters.own_window")
			f.view = function(number)
				return { hswindow = function() return hs.window.windowForID(number) end }
			end
			f.plain = function(value) return { hswindow = function() return value end } end
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

local function window(id) return { id = function() return id end } end

helpers.describe("own_window edges", function()
	helpers.it("reads the window number only when positive", function()
		with_window(function(f)
			helpers.assert_eq(f.own.webview_window_number(f.view(1)), 1)
			helpers.assert_nil(f.own.webview_window_number(f.view(0)))
			helpers.assert_nil(f.own.webview_window_number(f.view(-2)))
			helpers.assert_nil(f.own.webview_window_number(f.plain(window(3))))
		end)
	end)

	helpers.it("returns a direct answer as it is", function()
		with_window(function(f)
			local direct = window(3)
			helpers.assert_true(rawequal(f.own.for_webview(f.plain(direct)), direct))
			f.console_answer = function() return direct end
			helpers.assert_true(rawequal(f.own.console(), direct))
		end)
	end)

	helpers.it("works without a window module to intercept", function()
		with_window(function(f)
			local direct = window(3)
			for _, native in ipairs({ { window = "none" }, {} }) do
				hs = native
				helpers.assert_true(rawequal(f.own.for_webview(f.plain(direct)), direct))
			end
		end)
	end)

	helpers.it("raises for a non-numeric window number and for re-entry", function()
		with_window(function(f)
			local ok, err = pcall(f.own.for_webview, f.view("7"))
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "non-numeric window number")
			local nested = { hswindow = function() return f.own.for_webview(f.view(1)) end }
			ok, err = pcall(f.own.for_webview, nested)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "re-entrant")
			helpers.assert_eq(hs.window.windowForID(), "native", "the native function is back")
			helpers.assert_nil(f.own.for_webview(f.view(1)), "a later read is admitted")
		end)
	end)

	helpers.it("lists nothing when the app answers no window list", function()
		with_window(function(f)
			f.listed = nil
			helpers.assert_nil(f.own.for_webview(f.view(4)))
		end)
	end)
end)

helpers.describe("own_window: title and focus", function()
	helpers.it("hides the console title", function()
		with_window(function(f)
			f.own.hide_console_title()
			helpers.assert_eq(f.title, "hidden")
		end)
	end)

	helpers.it("compares a direct window's id with the focused one", function()
		with_window(function(f)
			f.focused = window(8)
			helpers.assert_eq(f.own.is_webview_focused(f.plain(window(8))), true)
			helpers.assert_eq(f.own.is_webview_focused(f.plain(window(9))), false)
			helpers.assert_eq(f.own.is_webview_focused(f.plain(nil)), false)
			for _, id in ipairs({ 0, -1, "8" }) do
				f.focused = window(id)
				helpers.assert_eq(f.own.is_webview_focused(f.plain(window(id))), false, tostring(id))
			end
			f.focused = nil
			helpers.assert_eq(f.own.is_webview_focused(f.view(8)), false)
		end)
	end)

	helpers.it("tells whether a window it read is the focused one", function()
		with_window(function(f)
			helpers.assert_eq(f.own.is_window_focused(window(8)), false)
			f.focused = window(8)
			helpers.assert_eq(f.own.is_window_focused(window(8)), true)
			helpers.assert_eq(f.own.is_window_focused(window(9)), false)
		end)
	end)

	helpers.it("reads its focused window only while this process is in front", function()
		with_window(function(f)
			f.own_focused = window(77)
			helpers.assert_nil(f.own.focused_window_id())
			f.front = { pid = function() return 11 end }
			helpers.assert_nil(f.own.focused_window_id())
			f.front = { pid = function() return 10 end }
			helpers.assert_eq(f.own.focused_window_id(), 77)
			f.own_focused = nil
			helpers.assert_nil(f.own.focused_window_id())
			f.app = nil
			local ok, err = pcall(f.own.focused_window_id)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "unavailable")
		end)
	end)
end)

return true
