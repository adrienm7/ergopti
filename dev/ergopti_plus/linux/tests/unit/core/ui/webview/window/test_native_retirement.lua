--- tests/unit/core/ui/webview/window/test_native_retirement.lua

--- ==============================================================================
--- MODULE: Giving Back What A Window Holds
--- DESCRIPTION:
--- A window is over when GTK, WebKit and the input owner each took back their
--- part. A part refused, by an error or by an answer, stays owed and is asked
--- for again by the next request, never twice by the same one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local APP, DOCUMENT = "action_picker", "changelog"

--- Opens an app over a recording bridge.
--- @param native table
--- @param app string
local function open(native, app)
	Double.bridge(native, app)
	helpers.assert_eq(native.manager.show(app, "fr"), true, app)
end

helpers.describe("a native part that is not given back (Linux)", function()
	for _, part in ipairs({ "view.destroy", "signal.disconnect", "ucm.unregister", "window.destroy" }) do
		for label, refusal in pairs({ ["raises"] = function() error("refused") end, ["answers no"] = function() return false end }) do
			helpers.it("keeps the window owed until a later request: " .. part .. " " .. label, function()
				Double.with(nil, function(manager, native)
					open(native, APP)
					native.on[part] = refusal
					helpers.assert_eq({ manager.hide(APP), #Double.calls(native, part) }, { false, 1 })
					helpers.assert_eq({ manager.is_visible(APP), manager.page_current(APP, manager.current_epoch(APP)) }, { true, false })
					native.on[part] = nil
					helpers.assert_eq({ manager.hide(APP), #Double.calls(native, part) }, { true, 2 })
					helpers.assert_eq({ native.views[1].alive, native.windows[1].alive, native.ucms[1].connected[1] }, { false, false, false })
				end)
			end)
		end
	end

	helpers.it("is asked for once by each stop, which says it is stopped only when it is", function()
		Double.with(nil, function(manager, native)
			open(native, APP)
			native.on["view.destroy"] = function() return false end
			local said = #Double.logged(native, "info")
			helpers.assert_eq({ manager.shutdown(), #Double.calls(native, "view.destroy") }, { false, 1 })
			helpers.assert_eq(#Double.logged(native, "info"), said)
			native.on["view.destroy"] = nil
			helpers.assert_eq({ manager.shutdown(), #Double.calls(native, "view.destroy") }, { true, 2 })
			helpers.assert_true(#Double.logged(native, "info") > said, "a finished stop is recorded")
		end)
	end)

	helpers.it("stays owed when the input owner's release was replaced meanwhile", function()
		Double.with(nil, function(manager, native)
			local gate = { release = function() return true end }
			local own = gate.release
			manager.set_daemon_state({ input_capture_gate = gate })
			open(native, APP)
			gate.release = function() return true end
			helpers.assert_eq({ manager.page_current(APP, manager.current_epoch(APP)), manager.hide(APP) }, { false, false })
			gate.release = own
			helpers.assert_eq(manager.hide(APP), true)
		end)
	end)
end)

helpers.describe("a window asked for again from inside its own end (Linux)", function()
	helpers.it("is destroyed once", function()
		Double.with(nil, function(manager, native)
			open(native, APP)
			local nested
			native.on["view.destroy"] = function()
				if nested == nil then nested = { manager._destroy_gtk_window(APP), manager.hide(APP) } end
			end
			helpers.assert_eq({ manager.hide(APP), nested }, { true, { false, false } })
			helpers.assert_eq({ #Double.calls(native, "view.destroy"), #Double.calls(native, "window.destroy") }, { 1, 1 })
		end)
	end)

	helpers.it("is not given back while it is still being built", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			local inside
			native.on["window.add"] = function() inside = manager._destroy_gtk_window(APP) end
			helpers.assert_eq({ manager.show(APP, "fr"), inside }, { false, false })
			helpers.assert_eq({ native.windows[1].alive, native.views[1].alive }, { false, false })
		end)
	end)

	helpers.it("is recorded, and as no error, when it is closed while it is still being built", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			native.on["window.add"] = function() manager.hide(APP) end
			helpers.assert_eq({ manager.show(APP, "fr"), #Double.logged(native, "error"), #native.notices }, { false, 0, 0 })
			helpers.assert_true(table.concat(Double.logged(native, "info"), "\n"):find("was closed while it was opening", 1, true) ~= nil)
		end)
	end)

	helpers.it("closes a document's timer once, whoever asks inside that close", function()
		Double.with(nil, function(manager, native)
			open(native, DOCUMENT)
			native.views[1].on_load_changed(native.views[1], "STARTED")
			native.hold_timers = true
			local nested
			native.on["timer.cancel"] = function()
				if nested == nil then nested = false; nested = manager.shutdown() end
			end
			helpers.assert_eq({ manager.hide(DOCUMENT), nested }, { true, false })
			-- One request to stop, then one to close what the first left open
			helpers.assert_eq(#Double.calls(native, "timer.cancel"), 2)
		end)
	end)

	helpers.it("keeps a document's timer while its window is still there after a stop", function()
		Double.with(nil, function(manager, native)
			open(native, DOCUMENT)
			native.views[1].on_load_changed(native.views[1], "STARTED")
			native.on["view.destroy"] = function() return false end
			helpers.assert_eq({ manager.shutdown(), #Double.calls(native, "timer.cancel") }, { false, 0 })
			native.on["view.destroy"] = nil
			helpers.assert_eq({ manager.shutdown(), #Double.calls(native, "timer.cancel") }, { true, 1 })
		end)
	end)

	helpers.it("owes nothing more when a part ends again after it", function()
		Double.with(nil, function(manager, native)
			open(native, DOCUMENT)
			native.views[1].on_load_changed(native.views[1], "STARTED")
			helpers.assert_eq(manager.hide(DOCUMENT), true)
			native.views[1].on_web_process_terminated()
			native.windows[1].on_destroy()
			helpers.assert_eq({ #Double.calls(native, "timer.cancel"), manager.shutdown() }, { 1, true })
		end)
	end)
end)

helpers.describe("an answer the page cannot be given (Linux)", function()
	helpers.it("is dropped when it is no JSON value", function()
		Double.with(nil, function(manager, native)
			open(native, APP)
			manager._send_response_to_js_for_test(native.views[1], "bridge", function() end)
			helpers.assert_eq(#Double.calls(native, "view.run_javascript"), 0)
			manager._send_response_to_js_for_test(native.views[1], "bridge", { a = 1 })
			helpers.assert_eq(#Double.calls(native, "view.run_javascript"), 1)
		end)
	end)
end)
