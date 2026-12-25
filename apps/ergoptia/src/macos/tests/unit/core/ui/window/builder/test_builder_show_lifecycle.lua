--- tests/unit/core/ui/window/builder/test_builder_show_lifecycle.lua

--- ==============================================================================
--- MODULE: Webview Factory Lifecycle
--- DESCRIPTION:
--- One window from its request to its first page, as the ordered list of native
--- calls. Every step is then made to raise, and every step is made the last one
--- before the caller retires, because a window left half built is either invisible
--- and alive or visible and owned by nobody. A deletion that the native side
--- refuses must hold back the next window until it is settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Factory = require("tests.support.core.ui.webview_factory_fixture")

local with_factory, options, first, assert_free = Factory.with_factory, Factory.options, Factory.first, Factory.assert_free
local BUILT, FRAME = Factory.BUILT, Factory.FRAME





-- ===========================
-- ===========================
-- ======= 1/ Requests =======
-- ===========================
-- ===========================

helpers.describe("webview factory requests", function()
	helpers.it("builds a window in one order, times it and tracks it", function()
		with_factory(function(Builder, record)
			record.on = function(event) if event == "show" then record.now = 1250.4 end end
			local view = Builder.show_webview(options())
			helpers.assert_true(rawequal(view, record.views[1]))
			helpers.assert_true(rawequal(record.tracked, view), "the opened window follows the reading choices")
			helpers.assert_eq(record.events, BUILT)
			helpers.assert_eq(record.news, { { n = 2, FRAME, { developerExtrasEnabled = false } } })
			helpers.assert_eq(record.logs, { "debug: Creating webview window 'Page'…",
				"info: Webview 'Page' opened in 250 ms." })
			assert_free(Builder, record)
		end)
	end)

	helpers.it("passes a bridge, a mask, gestures and the assets of a folder", function()
		with_factory(function(Builder, record)
			local bridge = {}
			Builder.build_injected_html = function(...)
				helpers.assert_eq(table.pack(...), { n = 1, "/App/" })
				return "<built>"
			end
			local opts = options({ usercontent = bridge, style_masks = 5, allow_gestures = true, assets_dir = "/App/",
				allow_new_windows = false, on_close = function() end })
			for _, html in ipairs({ "", 5, false }) do
				record.events, opts.html_string = {}, html
				helpers.assert_eq(Builder.show_webview(opts) ~= nil, true)
				helpers.assert_eq({ record.events[5], record.events[10], record.events[11], record.events[13] },
					{ "windowStyle 5", "allowGestures true", "windowCallback", "html <built>" })
			end
			helpers.assert_eq(record.news[1].n, 3)
			helpers.assert_true(rawequal(record.news[1][3], bridge))
			helpers.assert_eq({ record.news[1][1], record.news[1][2] }, { FRAME, { developerExtrasEnabled = false } })
			record.events, opts.html_string, opts.allow_gestures = {}, "<own>", 1
			Builder.show_webview(opts)
			helpers.assert_eq({ record.events[10], record.events[13] }, { "allowGestures false", "html <own>" })
			record.events, opts.html_string, opts.assets_dir = {}, nil, nil
			Builder.show_webview(opts)
			helpers.assert_eq({ record.events[12], record.events[13] }, { "navigationCallback", "show" }, "no page to load")
		end)
	end)
end)

