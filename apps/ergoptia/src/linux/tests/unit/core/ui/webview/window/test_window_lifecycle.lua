--- tests/unit/core/ui/webview/window/test_window_lifecycle.lua

--- ==============================================================================
--- MODULE: Opening, Raising And Closing A Page's Window
--- DESCRIPTION:
--- One window per page: asked again it is raised, never doubled; closed it
--- gives back its native parts in a fixed order, its input capture, then tells
--- its bridge. A close GTK refuses keeps every part not yet given back and is
--- finished by the next request, without asking twice for what already went.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")
local Titles = require("core.ui._generated.window_titles")

local APP, BRIDGE = "ergotype", "ergotype_bridge"

--- Installs an input gate that records what it is asked to release.
--- @param manager table
--- @return table gate { released, answer }
local function install_gate(manager)
	local gate = { released = {}, answer = true, all = 0 }
	gate.release = function(app, epoch)
		gate.released[#gate.released + 1] = { app, epoch }
		return gate.answer
	end
	gate.release_all = function() gate.all = gate.all + 1; return true end
	manager.set_daemon_state({ input_capture_gate = gate })
	return gate
end

helpers.describe("a page's window (Linux)", function()

	helpers.it("is opened once, then raised", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			helpers.assert_eq({ manager.is_visible(APP), manager.is_frontmost(APP) }, { false, false })
			helpers.assert_eq(manager.bring_to_front(APP), false, "nothing to raise")
			helpers.assert_eq(manager._focus_gtk_window(APP), false)
			helpers.assert_nil(manager.current_epoch(APP))
			native.on["window.present"] = function()
				helpers.assert_eq(manager.is_visible(APP), false, "not before it is presented")
				helpers.assert_eq(manager.bring_to_front(APP), false, "not raised while opening")
				native.now = native.now + 25
			end
			helpers.assert_eq(manager.show(APP, "fr"), true)
			native.on = {}
			local epoch = manager.current_epoch(APP)
			helpers.assert_eq(epoch, 1, "the first window")
			helpers.assert_eq(manager.page_current(APP, epoch), true)
			helpers.assert_eq(manager.page_current(APP, epoch + 1), false)
			helpers.assert_eq(manager.is_visible(APP), true)
			local info = Double.logged(native, "info")
			helpers.assert_true(info[#info]:find(" 25 ms", 1, true) ~= nil, info[#info])

			helpers.assert_eq(manager.show(APP, "fr"), true)
			helpers.assert_eq(#native.windows, 1)
			helpers.assert_eq(#Double.calls(native, "window.present"), 2, "raised")
			helpers.assert_eq(manager.current_epoch(APP), epoch, "the same window")
			manager.hide(APP)
			manager.show(APP, "fr")
			helpers.assert_eq(manager.current_epoch(APP), epoch + 1, "the next window has the next identity")
		end)
	end)

	helpers.it("is refused without a name, a bridge of its own or a page", function()
		Double.with({ html = function(app) return app ~= "healthcheck" and "<html/>" or "" end }, function(manager, native)
			for _, name in ipairs({ "", 3, false }) do helpers.assert_eq(manager.show(name, "fr"), false) end
			helpers.assert_eq(manager.show(nil, "fr"), false)
			helpers.assert_eq(#native.pages, 0)
			Double.bridge(native, APP, { bridge_name = "prompt_bridge" })
			helpers.assert_eq(manager.show(APP, "fr"), false, "another page's bridge")
			Double.bridge(native, APP, { on_message = 3 })
			helpers.assert_eq(manager.show(APP, "fr"), false, "a bridge that receives nothing")
			helpers.assert_eq(manager.show("unknown_page", "fr"), false, "no such page")
			Double.bridge(native, "healthcheck")
			helpers.assert_eq(manager.show("healthcheck", "fr"), false, "an empty page")
			helpers.assert_eq(#native.windows, 0)
			helpers.assert_eq(#Double.logged(native, "error"), 8, "each refusal is reported")
			helpers.assert_nil(manager.current_epoch(APP))
		end)
	end)

	helpers.it("shows the page in the interface's language, else the system's fallback", function()
		local restore = helpers.keep_loaded({ "core.i18n.engine.i18n" })
		local real = require("core.i18n.engine.i18n")
		local fallback = require("core.text._generated.identifiers").locales.system_fallback
		local cases = {
			{ "named", "de", "es", "de" }, { "unnamed", nil, "es", "es" }, { "empty", "", "es", "es" },
			{ "not a name", 3, "es", "es" }, { "none anywhere", nil, nil, fallback }, { "empty everywhere", nil, "", fallback },
			{ "a number everywhere", nil, 3, fallback }, { "no way to ask", nil, false, fallback },
		}
		for _, case in ipairs(cases) do
			Double.with(nil, function(manager, native)
				Double.bridge(native, APP)
				local i18n = setmetatable({ get_locale = function() return case[3] end }, { __index = real })
				if case[3] == false then i18n = { get = real.get } end
				package.loaded["core.i18n.engine.i18n"] = i18n
				local ok, opened = pcall(manager.show, APP, case[2])
				restore()
				helpers.assert_eq({ ok, opened }, { true, true }, case[1])
				helpers.assert_eq(native.pages[1].locale, case[4], case[1])
			end)
		end
	end)

end)

helpers.describe("closing a page's window (Linux)", function()

	helpers.it("lets its bridge refuse before any window exists", function()
		for label, answer in pairs({
			["refused"] = function() return false end, ["said nothing"] = function() end, ["raised"] = function() error("no") end,
		}) do
			Double.with(nil, function(manager, native)
				local bridge = Double.bridge(native, APP, { on_window_acquiring = answer })
				helpers.assert_eq(manager.show(APP, "fr"), false, label)
				helpers.assert_eq(#native.windows, 0, label)
				helpers.assert_nil(manager.current_epoch(APP), label)
				helpers.assert_eq(bridge.closed, { 1 }, label .. ": the bridge is told its page is over")
				local asked
				bridge.on_window_acquiring = function(epoch) asked = epoch; return true end
				helpers.assert_eq(manager.show(APP, "fr"), true, label .. ": it may accept later")
				helpers.assert_eq(asked, manager.current_epoch(APP))
			end)
		end
	end)

end)

helpers.describe("what a closed window gives back (Linux)", function()

	helpers.it("gives back its parts in order, then its input, then tells its bridge", function()
		Double.with(nil, function(manager, native)
			local gate = install_gate(manager)
			local bridge = Double.bridge(native, APP)
			manager.show(APP, "fr")
			local epoch, first = manager.current_epoch(APP), #native.calls + 1
			helpers.assert_eq(manager.hide(APP, epoch + 1), false, "another window's close")
			helpers.assert_eq(#native.calls, first - 1)
			native.now = native.now + 100000
			helpers.assert_eq(manager.hide(APP, epoch), true)
			helpers.assert_eq(Double.names(native, first),
				{ "view.destroy", "signal.disconnect", "ucm.unregister", "window.destroy" })
			helpers.assert_eq(Double.calls(native, "signal.disconnect")[1].args, { 1 })
			helpers.assert_eq(Double.calls(native, "ucm.unregister")[1].args, { BRIDGE })
			helpers.assert_eq(gate.released, { { APP, epoch } })
			helpers.assert_eq(bridge.closed, { epoch })
			local info = Double.logged(native, "info")
			helpers.assert_true(info[#info]:find("100.0 s", 1, true) ~= nil, info[#info])
			helpers.assert_eq(manager.hide(APP), false, "nothing left to close")
			helpers.assert_eq(manager._destroy_gtk_window(APP), false)
		end)
	end)

	helpers.it("is closed although its bridge has no ear for it, or fails to listen", function()
		for label, listener in pairs({ ["deaf"] = false, ["raising"] = function() error("private") end }) do
			Double.with(nil, function(manager, native)
				Double.bridge(native, APP, { on_window_closed = listener })
				manager.show(APP, "fr")
				helpers.assert_eq(manager.hide(APP), true, label)
				helpers.assert_eq(#Double.logged(native, "error"), label == "raising" and 1 or 0, label)
			end)
		end
	end)

end)

helpers.describe("a close that is refused (Linux)", function()

	helpers.it("keeps the parts GTK refused to take back, and the next request finishes", function()
		local function raise() error("private detail") end
		local function no() return false end
		local steps = {
			{ "view.destroy", { raise, no, function() return Double.NO_ANSWER end }, 0 },
			{ "signal.disconnect", { raise, no, function() return Double.NO_ANSWER end }, 1 },
			{ "ucm.unregister", { raise, no }, 2 },
			{ "window.destroy", { raise, no }, 3 },
		}
		local order = { "view.destroy", "signal.disconnect", "ucm.unregister", "window.destroy" }
		for _, step in ipairs(steps) do
			for _, refusal in ipairs(step[2]) do
				Double.with(nil, function(manager, native)
					local gate = install_gate(manager)
					local bridge = Double.bridge(native, APP)
					manager.show(APP, "fr")
					local epoch = manager.current_epoch(APP)
					native.on[step[1]] = refusal
					helpers.assert_eq(manager.hide(APP), false, step[1])
					helpers.assert_eq({ manager.current_epoch(APP), manager.page_current(APP, epoch) }, { epoch, false }, step[1])
					helpers.assert_eq({ #bridge.closed, #gate.released }, { 0, 0 }, step[1])
					helpers.assert_eq(manager.show(APP, "fr"), false, step[1] .. ": still refused")
					helpers.assert_eq(#native.windows, 1, step[1])
					native.on = {}
					local first = #native.calls + 1
					helpers.assert_eq(manager.show(APP, "fr"), true, step[1] .. ": closed, then opened anew")
					helpers.assert_eq(#native.windows, 2)
					local finished = {}
					for index = first, first + #order - step[3] - 1 do finished[#finished + 1] = native.calls[index].name end
					local expected = {}
					for index = step[3] + 1, #order do expected[#expected + 1] = order[index] end
					helpers.assert_eq(finished, expected, step[1] .. ": only what was left is asked again")
					helpers.assert_eq(bridge.closed, { epoch }, step[1])
				end)
			end
		end
	end)

	helpers.it("believes GObject's own reading of a disconnected signal", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			native.lgi.GObject.signal_handler_is_connected = function() error("unreadable") end
			helpers.assert_eq(manager.hide(APP), false)
			native.lgi.GObject.signal_handler_is_connected = function() return nil end
			helpers.assert_eq(manager.hide(APP), false)
			native.lgi.GObject.signal_handler_is_connected = function() return false end
			helpers.assert_eq(manager.hide(APP), true)
		end)
	end)

end)

helpers.describe("the input of a closing window (Linux)", function()

	helpers.it("waits for its input to be released before it is over", function()
		Double.with(nil, function(manager, native)
			local gate = install_gate(manager)
			local bridge = Double.bridge(native, APP)
			manager.show(APP, "fr")
			for _, refusal in ipairs({ false, "yes" }) do
				gate.answer = refusal
				helpers.assert_eq(manager.hide(APP), false, tostring(refusal))
				helpers.assert_eq(manager.is_visible(APP), true)
			end
			helpers.assert_eq(#Double.logged(native, "error"), 0, "a stale release is no failure")
			gate.answer = true
			helpers.assert_eq(manager.hide(APP), true)
			helpers.assert_eq(#bridge.closed, 1)
			helpers.assert_eq(#Double.calls(native, "window.destroy"), 1, "the window went only once")
			manager.show(APP, "fr")
			gate.answer = false
			manager.hide(APP)
			gate.answer = true
			helpers.assert_eq(manager.show(APP, "fr"), true, "asked again, it is finished and opened anew")
			helpers.assert_eq(#native.windows, 3)
			manager.hide(APP)
			for _, state in ipairs({ {}, { input_capture_gate = {} }, { input_capture_gate = true } }) do
				manager.set_daemon_state(state)
				manager.show(APP, "fr")
				helpers.assert_eq(manager.hide(APP), true, "no gate to ask")
			end
		end)
	end)

end)

helpers.describe("a window ended by its toolkit (Linux)", function()

	helpers.it("closed while it opens is withdrawn, without a word to the user", function()
		Double.with(nil, function(manager, native)
			local bridge = Double.bridge(native, APP)
			native.on["window.present"] = function()
				helpers.assert_eq(manager.show(APP, "fr"), false, "no second opening meanwhile")
				helpers.assert_eq(manager.hide(APP), false, "the close waits for the opening")
			end
			helpers.assert_eq(manager.show(APP, "fr"), false)
			helpers.assert_eq({ native.windows[1].alive, native.views[1].alive }, { false, false })
			helpers.assert_eq(bridge.closed, { 1 })
			helpers.assert_eq(#native.notices, 0)
		end)
	end)

end)

helpers.describe("the end GTK gives a window (Linux)", function()

	helpers.it("answers GTK's close button itself, once per window", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			native.on["window.destroy"] = function() return false end
			helpers.assert_eq(native.windows[1].on_delete_event(), true, "GTK must not destroy a window still owned")
			helpers.assert_eq(manager.current_epoch(APP), 1)
			native.on = {}
			helpers.assert_eq(native.windows[1].on_delete_event(), true)
			helpers.assert_nil(manager.current_epoch(APP))
			helpers.assert_eq(native.windows[1].on_delete_event(), false, "a window already forgotten is GTK's")
			manager.show(APP, "fr")
			helpers.assert_eq(native.windows[1].on_delete_event(), false)
			helpers.assert_eq(manager.is_visible(APP), true, "an old button closes no new window")
		end)
	end)

	helpers.it("is over when GTK or WebKit ends one of its parts", function()
		local endings = {
			{ "the window destroyed", function(native) native.windows[1]:destroy() end, { window = 1, view = 1 } },
			{ "the view destroyed", function(native) native.views[1]:destroy() end, { window = 1, view = 1 } },
			{ "the web process gone", function(native) native.views[1].on_web_process_terminated() end, { window = 1, view = 1 } },
		}
		for _, owned in ipairs({ true, false }) do
			for _, ending in ipairs(endings) do
				Double.with(nil, function(manager, native)
					local gate = install_gate(manager)
					local bridge = Double.bridge(native, APP)
					if owned then manager.show(APP, "fr")
					else manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE }) end
					ending[2](native)
					local label = ending[1] .. (owned and "" or " without a page")
					helpers.assert_nil(manager.webview_for(APP), label)
					helpers.assert_nil(manager.current_epoch(APP), label)
					helpers.assert_eq({ native.windows[1].alive, native.views[1].alive }, { false, false }, label)
					helpers.assert_eq(#Double.calls(native, "view.destroy"), ending[3].view, label)
					helpers.assert_eq(#Double.calls(native, "window.destroy"), ending[3].window, label)
					helpers.assert_eq(bridge.closed, owned and { 1 } or {}, label)
					local released = owned and { { APP, 1 } } or (ending[1] == "the window destroyed" and { { APP, 0 } } or {})
					helpers.assert_eq(gate.released, released, label)
				end)
			end
		end
	end)

	helpers.it("ended while it opens is withdrawn", function()
		for _, owned in ipairs({ true, false }) do
			for _, step in ipairs({ "window.add", "window.present" }) do
				for _, ending in ipairs({ "window", "view", "process" }) do
					Double.with(nil, function(manager, native)
						Double.bridge(native, APP)
						native.on[step] = function()
							native.on[step] = nil
							if ending == "window" then native.windows[1]:destroy()
							elseif ending == "view" then native.views[1]:destroy()
							else native.views[1].on_web_process_terminated() end
						end
						local opened
						if owned then opened = manager.show(APP, "fr")
						else opened = manager._create_gtk_window(APP, "<html/>", { bridge_name = BRIDGE }) end
						local label = ending .. " at " .. step
						helpers.assert_eq(opened, false, label)
						if not owned then helpers.assert_eq(manager._destroy_gtk_window(APP), true, label .. ": still owned") end
						helpers.assert_nil(manager.webview_for(APP), label)
						helpers.assert_eq({ native.windows[1].alive, native.views[1].alive }, { false, false }, label)
						helpers.assert_eq(#native.notices, 0, label)
					end)
				end
			end
		end
	end)

end)

helpers.describe("raising and toggling a window (Linux)", function()

	helpers.it("reads the front window from GTK", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			local window = native.windows[1]
			for _, case in ipairs({ { true, true }, { false, false }, { nil, false }, { "yes", false } }) do
				window.is_active = case[1]
				helpers.assert_eq(manager.is_frontmost(APP), case[2], tostring(case[1]))
			end
			window.is_active = nil
			setmetatable(window, { __index = function() error("gone") end })
			helpers.assert_eq(manager.is_frontmost(APP), false, "unreadable is not in front")
			helpers.assert_eq(manager._gtk_window_active("healthcheck"), false, "no window to read")
			manager._gtk_window_active = function() return true end
			helpers.assert_eq(manager.is_frontmost("healthcheck"), false, "a page without a window")
		end)
	end)

	helpers.it("toggles: opens, raises when covered, closes when in front", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			helpers.assert_eq(manager.toggle(APP), true)
			native.windows[1].is_active = false
			helpers.assert_eq(manager.toggle(APP), true)
			helpers.assert_eq(#Double.calls(native, "window.present"), 2)
			native.windows[1].is_active = true
			helpers.assert_eq(manager.toggle(APP), true)
			helpers.assert_nil(manager.current_epoch(APP))
			for answer, expected in pairs({ [true] = true, [false] = false, yes = false }) do
				helpers.assert_eq(manager.toggle(APP, function() return answer end), expected)
			end
			helpers.assert_eq(#native.windows, 1, "a page's own opener replaces the usual one")
			manager.show(APP, "fr")
			native.windows[2].is_active = true
			native.on["window.destroy"] = function() return false end
			helpers.assert_eq(manager.toggle(APP), false, "a refused close is not a toggle")
			native.on["window.present"] = function() error("refused") end
			native.windows[2].is_active = false
			helpers.assert_eq(manager.toggle(APP), false, "a refused raise is not a toggle")
			Double.bridge(native, "healthcheck", { bridge_name = "other" })
			helpers.assert_eq(manager.toggle("healthcheck"), false, "a refused opening is not a toggle")
		end)
	end)

end)

helpers.describe("raising and naming a window (Linux)", function()

	helpers.it("maps a covered window anew only on Wayland, and only to give it the keyboard", function()
		local DisplayServer = require("core.ui.engine.display_server")
		local cases = {
			{ DisplayServer.X11, true, true, { "present" } },
			{ DisplayServer.WAYLAND, true, true, { "hide", "show_all", "present" } },
			{ DisplayServer.WAYLAND, false, true, { "show_all", "present" } },
			{ DisplayServer.WAYLAND, true, false, {} },
			{ DisplayServer.X11, false, false, { "show_all" } },
		}
		Double.with(nil, function(manager)
			for index, case in ipairs(cases) do
				local asked, window = {}, { visible = case[2] }
				for _, name in ipairs({ "hide", "show_all", "present" }) do
					window[name] = function(self)
						asked[#asked + 1] = name
						if name ~= "present" then self.visible = name == "show_all" end
					end
				end
				DisplayServer._set_for_test(case[1], "")
				local ok, failure = pcall(manager._present_gtk_window, window, case[3])
				DisplayServer._set_for_test(nil, nil)
				helpers.assert_true(ok, tostring(failure))
				helpers.assert_eq(asked, case[4], "case " .. index)
			end
		end)
	end)

	helpers.it("a raise is over when GTK refuses it or the page changes under it", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			native.on["window.present"] = function() error("refused") end
			helpers.assert_eq(manager.show(APP, "fr"), false)
			helpers.assert_eq(#Double.logged(native, "error"), 1)
			local gate = install_gate(manager)
			native.on = {}
			helpers.assert_eq(manager.bring_to_front(APP), false, "its input belongs to a gate that was replaced")
			manager.set_daemon_state({ input_capture_gate = true })
			helpers.assert_eq(manager.bring_to_front(APP), false, "whatever replaced it")
			manager.set_daemon_state({})
			helpers.assert_eq(manager.bring_to_front(APP), true)
			native.on["window.present"] = function() manager.set_daemon_state({ input_capture_gate = gate }) end
			helpers.assert_eq(manager.bring_to_front(APP), false, "the gate was replaced while it was raised")
		end)
	end)

	helpers.it("retitles the open window with one product name", function()
		Double.with(nil, function(manager, native)
			helpers.assert_eq(manager.set_title(APP, "Nouveau"), false, "no window")
			Double.bridge(native, APP)
			manager.show(APP, "fr")
			helpers.assert_eq(manager.set_title(APP, "Nouveau"), true)
			helpers.assert_eq(Double.calls(native, "window.set_title")[1].args, { Titles.compose("Nouveau") })
			helpers.assert_eq(manager.window_title(nil), Titles.compose(nil))
			native.on["window.set_title"] = function() error("refused") end
			helpers.assert_eq(manager.set_title(APP, "Nouveau"), false)
			helpers.assert_eq(#Double.logged(native, "error"), 1)
		end)
	end)

end)
