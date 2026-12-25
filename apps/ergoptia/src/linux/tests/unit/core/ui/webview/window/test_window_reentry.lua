--- tests/unit/core/ui/webview/window/test_window_reentry.lua

--- ==============================================================================
--- MODULE: Requests That Arrive Inside Another
--- DESCRIPTION:
--- GTK and the bridges answer synchronously: a page can be closed, or asked for
--- again, while it is still opening or closing. The inner request never undoes
--- or repeats the outer one, and the page that is current at the end is the one
--- the caller is told about.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local APP, BRIDGE = "ergotype", "ergotype_bridge"

helpers.describe("a page closed as it is made (Linux)", function()

	helpers.it("by its own bridge does not open", function()
		Double.with(nil, function(manager, native)
			local closed
			local bridge = Double.bridge(native, APP, { on_window_acquiring = function()
				closed = manager.hide(APP)
				return true
			end })
			helpers.assert_eq(manager.show(APP, "fr"), false)
			helpers.assert_eq(closed, false, "the close waits for the opening")
			helpers.assert_nil(manager.current_epoch(APP))
			helpers.assert_nil(manager.webview_for(APP))
			helpers.assert_eq({ #bridge.closed, #native.notices }, { 1, 0 })
		end)
	end)

	helpers.it("with its window is given no channel", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			native.on["Gtk.Window"] = function() manager.hide(APP) end
			helpers.assert_eq(manager.show(APP, "fr"), false)
			helpers.assert_eq({ #native.windows, #native.ucms }, { 1, 0 })
			helpers.assert_eq(native.windows[1].alive, false)
		end)
	end)

	helpers.it("with its view is not loaded", function()
		Double.with(nil, function(manager, native)
			native.on["WebKit2.WebView"] = function() manager._destroy_gtk_window(APP) end
			local created, detail = manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE })
			helpers.assert_eq({ created, detail }, { false, "native acquisition revoked" })
			helpers.assert_eq(#Double.calls(native, "view.load_html"), 0)
		end)
	end)

end)

helpers.describe("a request inside a close (Linux)", function()

	helpers.it("does not release the input twice", function()
		Double.with(nil, function(manager, native)
			local released, inner = 0, nil
			manager.set_daemon_state({ input_capture_gate = { release = function()
				released = released + 1
				if released == 1 then inner = manager.hide(APP) end
				return true
			end } })
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			helpers.assert_eq(manager.hide(APP), true)
			helpers.assert_eq({ released, inner }, { 1, false })
		end)
	end)

	helpers.it("that reopens the page gives the page shown", function()
		for _, healthy in ipairs({ true, false }) do
			Double.with(nil, function(manager, native)
				local bridge = Double.bridge(native, APP)
				manager.show(APP, "fr")
				native.on["window.destroy"] = function() return false end
				helpers.assert_eq(manager.hide(APP), false)
				native.on = {}
				bridge.on_window_closed = function()
					bridge.on_window_closed = nil
					manager.show(APP, "fr")
					if not healthy then
						native.on["window.destroy"] = function() return false end
						manager.hide(APP)
					end
				end
				helpers.assert_eq(manager.show(APP, "fr"), healthy)
				helpers.assert_eq(#native.windows, 2, "the reopened page is not opened again")
				helpers.assert_eq(#Double.calls(native, "window.present"), healthy and 3 or 2)
			end)
		end
	end)

end)

helpers.describe("what a window keeps hold of (Linux)", function()

	helpers.it("a view that cannot be watched is refused, and watched only once when it can", function()
		Double.with(nil, function(manager, native)
			local assigned, refuse = 0, true
			native.on["WebKit2.WebView"] = function()
				local kept = {}
				setmetatable(native.views[1], { __index = kept, __newindex = function(_, key, value)
					if key == "on_destroy" then
						if refuse then error("private") end
						assigned = assigned + 1
					end
					kept[key] = value
				end })
			end
			local created, detail = manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE })
			helpers.assert_eq({ created, detail }, { false, "native child observer refused" })
			helpers.assert_eq(manager._destroy_gtk_window(APP), false, "a view nobody watches is not destroyed")
			helpers.assert_eq(#Double.calls(native, "view.destroy"), 0)
			refuse = false
			native.on["view.destroy"] = function() return false end
			helpers.assert_eq(manager._destroy_gtk_window(APP), false)
			native.on["view.destroy"] = nil
			helpers.assert_eq(manager._destroy_gtk_window(APP), true)
			helpers.assert_eq(assigned, 1)
		end)
	end)

	helpers.it("a window without a page releases only the gate it was made under", function()
		Double.with(nil, function(manager, native)
			local released = {}
			local function gate(name)
				return { input_capture_gate = { release = function() released[#released + 1] = name; return true end } }
			end
			manager.set_daemon_state(gate("first"))
			manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE })
			manager.set_daemon_state(gate("second"))
			native.windows[1]:destroy()
			helpers.assert_eq(released, {}, "another gate holds none of its input")
		end)
	end)

end)