helpers.describe("webview factory request details", function()
	helpers.it("names an untitled window in the log", function()
		for _, title in ipairs({ "", false, 5 }) do
			with_factory(function(Builder, record)
				Builder.window_title = function() return "composed" end
				Builder.show_webview(options({ title = title }))
				helpers.assert_eq(record.logs[1], "debug: Creating webview window 'untitled'…")
				helpers.assert_eq(record.events[4], "windowTitle composed")
			end)
		end
	end)

	helpers.it("refuses, before any native call, what no window may have", function()
		local chrome = "error: WebView factory refused chrome '%s': only the permission dialog floats, unfocused."
		local children = "error: WebView factory refused native child windows: each window requires its own lifecycle owner."
		local cases = {
			{ options({ allow_new_windows = true }), children }, { options({ allow_new_windows = 0 }), children },
			{ options({ level = 0 }), "error: WebView factory refused a window level: windows are focused, never kept on top." },
			{ options({ level = false }), "error: WebView factory refused a window level: windows are focused, never kept on top." },
			{ options({ allow_text_entry = true }),
				"error: WebView factory refused allow_text_entry: every window must become key when clicked." },
			{ options({ allow_text_entry = false }),
				"error: WebView factory refused allow_text_entry: every window must become key when clicked." },
			{ options({ chrome = "palette" }), chrome:format("palette") },
			{ options({ chrome = "permission_dialog", focus = true }), chrome:format("permission_dialog") },
		}
		with_factory(function(Builder, record)
			for index, case in ipairs(cases) do
				helpers.assert_eq(Builder.show_webview(case[1]), nil)
				helpers.assert_eq({ record.logs, record.events }, { { case[2] }, {} }, "case " .. index)
				record.logs = {}
			end
			helpers.assert_eq(Builder.show_webview("page"), nil)
			local native = _G.hs.webview.new
			_G.hs.webview.new = nil
			helpers.assert_eq(Builder.show_webview(options()), nil)
			_G.hs.webview.new = native
			record.ready = false
			helpers.assert_eq(Builder.show_webview(options()), nil, "a closed window is still to be deleted")
			record.ready = true
			helpers.assert_eq({ record.logs, record.events }, { {}, {} })
			helpers.assert_eq(Builder.show_webview(options({ chrome = "permission_dialog" })) ~= nil, true)
			helpers.assert_eq(record.events[7], "level 3")
		end)
	end)
end)

