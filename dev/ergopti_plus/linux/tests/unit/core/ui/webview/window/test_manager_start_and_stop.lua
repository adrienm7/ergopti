--- tests/unit/core/ui/webview/window/test_manager_start_and_stop.lua

--- ==============================================================================
--- MODULE: Starting And Stopping The Webview Manager
--- DESCRIPTION:
--- At start the manager learns whether windows can open. While windows are open
--- one idle handler paints them; with none left the loop may sleep. At stop it
--- closes every window and releases all input, and says so only when nothing is
--- left: a refused step is finished by the next stop, never skipped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local APP = "ergotype"

--- A complete toolkit double, for a case that changes one part of it.
--- @return table lgi
local function toolkit()
	local lgi
	Double.with(nil, function(_, native) lgi = native.lgi end)
	return lgi
end

helpers.describe("the manager's start (Linux)", function()

	helpers.it("knows whether windows can open", function()
		local proxy = newproxy(false)
		local cases = {
			{ "whole toolkit", function(lgi) return lgi end, true, true },
			{ "WebKit as userdata", function(lgi) lgi.WebKit2 = proxy; return lgi end, true, true },
			{ "WebKit unreadable", function(lgi)
				lgi.WebKit2 = nil
				return setmetatable(lgi, { __index = function() error("no typelib") end })
			end, false, false },
			{ "WebKit is no namespace", function(lgi) lgi.WebKit2 = 3; return lgi end, false, true },
			{ "no display", function(lgi)
				lgi.require = function() return { Display = { get_default = function() return nil end } } end
				return lgi
			end, false, false },
			{ "a display", function(lgi)
				lgi.require = function() return { Display = { get_default = function() return {} end } } end
				return lgi
			end, true, true },
		}
		for _, case in ipairs(cases) do
			Double.with({ lgi = case[2](toolkit()) }, function(manager, native)
				helpers.assert_eq(manager.native_available(), case[3], case[1])
				if not case[4] then helpers.assert_nil(native.started, case[1] .. ": no appearance to follow") return end
				helpers.assert_true(rawequal(native.started[1], native.lgi), case[1])
				helpers.assert_true(rawequal(native.started[2], require("core.events.loop")), case[1])
				helpers.assert_true(rawequal(native.started[3], require("core.timing.engine.timings")), case[1])
			end)
		end
		Double.with({ lgi = false }, function(manager, native)
			helpers.assert_eq(manager.native_available(), false, "no lgi")
			helpers.assert_nil(native.started)
		end)
	end)

	helpers.it("is not ready again after a stop until it is started again", function()
		Double.with(nil, function(manager)
			helpers.assert_eq(manager.shutdown(), true)
			helpers.assert_eq(manager.native_available(), false)
			manager.init()
			helpers.assert_eq(manager.native_available(), true)
		end)
	end)

	helpers.it("believes the last start, not one it interrupted", function()
		Double.with(nil, function(manager, native)
			local stopped
			native.lgi.require = function()
				-- A stop that runs inside the probe
				if stopped == nil then stopped = manager.shutdown() end
				return nil
			end
			manager.init()
			helpers.assert_eq(stopped, true)
			helpers.assert_eq(manager.native_available(), false)
		end)
	end)

end)

