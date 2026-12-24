--- tests/unit/core/ui/window/builder/test_builder_window_ownership.lua

--- ==============================================================================
--- MODULE: Webview Factory Ownership and Page Events
--- DESCRIPTION:
--- Who deletes a window that did not open, and what a window that did open tells
--- its caller: its loads, its strings and its close. A deletion that the native
--- side refuses must hold back the next window until it is settled, and a page
--- event of a window whose caller retired must reach nobody. The steps of the
--- opening itself are in test_builder_show_lifecycle.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Factory = require("tests.support.core.ui.webview_factory_fixture")

local with_factory, options, first, assert_free = Factory.with_factory, Factory.options, Factory.first, Factory.assert_free
local BUILT = Factory.BUILT





-- ============================
-- ============================
-- ======= 1/ Ownership =======
-- ============================
-- ============================

helpers.describe("webview factory ownership", function()
	helpers.it("hands the window to its caller before any page, and never deletes it afterwards", function()
		with_factory(function(Builder, record)
			local given
			record.on = function(event) if event == "show" then error("native", 0) end end
			local opts = options({ on_webview_created = function(view)
				given = view
				helpers.assert_eq(record.events, first(BUILT, 3))
				return true
			end })
			helpers.assert_eq(Builder.show_webview(opts), nil)
			helpers.assert_true(rawequal(given, record.views[1]))
			helpers.assert_eq(record.events, first(BUILT, 13), "its caller deletes it")
			assert_free(Builder, record)
		end)
	end)

	helpers.it("lets a caller that owns the window open another one from its own callback", function()
		with_factory(function(Builder, record)
			local nested
			record.on = function(event)
				if event == BUILT[4] then
					record.on = nil
					nested = Builder.show_webview(options({ title = "Second" }))
				end
			end
			helpers.assert_eq(Builder.show_webview(options({ on_webview_created = function() return true end })) ~= nil, true)
			helpers.assert_eq(nested ~= nil, true)
		end)
	end)

	helpers.it("stops without deleting when the caller took the window but declines it", function()
		for _, answer in ipairs({ false, 1 }) do
			with_factory(function(Builder, record)
				helpers.assert_eq(Builder.show_webview(options({ on_webview_created = function() return answer end })), nil)
				helpers.assert_eq(record.events, first(BUILT, 3))
				assert_free(Builder, record)
			end)
		end
	end)

	helpers.it("deletes the window when the caller's callback raises", function()
		with_factory(function(Builder, record)
			helpers.assert_eq(Builder.show_webview(options({ on_webview_created = function() error("caller", 0) end })), nil)
			helpers.assert_eq(record.events, first(BUILT, 3, "delete"))
			assert_free(Builder, record)
		end)
	end)

	helpers.it("refuses a window requested while another is being built", function()
		with_factory(function(Builder, record)
			local nested = "unset"
			record.on = function(event) if event == "shadow true" then nested = Builder.show_webview(options()) end end
			helpers.assert_eq(Builder.show_webview(options()) ~= nil, true)
			helpers.assert_eq({ nested, record.events }, { nil, BUILT })
			helpers.assert_eq(record.logs[2],
				"warn: WebView factory construction re-entry refused; candidate still in progress.")
			assert_free(Builder, record)
		end)
	end)
end)