helpers.describe("webview factory focus", function()
	helpers.it("focuses a window unless told not to, through the caller's own scheduler", function()
		with_factory(function(Builder, record)
			local scheduled
			local view = Builder.show_webview(options({ focus = 0, schedule_after = function(seconds, work, label)
				scheduled = { seconds, label }
				helpers.assert_type(work, "function")
				return true
			end }))
			helpers.assert_eq(view ~= nil, true)
			helpers.assert_eq(record.events, first(BUILT, 13, "lookup", "track"))
			helpers.assert_eq({ scheduled, #record.deferred }, { { 0.05, "webview focus retry" }, 0 })
		end)
	end)

	helpers.it("returns a window whose focus failed, unless its caller owns it strictly", function()
		for _, strict in ipairs({ false, true }) do
			with_factory(function(Builder, record)
				record.on = function(event) if event == "lookup" then error("no window", 0) end end
				local view = Builder.show_webview(options({ focus = true,
					is_current = strict and function() return true end or nil }))
				helpers.assert_eq(view ~= nil, not strict)
				helpers.assert_eq(record.events, first(BUILT, 13, "lookup", strict and "delete" or "track"))
			end)
		end
	end)

	helpers.it("ends the focus attempts of a window whose caller retired", function()
		with_factory(function(Builder, record)
			local current = true
			record.on = function(event) if event == "lookup" then current = false end end
			helpers.assert_eq(Builder.show_webview(options({ focus = true, is_current = function() return current end })), nil)
			helpers.assert_eq(record.events, first(BUILT, 13, "lookup", "delete"))
			helpers.assert_eq(#record.deferred, 0)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Failures =======
-- ===========================
-- ===========================

helpers.describe("webview factory failures", function()
	helpers.it("reports a window the native side did not create", function()
		with_factory(function(Builder, record)
			record.new = function() return nil end
			helpers.assert_eq(Builder.show_webview(options()), nil)
			helpers.assert_eq({ record.events, record.logs[2] },
				{ { "new" }, "error: Failed to instantiate webview object." })
			assert_free(Builder, record)
		end)
	end)

	helpers.it("deletes a window whose native child or close policy is not acknowledged", function()
		local child = "error: Required webview child-window policy failed: "
		local cases = {
			{ { policy = false }, "allowNewWindows false", child, "native child-window policy was not acknowledged" },
			{ { children = true }, "allowNewWindows", child, "native child windows remain enabled" },
			{ { on = function(event) if event == "disarm" then error("native", 0) end end }, "disarm",
				"error: Required webview close policy failed: native" },
		}
		for _, case in ipairs(cases) do
			with_factory(function(Builder, record)
				for key, value in pairs(case[1]) do record[key] = value end
				local created = 0
				helpers.assert_eq(Builder.show_webview(options({ delete_on_close = true,
					on_webview_created = function() created = created + 1; return true end })), nil)
				helpers.assert_eq({ record.events[#record.events - 1], record.events[#record.events] }, { case[2], "delete" })
				helpers.assert_eq(record.logs[2]:sub(1, #case[3]), case[3])
				if case[4] then helpers.assert_eq(record.logs[2]:match("([^:]+)$"), " " .. case[4]) end
				helpers.assert_eq({ created, #record.logs }, { 0, 2 }, "the caller never saw it")
				assert_free(Builder, record)
			end)
		end
	end)

	helpers.it("tolerates a refused decoration for a plain caller, never for a strict one", function()
		for index = 4, 11 do
			for _, strict in ipairs({ false, true }) do
				with_factory(function(Builder, record)
					record.on = function(event) if event == BUILT[index] then error("native", 0) end end
					local view = Builder.show_webview(options({ is_current = strict and function() return true end or nil }))
					helpers.assert_eq(view ~= nil, not strict, BUILT[index])
					helpers.assert_eq(record.events, strict and first(BUILT, index, "delete") or BUILT)
					assert_free(Builder, record)
				end)
			end
		end
	end)

	helpers.it("deletes a window that cannot load its page, be shown or bind its own deletion", function()
		local cases = {
			{ "html <p>", {}, "HTML load" }, { "show", {}, "show" },
			{ "html <built>", { html_string = false, assets_dir = "/App/" }, "HTML load" },
			{ "bind close", { delete_on_close = true }, "automatic close cleanup" },
		}
		for _, case in ipairs(cases) do
			with_factory(function(Builder, record)
				Builder.build_injected_html = function() return "<built>" end
				record.on = function(event) if event == case[1] then error("native", 0) end end
				helpers.assert_eq(Builder.show_webview(options(case[2])), nil)
				helpers.assert_eq({ record.events[#record.events - 1], record.events[#record.events] }, { case[1], "delete" })
				helpers.assert_eq({ record.logs[2], #record.logs },
					{ "error: Required webview " .. case[3] .. " failed: native", 2 })
				assert_free(Builder, record)
			end)
		end
	end)
end)

helpers.describe("webview factory calls of a retired caller", function()
	helpers.it("stops at the native call during which the caller retired, and deletes the window", function()
		local strict = first(BUILT, 3, "disarm", table.unpack(BUILT, 4, 10))
		strict[#strict + 1] = "bind close"
		for index = 11, 13 do strict[#strict + 1] = BUILT[index] end
		local lost = { ["html <p>"] = "HTML load", ["show"] = "show", ["bind close"] = "automatic close cleanup" }
		for index = 1, #strict do
			for _, answer in ipairs({ "false", "raise", "truthy" }) do
				with_factory(function(Builder, record)
					local current = true
					record.on = function(event) if event == strict[index] then current = false end end
					helpers.assert_eq(Builder.show_webview(options({ delete_on_close = true, is_current = function()
						if current then return true end
						if answer == "raise" then error("retired", 0) end
						return answer == "truthy" and 1 or false
					end })), nil)
					-- The first calls precede the caller's first say.
					helpers.assert_eq(record.events, first(strict, math.max(index, 4), "delete"))
					local label = lost[strict[index]]
					helpers.assert_eq(record.logs[2],
						label and "error: Required webview " .. label .. " lost its lifecycle owner." or nil)
					assert_free(Builder, record)
				end)
			end
		end
	end)

	helpers.it("makes no native call but the deletion once its caller answered that it retired", function()
		-- The caller is asked again and again: whichever answer is the first no, it is obeyed.
		local retired_at, opened = 0, false
		while not opened do
			retired_at = retired_at + 1
			assert(retired_at < 100, "the window never opens")
			with_factory(function(Builder, record)
				local asked, events_then = 0, nil
				opened = Builder.show_webview(options({ is_current = function()
					asked = asked + 1
					if asked < retired_at then return true end
					events_then = events_then or { table.unpack(record.events) }
					return false
				end })) ~= nil
				if not opened then
					helpers.assert_eq(record.events, first(events_then, #events_then, "delete"), "answer " .. retired_at)
				end
			end)
		end
		helpers.assert_eq(retired_at > #BUILT, true, "it is asked at least once per native call")
	end)

	helpers.it("does not load a page whose caller retired while it was assembled", function()
		with_factory(function(Builder, record)
			local current = true
			Builder.build_injected_html = function() current = false; return "<built>" end
			helpers.assert_eq(Builder.show_webview(options({ html_string = "", assets_dir = "/App/",
				is_current = function() return current end })), nil)
			helpers.assert_eq(record.events, first(BUILT, 11, "delete"))
		end)
	end)
end)


return true