helpers.describe("the windows' idle handler (Linux)", function()

	helpers.it("paints open windows, and lets the loop sleep without any", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			Double.bridge(native, "healthcheck")
			helpers.assert_eq(#native.idles, 0, "no window, no work")
			manager.show(APP, "fr")
			manager.show("healthcheck", "fr")
			helpers.assert_eq(#native.idles, 1, "one handler for all windows")
			local polled = #native.appearance
			helpers.assert_nil(native.idles[1](), "the loop keeps its pace")
			helpers.assert_eq(Double.calls(native, "context.iteration")[1].args, { false }, "never waiting")
			helpers.assert_eq({ #native.appearance, native.appearance[#native.appearance] }, { polled + 1, "poll" })
			native.no_context = true
			helpers.assert_nil(native.idles[1](), "GLib has no context yet")
			native.no_context = nil
			manager.hide(APP)
			native.idles[1]()
			helpers.assert_eq(#Double.calls(native, "context.iteration"), 2)
			manager.hide("healthcheck")
			helpers.assert_eq(native.idles[1](), false, "nothing to paint: the loop may sleep")
			helpers.assert_eq(#Double.calls(native, "context.iteration"), 2)
		end)
	end)

	helpers.it("a loop that takes no handler gives no window", function()
		for label, arrange in pairs({
			["refused"] = function(native) native.refuse_pump = true end,
			["cannot"] = function() package.loaded["core.events.loop"].add_idle_handler = nil end,
		}) do
			Double.with(nil, function(manager, native)
				Double.bridge(native, APP)
				arrange(native)
				local created, detail = manager._create_gtk_window(APP, "<html/>", { bridge_name = "ergotype_bridge" })
				helpers.assert_eq({ created, detail }, { false, "GTK event pump unavailable" }, label)
				helpers.assert_eq(manager._destroy_gtk_window(APP), true, label .. ": the window it made is retired")
			end)
		end
	end)

end)

--- Installs an input gate that records its global release.
--- @param manager table
--- @return table gate
local function install_gate(manager)
	local gate = { all = 0, answer = true }
	gate.release = function() return gate.one ~= false end
	gate.release_all = function()
		gate.all = gate.all + 1
		if gate.during then gate.during() end
		return gate.answer
	end
	manager.set_daemon_state({ input_capture_gate = gate })
	return gate
end

helpers.describe("the manager's stop (Linux)", function()

	helpers.it("closes every window, with or without a page, then releases all input once", function()
		Double.with(nil, function(manager, native)
			local gate = install_gate(manager)
			local bridges = { Double.bridge(native, APP), Double.bridge(native, "healthcheck") }
			manager.show(APP, "fr")
			manager.show("healthcheck", "fr")
			manager._create_gtk_window("metrics_apps", "<html/>", { bridge_name = "metrics_apps_bridge" })
			gate.during = function()
				for _, window in ipairs(native.windows) do helpers.assert_eq(window.alive, false, "input goes last") end
				helpers.assert_eq(manager.shutdown(), false, "one stop at a time")
			end
			helpers.assert_eq(manager.shutdown(), true)
			helpers.assert_eq(gate.all, 1)
			helpers.assert_eq({ #bridges[1].closed, #bridges[2].closed }, { 1, 1 })
			helpers.assert_eq(manager.open_app_names(), {})
			for _, state in ipairs({ {}, { input_capture_gate = {} }, { input_capture_gate = true } }) do
				manager.set_daemon_state(state)
				helpers.assert_eq(manager.shutdown(), true, "no input to release")
			end
		end)
	end)

	helpers.it("is refused while a window or the input is, and the next stop finishes it", function()
		local function raise() error("private detail") end
		local cases = {
			{ "a page's window", function(_, native) native.on["window.destroy"] = function() return false end end,
				function(_, native) native.on = {} end, 0 },
			{ "a page's input", function(gate) gate.one = false end, function(gate) gate.one = nil end, 0 },
			{ "all input", function(gate) gate.answer = false end, function(gate) gate.answer = true end, 1 },
			{ "all input, raising", function(gate) gate.during = raise end, function(gate) gate.during = nil end, 1 },
		}
		for _, case in ipairs(cases) do
			Double.with(nil, function(manager, native)
				local gate = install_gate(manager)
				Double.bridge(native, APP)
				manager.show(APP, "fr")
				case[2](gate, native)
				helpers.assert_eq(manager.shutdown(), false, case[1])
				helpers.assert_eq(gate.all, case[4], case[1])
				case[3](gate, native)
				helpers.assert_eq(manager.shutdown(), true, case[1] .. ": finished")
				helpers.assert_eq(gate.all, case[4] + 1, case[1])
			end)
		end
	end)

	helpers.it("is refused while a window without a page is", function()
		for label, refuse in pairs({ ["refused"] = function() return false end, ["raised"] = function() error("no") end }) do
			Double.with(nil, function(manager, native)
				local gate = install_gate(manager)
				manager._create_gtk_window(APP, "<html/>", { bridge_name = "ergotype_bridge" })
				local destroy = manager._destroy_gtk_window
				if label == "raised" then manager._destroy_gtk_window = refuse else native.on["window.destroy"] = refuse end
				helpers.assert_eq(manager.shutdown(), false, label)
				helpers.assert_eq(gate.all, 0, label)
				native.on, manager._destroy_gtk_window = {}, destroy
				helpers.assert_eq(manager.shutdown(), true, label)
			end)
		end
	end)

end)

helpers.describe("the input released by the manager's stop (Linux)", function()

	helpers.it("accepts a global release that answers nothing", function()
		Double.with(nil, function(manager)
			install_gate(manager).answer = nil
			helpers.assert_eq(manager.shutdown(), true)
		end)
	end)

	helpers.it("releases only the gate the first stop found", function()
		Double.with(nil, function(manager, native)
			local gate = install_gate(manager)
			gate.answer = false
			helpers.assert_eq(manager.shutdown(), false)
			local state = manager.get_daemon_state()
			local other = install_gate(manager)
			helpers.assert_eq(manager.shutdown(), false, "a replaced gate is not the one to release")
			helpers.assert_eq(other.all, 0)
			manager.set_daemon_state(state)
			gate.answer = true
			local release_all = gate.release_all
			gate.release_all = function() return true end
			helpers.assert_eq(manager.shutdown(), false, "nor is a replaced release")
			gate.release_all = release_all
			gate.during = function() gate.release_all = function() return true end end
			helpers.assert_eq(manager.shutdown(), false, "a release replaced while it ran")
			gate.release_all = release_all
			gate.during = function() manager.set_daemon_state({}) end
			helpers.assert_eq(manager.shutdown(), false, "a gate replaced while it ran")
			manager.set_daemon_state(state)
			gate.during = nil
			helpers.assert_eq(manager.shutdown(), true)
			local next_gate = install_gate(manager)
			helpers.assert_eq(manager.shutdown(), true, "a finished stop forgets its gate")
			helpers.assert_eq(next_gate.all, 1)
			helpers.assert_eq(#Double.logged(native, "error"), 5)
		end)
	end)

	helpers.it("a web process ending with the daemon's own stop is no crash", function()
		local Restarter = require("updater.engine.restarter")
		local requested = Restarter.own_stop_requested
		for label, case in pairs({ ["a crash"] = { false, 1 }, ["our restart"] = { true, 0 }, ["our stop"] = { "stop", 0 } }) do
			Double.with(nil, function(manager, native)
				Double.bridge(native, APP)
				manager.show(APP, "fr")
				Restarter.own_stop_requested = function() return case[1] == true end
				local view, ok, failure = native.views[1], nil, nil
				if case[1] == "stop" then
					native.on["signal.disconnect"] = function() view.on_web_process_terminated() end
					ok, failure = pcall(manager.shutdown)
				else ok, failure = pcall(view.on_web_process_terminated) end
				Restarter.own_stop_requested = requested
				helpers.assert_true(ok, tostring(failure))
				helpers.assert_eq(#Double.logged(native, "error"), case[2], label)
				helpers.assert_nil(manager.current_epoch(APP), label)
			end)
		end
	end)

end)