helpers.describe("webview factory cleanup debts", function()
	helpers.it("keeps a failed window the native side did not delete, and opens none before it did", function()
		local retained = "error: WebView factory cleanup did not commit; exact owner retained: "
		for _, case in ipairs({ { function() return false end, "false." }, { function() error("native", 0) end, "native" } }) do
			with_factory(function(Builder, record)
				record.on = function(event) if event == "show" then error("native", 0) end end
				record.delete = case[1]
				helpers.assert_eq(Builder.show_webview(options()), nil)
				helpers.assert_eq({ record.logs[3], record.logs[4] },
					{ retained .. case[2], "error: WebView factory required mutation rollback remains pending." })
				record.events = {}
				helpers.assert_eq(Builder.show_webview(options()), nil)
				helpers.assert_eq(record.events, { "delete" })
				record.delete, record.on, record.events = nil, nil, {}
				helpers.assert_eq(Builder.show_webview(options()) ~= nil, true)
				helpers.assert_eq(record.events, first({ "delete" }, 1, table.unpack(BUILT)))
				assert_free(Builder, record)
			end)
		end
	end)

	helpers.it("names the step whose failed window is still to be deleted", function()
		local cases = {
			{ "child-window policy", function(record) record.policy = false end },
			{ "close policy", function(record)
				record.on = function(event) if event == "disarm" then error("native", 0) end end
			end },
			{ "ownership callback", function() end },
		}
		for _, case in ipairs(cases) do
			with_factory(function(Builder, record)
				case[2](record)
				record.delete = function() return false end
				helpers.assert_eq(Builder.show_webview(options({ delete_on_close = true,
					on_webview_created = function() error("caller", 0) end })), nil)
				helpers.assert_eq(record.logs[#record.logs],
					"error: WebView factory " .. case[1] .. " rollback remains pending.")
			end)
		end
	end)
end)

helpers.describe("webview factory consumed and undeletable windows", function()
	helpers.it("accepts a deletion that raises or answers false once the window is consumed", function()
		for _, answer in ipairs({ function() return false end, function() error("late", 0) end }) do
			with_factory(function(Builder, record)
				record.on = function(event) if event == "show" then error("native", 0) end end
				record.delete = function(self) setmetatable(self, nil); return answer() end
				Builder.show_webview(options())
				helpers.assert_eq(#record.logs, 2)
				assert_free(Builder, record)
			end)
		end
	end)

	helpers.it("accepts a plain deletion of a window that has no metatable", function()
		with_factory(function(Builder, record)
			record.new = function()
				local view = { delete = function() record.event("delete"); return record.answer end,
					allowNewWindows = function() return nil end }
				record.answer = false
				return view
			end
			Builder.show_webview(options())
			record.answer = nil
			helpers.assert_eq(record.logs[3], "error: WebView factory cleanup did not commit; exact owner retained: false.")
			assert_free({ show_webview = function(opts)
				local view = Builder.show_webview(opts)
				table.remove(record.events, 1)
				return view
			end }, record)
		end)
	end)

	helpers.it("reports a failed window that has no way to be deleted", function()
		with_factory(function(Builder, record)
			record.new = function() return { allowNewWindows = function() return nil end } end
			helpers.assert_eq(Builder.show_webview(options()), nil)
			helpers.assert_eq({ record.logs[3], record.logs[4] },
				{ "error: WebView factory cleanup refused; exact owner has no delete method.",
					"error: WebView factory child-window policy rollback remains pending." })
			helpers.assert_eq(Builder.show_webview(options()), nil)
			helpers.assert_eq(record.events, { "new" })
		end)
	end)

	helpers.it("refuses a window requested from inside a deletion, then opens it", function()
		with_factory(function(Builder, record)
			local nested = "unset"
			record.on = function(event) if event == "show" then error("native", 0) end end
			record.delete = function(self)
				nested = Builder.show_webview(options())
				setmetatable(self, nil)
			end
			helpers.assert_eq(Builder.show_webview(options()), nil)
			helpers.assert_eq({ nested, record.events }, { nil, first(BUILT, 13, "delete") })
			helpers.assert_eq(record.logs[3], "warn: WebView factory cleanup re-entry refused; exact owner retained.")
			assert_free(Builder, record)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Page and Close =======
-- =================================
-- =================================

--- Opens a window at 1000 ms and forgets the log lines of its opening.
local function opened(Builder, record, extra)
	local view = Builder.show_webview(options(extra))
	record.logs, record.events = {}, {}
	return view
end

helpers.describe("webview factory page events", function()
	helpers.it("reports the first load with its duration and appearance", function()
		for _, case in ipairs({ { function() return "Dark" end, "dark" }, { function() return nil end, "light" },
			{ function() error("Dark", 0) end, "unknown" } }) do
			with_factory(function(Builder, record)
				record.style = case[1]
				local view = opened(Builder, record)
				record.now = 1499.6
				helpers.assert_eq(record.navigate("didStartProvisionalNavigation", view), true)
				helpers.assert_eq(record.logs, {})
				helpers.assert_eq(record.navigate("didFinishNavigation", view), true)
				record.navigate("didFinishNavigation", view)
				helpers.assert_eq(record.logs, { "info: Webview 'Page' page loaded in 500 ms.",
					"debug: Webview 'Page' rendered in the " .. case[2] .. " appearance." })
			end)
		end
	end)

	helpers.it("reports a failed load, and answers what the caller's handler does", function()
		with_factory(function(Builder, record)
			local heard, answer = nil, nil
			local view = opened(Builder, record, { on_navigation = function(...) heard = table.pack(...); return answer end })
			for _, action in ipairs({ "didFailNavigation", "didFailProvisionalNavigation" }) do
				helpers.assert_eq(record.navigate(action, view, "id"), nil)
				helpers.assert_eq({ heard.n, heard[1], heard[3] }, { 3, action, "id" })
				helpers.assert_true(rawequal(heard[2], view))
				helpers.assert_eq(table.remove(record.logs), "warn: Webview 'Page' navigation failed (" .. action .. ").")
			end
			answer = false
			helpers.assert_eq(record.navigate("didCommitNavigation", view), false)
			helpers.assert_eq({ #record.logs, #record.deferred }, { 0, 0 })
		end)
	end)
end)

helpers.describe("webview factory page strings", function()
	helpers.it("pushes the strings a moment after each load", function()
		with_factory(function(Builder, record)
			record.style = function() return "Dark" end
			local view = opened(Builder, record)
			record.navigate("didFinishNavigation", view)
			helpers.assert_eq({ record.deferred[1][1], record.deferred[1][3] }, { 0.08, "webview i18n injection" })
			helpers.assert_eq(record.events, {})
			record.logs = {}
			record.deferred[1][2]()
			helpers.assert_eq(record.events, { "script if(window.i18n_apply){window.i18n_apply({é});}" })
			record.navigate("didFinishNavigation", view)
			helpers.assert_eq({ #record.deferred, record.logs }, { 2, {} })
		end)
	end)

	helpers.it("schedules the strings through the caller, and not at all when told so", function()
		with_factory(function(Builder, record)
			record.style = function() return "Dark" end
			local scheduled
			local view = opened(Builder, record, { schedule_after = function(...) scheduled = table.pack(...); return true end })
			record.navigate("didFinishNavigation", view)
			helpers.assert_eq({ scheduled.n, scheduled[1], scheduled[3], #record.deferred },
				{ 3, 0.08, "webview i18n injection", 0 })
			view = opened(Builder, record, { schedule_after = function() error("no timer", 0) end })
			helpers.assert_eq(record.navigate("didFinishNavigation", view), true, "a refused timer stays contained")
			view = opened(Builder, record, { inject_i18n = false })
			record.navigate("didFinishNavigation", view)
			helpers.assert_eq(#record.deferred, 0)
		end)
	end)

	helpers.it("pushes no strings it does not have, and reports those it cannot push", function()
		local locale = "core.i18n.engine.locale"
		local cases = {
			{ function(record) record.catalogue = "none" end },
			{ function() package.loaded[locale], package.preload[locale] = nil, function() error("broken", 0) end end },
			{ function(record) record.encode = function() error("cyclic", 0) end end,
				"warn: Webview 'Page' i18n strings could not be encoded: cyclic." },
			{ function(record) record.encode = function() return nil end end,
				"warn: Webview 'Page' i18n strings could not be encoded: nil." },
			{ function(record) record.on = function() error("deleted", 0) end end,
				"warn: Webview 'Page' i18n injection failed: deleted.", 1 },
		}
		for index, case in ipairs(cases) do
			with_factory(function(Builder, record)
				record.style = function() return "Dark" end
				local view = opened(Builder, record)
				record.navigate("didFinishNavigation", view)
				record.logs = {}
				local preload = package.preload[locale]
				case[1](record)
				local ok, err = pcall(record.deferred[1][2])
				package.preload[locale] = preload
				helpers.assert_eq({ ok, err }, { true, nil }, "case " .. index)
				helpers.assert_eq({ record.logs, #record.events }, { { case[2] }, case[3] or 0 })
			end)
		end
	end)

	helpers.it("ignores the page of a window whose caller retired, and one it was not given", function()
		with_factory(function(Builder, record)
			record.style = function() return "Dark" end
			local current, heard = true, 0
			local view = opened(Builder, record, { is_current = function() return current end,
				on_navigation = function() heard = heard + 1 end })
			record.navigate("didFinishNavigation", nil)
			record.deferred[1][2]()
			helpers.assert_eq(record.events, {}, "no window came with the event")
			record.navigate("didFinishNavigation", view)
			current = false
			record.deferred[2][2]()
			helpers.assert_eq(record.events, {})
			helpers.assert_eq({ record.navigate("didFinishNavigation", view), heard, #record.deferred }, { false, 2, 2 })
		end)
	end)
end)

helpers.describe("webview factory close events", function()
	helpers.it("tells the caller of a close, once per close event, with the time it was open", function()
		with_factory(function(Builder, record)
			local closes = 0
			opened(Builder, record, { on_close = function() closes = closes + 1 end })
			record.now = 1000 + 5000 * 1000
			for _, action in ipairs({ "focusChange", "closing", "frameChange", "closed" }) do record.window_callback(action) end
			helpers.assert_eq(closes, 2)
			helpers.assert_eq(record.logs, { "info: Webview 'Page' closed after 5000.0 s open.",
				"info: Webview 'Page' closed after 5000.0 s open." })
		end)
	end)

	helpers.it("defers the deletion of a window that deletes itself, with or without an observer", function()
		for _, observed in ipairs({ true, false }) do
			with_factory(function(Builder, record)
				local closes = 0
				Builder.show_webview(options({ delete_on_close = true,
					on_close = observed and function() closes = closes + 1 end or nil }))
				local expected = first(BUILT, 3, "disarm", table.unpack(BUILT, 4, 10))
				expected[#expected + 1] = "bind close"
				for index = 11, 14 do expected[#expected + 1] = BUILT[index] end
				helpers.assert_eq(record.events, expected)
				record.logs = {}
				record.closed()
				helpers.assert_eq({ closes, #record.logs }, { observed and 1 or 0, 1 })
			end)
		end
		with_factory(function(Builder, record)
			Builder.show_webview(options({ delete_on_close = 1, on_close = "close" }))
			helpers.assert_eq(record.events, BUILT, "neither option is one the factory knows")
		end)
	end)

	helpers.it("runs the caller's close even when the close cannot be logged", function()
		with_factory(function(Builder, record)
			local closes = 0
			opened(Builder, record, { on_close = function() closes = closes + 1 end })
			record.now = nil
			record.window_callback("closing")
			helpers.assert_eq({ closes, record.logs }, { 1, {} })
		end)
	end)
end)

return true
