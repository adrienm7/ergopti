--- tests/unit/core/ui/webview/document/test_document_timers.lua

--- ==============================================================================
--- MODULE: The Timer Of A Page That Must Prove Itself
--- DESCRIPTION:
--- Each load of such a page has a timer until it proves itself. The timer is
--- the last thing a closing window gives back, and the manager is not stopped
--- until it is really closed: the event loop closes it on a later turn.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local APP = "changelog"

--- Opens the page and starts its load, which starts its timer.
--- @param native table
local function open_loading(native)
	Double.bridge(native, APP)
	helpers.assert_eq(native.manager.show(APP, "fr"), true)
	native.views[1].on_load_changed(native.views[1], "STARTED")
	helpers.assert_eq(#native.timers, 1)
end

helpers.describe("a document page's timer (Linux)", function()

	helpers.it("is closed before the manager is stopped, and the loop stays awake for it", function()
		Double.with(nil, function(manager, native)
			native.hold_timers = true
			open_loading(native)
			helpers.assert_eq(manager.hide(APP), true, "the window itself is closed")
			helpers.assert_eq(native.idles[1](), true, "a timer is still closing")
			helpers.assert_eq(manager.shutdown(), false)
			native.timers[1]:acknowledge()
			helpers.assert_eq(native.idles[1](), false)
			helpers.assert_eq(manager.shutdown(), true)
		end)
	end)

	helpers.it("is closed after everything the window gives back, whoever ended the window", function()
		for label, finish in pairs({
			["asked"] = function(manager) manager.hide(APP) end, ["view"] = function(_, native) native.views[1]:destroy() end,
			["window"] = function(_, native) native.windows[1]:destroy() end,
			["web process"] = function(_, native) native.views[1].on_web_process_terminated() end,
		}) do
			Double.with(nil, function(manager, native)
				open_loading(native)
				finish(manager, native)
				local names = Double.names(native)
				helpers.assert_eq(names[#names], "timer.cancel", label)
				helpers.assert_eq(#Double.calls(native, "timer.cancel"), 1, label)
			end)
		end
	end)

	helpers.it("that stayed open is closed again by the next stop, one stop at a time", function()
		Double.with(nil, function(manager, native)
			native.hold_timers = true
			open_loading(native)
			local nested
			native.on["timer.cancel"] = function()
				if nested == nil then nested = true; nested = manager.shutdown() end
			end
			helpers.assert_eq(manager.hide(APP), true)
			helpers.assert_eq(nested, false)
			local asked = #Double.calls(native, "timer.cancel")
			native.hold_timers = false
			helpers.assert_eq(manager.shutdown(), true, "the timer closes this time")
			helpers.assert_eq(#Double.calls(native, "timer.cancel"), asked + 1)
		end)
	end)

	helpers.it("found closed by the idle handler is forgotten", function()
		Double.with(nil, function(manager, native)
			native.hold_timers = true
			open_loading(native)
			manager.hide(APP)
			-- Closed without its listeners being told, as a lost callback would leave it
			native.timers[1].settled = true
			helpers.assert_eq(native.idles[1](), false)
			helpers.assert_eq(manager.shutdown(), true)
		end)
	end)

end)
