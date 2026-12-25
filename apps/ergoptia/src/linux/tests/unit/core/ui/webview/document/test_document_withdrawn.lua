--- tests/unit/core/ui/webview/document/test_document_withdrawn.lua

--- ==============================================================================
--- MODULE: A Document Window Closed as It Opens (Linux)
--- DESCRIPTION:
--- The user who closes the changelog or the download window while it opens is
--- told of no error: they got what they asked for. A window that ends by itself,
--- or that could not be made, is still announced. And a request made while a
--- window closes is never the user's: the close lets no event through.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

--- Opens a document page during which something happens, and returns the answer.
--- @param app string
--- @param step string|nil The native step it happens at.
--- @param act function(manager, native)
--- @param check function(manager, native, opened)
local function opening(app, step, act, check)
	Double.with(nil, function(manager, native)
		manager.set_daemon_state({ is_paused = function() return false end })
		Double.bridge(native, app)
		if step then native.on[step] = function() native.on[step] = nil; act(manager, native) end else act(manager, native) end
		check(manager, native, manager.show(app, "fr"))
	end)
end

local STEPS = { "Gtk.Window", "WebKit2.WebView", "window.add", "window.present" }

helpers.describe("a document window closed as it opens (Linux)", function()
	helpers.it("(document-withdrawn) by its user is no error to announce", function()
		for _, app in ipairs({ "changelog", "download_window", "model_browser", "personal_info_editor" }) do
			for _, step in ipairs(STEPS) do
				opening(app, step, function(manager) manager.hide(app) end, function(manager, native, opened)
					local label = app .. " at " .. step
					helpers.assert_eq({ opened, #native.notices, #Double.logged(native, "error") }, { false, 0, 0 }, label)
					helpers.assert_nil(manager.current_epoch(app), label)
				end)
			end
			opening(app, "window.present", function(_, native) native.windows[1].on_delete_event() end, function(_, native, opened)
				helpers.assert_eq({ opened, #native.notices, native.windows[1].alive }, { false, 0, false }, app .. " by its close button")
			end)
		end
	end)

	helpers.it("(document-withdrawn) opens at the next request as if nothing had happened", function()
		opening("changelog", "window.present", function(manager) manager.hide("changelog") end, function(manager, native, opened)
			helpers.assert_eq({ opened, manager.show("changelog", "fr"), #native.notices }, { false, true, 0 })
		end)
	end)

	helpers.it("(document-withdrawn) by itself is announced, and in the log as an error", function()
		local endings = {
			window = function(_, native) native.windows[1]:destroy() end,
			view = function(_, native) native.views[1]:destroy() end,
			process = function(_, native) native.views[1].on_web_process_terminated() end,
		}
		for label, ending in pairs(endings) do
			opening("download_window", "window.present", ending, function(_, native, opened)
				helpers.assert_eq({ opened, #native.notices }, { false, 1 }, label)
				local errors = table.concat(Double.logged(native, "error"), "\n")
				helpers.assert_true(errors:find("native window acquisition refused for 'download_window'", 1, true) ~= nil, label .. ": " .. errors)
			end)
			opening("download_window", "window.present", function(manager, native)
				ending(manager, native)
				manager.hide("download_window")
			end, function(_, native) helpers.assert_eq(#native.notices, 1, label .. ", then closed: it had failed already") end)
		end
	end)

	helpers.it("(document-withdrawn) and one that could not be made is announced", function()
		opening("changelog", nil, function(_, native) native.on["Gtk.Window"] = function() error("no display") end end, function(_, native, opened)
			helpers.assert_eq({ opened, #native.notices }, { false, 1 })
		end)
	end)
end)

helpers.describe("a request while a document window closes (Linux)", function()
	helpers.it("(document-withdrawn) cannot be a click: closing turns no event loop", function()
		Double.with(nil, function(manager, native)
			manager.set_daemon_state({ is_paused = function() return false end })
			Double.bridge(native, "changelog")
			manager.show("changelog", "fr")
			local turns = #Double.calls(native, "context.iteration")
			helpers.assert_eq(manager.hide("changelog"), true)
			helpers.assert_eq(#Double.calls(native, "context.iteration"), turns)
			helpers.assert_eq(manager.show("changelog", "fr"), true, "the click that comes after it opens the window")
		end)
	end)

	helpers.it("(document-withdrawn) that GTK refused to finish is finished, then opened, by the next click", function()
		Double.with(nil, function(manager, native)
			manager.set_daemon_state({ is_paused = function() return false end })
			Double.bridge(native, "changelog")
			manager.show("changelog", "fr")
			native.on["window.destroy"] = function() return false end
			helpers.assert_eq(manager.hide("changelog"), false)
			native.on = {}
			helpers.assert_eq({ manager.show("changelog", "fr"), manager.is_visible("changelog"), #native.windows }, { true, true, 2 })
		end)
	end)
end)
