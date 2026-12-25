--- tests/unit/core/ui/webview/window/test_window_construction.lua

--- ==============================================================================
--- MODULE: What A Page's Window Asks GTK And WebKit For
--- DESCRIPTION:
--- One page, one window: its size and limits from the shared manifest, its
--- translated caption, the only page channel it owns, the page loaded with a
--- file origin, and the order in which it all happens. Each native step that
--- refuses leaves no usable window behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")
local Titles = require("core.ui.engine.window_titles")

--- The shared geometry of an app, read independently of the manager.
--- @param app string
--- @return table
local function geometry(app)
	local path = require("core.fs.engine.paths").shared("ui/apps.manifest.json")
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return require("core.text.engine.json").decode(text).apps[app]
end

--- Opens an app and returns its window.
--- @param native table
--- @param app string
--- @return table window
local function open(native, app)
	Double.bridge(native, app)
	helpers.assert_eq(native.manager.show(app, "fr"), true, app .. " opens")
	return native.windows[#native.windows]
end

--- The arguments of the only call of a native method.
--- @param native table
--- @param name string
--- @return table args
local function only_call(native, name)
	local calls = Double.calls(native, name)
	helpers.assert_eq(#calls, 1, name .. " is asked once")
	return calls[1].args
end

helpers.describe("the window of a page (Linux)", function()

	helpers.it("opens centred at the manifest's size, with its limits, name and focus", function()
		Double.with(nil, function(manager, native)
			local window, size = open(native, "metrics_typing"), geometry("metrics_typing")
			helpers.assert_true(size.width ~= size.min_width and size.height ~= size.min_height, "the case tells the sizes apart")
			local title = require("core.i18n.engine.i18n").get("metrics_apps.title")
			helpers.assert_eq(window.properties, {
				title = Titles.compose(title), default_width = size.width, default_height = size.height,
				window_position = "CENTER", type = "TOPLEVEL", focus_on_map = true,
			})
			helpers.assert_eq(only_call(native, "window.set_size_request"), { size.min_width, size.min_height })
			helpers.assert_eq(#Double.calls(native, "window.move"), 0)
			helpers.assert_eq(#Double.calls(native, "window.maximize"), 0)
			helpers.assert_eq(window.visible, true)
			helpers.assert_eq(#Double.calls(native, "window.present"), 1, "it takes the keyboard")
			helpers.assert_eq(manager.app_caption("metrics_typing"), window.properties.title)
		end)
	end)

	helpers.it("fills the work area only for an app the manifest maximises", function()
		Double.with(nil, function(_, native)
			local window, size = open(native, "layout_editor_window"), geometry("layout_editor_window")
			helpers.assert_eq(size.maximized, true)
			helpers.assert_eq(#Double.calls(native, "window.maximize"), 1)
			helpers.assert_eq(window.properties.default_width, size.width, "the size it restores to")
		end)
	end)

	helpers.it("shows the error window without taking the keyboard", function()
		Double.with(nil, function(_, native)
			local window = open(native, "error_dialog")
			helpers.assert_eq(window.properties.focus_on_map, false)
			helpers.assert_eq(window.visible, true)
			helpers.assert_eq(#Double.calls(native, "window.present"), 0)
		end)
	end)

	helpers.it("opens at its smallest size where a placement says, until the placement is withdrawn", function()
		Double.with(nil, function(manager, native)
			local size, asked = geometry("ergotype"), nil
			manager.set_placement("ergotype", function(box) asked = box; return { x = 12.9, y = 34.2 } end)
			local window = open(native, "ergotype")
			helpers.assert_eq(asked, { w = size.min_width, h = size.min_height })
			helpers.assert_eq(window.properties.default_width, size.min_width)
			helpers.assert_eq(window.properties.default_height, size.min_height)
			helpers.assert_eq(window.properties.window_position, "NONE")
			helpers.assert_eq(only_call(native, "window.move"), { 12, 34 }, "whole pixels")
			manager.hide("ergotype")

			manager.set_placement("ergotype", function() return nil end)
			window = open(native, "ergotype")
			helpers.assert_eq(window.properties.window_position, "CENTER", "no place found: centred")
			helpers.assert_eq(window.properties.default_width, size.min_width)
			manager.hide("ergotype")

			manager.set_placement("ergotype", nil)
			window = open(native, "ergotype")
			helpers.assert_eq(window.properties.default_width, size.width)
			helpers.assert_eq(#Double.calls(native, "window.move"), 1, "only the placed window was moved")
		end)
	end)

end)

helpers.describe("the window built around a page (Linux)", function()

	helpers.it("opens in an ordinary size when the manifest cannot say", function()
		local Reader = require("core.fs.engine.regular_file_reader")
		local original = Reader.read_source
		local texts = {
			["absent"] = false, ["empty"] = "", ["broken"] = "{", ["a list of nothing"] = "3", ["without apps"] = "{}",
			["apps in words"] = '{"apps":"none"}', ["without this app"] = '{"apps":{}}',
			["silent on this app's size"] = '{"apps":{"ergotype":{"maximized":"yes"}}}',
		}
		for label, text in pairs(texts) do
			Double.with(nil, function(_, native)
				Reader.read_source = function(path)
					if path:match("apps%.manifest%.json$") then return text or nil end
					return original(path)
				end
				local ok, window = pcall(open, native, "ergotype")
				Reader.read_source = original
				helpers.assert_true(ok, label .. ": " .. tostring(window))
				helpers.assert_eq({ window.properties.default_width, window.properties.default_height }, { 800, 600 }, label)
				helpers.assert_eq(only_call(native, "window.set_size_request"), { 400, 300 }, label)
				helpers.assert_eq(#Double.calls(native, "window.maximize"), 0, label .. ": only true maximises")
			end)
		end
	end)

	helpers.it("opens one page channel, its own, before the page is loaded with a file origin", function()
		Double.with(nil, function(_, native)
			open(native, "metrics_typing")
			helpers.assert_eq(only_call(native, "ucm.register"), { "metrics_typing_bridge" })
			helpers.assert_eq(only_call(native, "ucm.connect"), { "metrics_typing_bridge" })
			local view = native.views[1]
			helpers.assert_true(rawequal(view.properties.user_content_manager, native.ucms[1]), "the view speaks through it")
			helpers.assert_eq(view.properties.visible, true)
			helpers.assert_eq(only_call(native, "view.load_html"), { "<html>metrics_typing</html>", "file:///" })
			helpers.assert_true(rawequal(only_call(native, "window.add")[1], view))
			helpers.assert_eq(Double.names(native), {
				"Gtk.Window", "window.set_size_request", "ucm.register", "ucm.connect", "WebKit2.WebView",
				"view.load_html", "window.add", "window.show_all", "window.present",
			})
			helpers.assert_eq(native.appearance, { "poll", "paint" }, "the desktop's appearance is read before the page is painted")
			helpers.assert_true(rawequal(native.painted.view, view))
			helpers.assert_true(rawequal(native.painted.lgi, native.lgi))
		end)
	end)

	helpers.it("keeps a window whose optional comforts are refused, and warns", function()
		for _, comfort in ipairs({ "window.set_size_request", "window.maximize" }) do
			Double.with(nil, function(_, native)
				native.on[comfort] = function() error("refused") end
				open(native, "layout_editor_window")
				helpers.assert_eq(#Double.logged(native, "warn"), 1, comfort .. " is reported")
				helpers.assert_eq(#Double.logged(native, "error"), 0)
			end)
		end
		for _, signal in ipairs({ "on_key_press_event", "on_load_changed" }) do
			Double.with(nil, function(_, native)
				local function refuse(object)
					setmetatable(object, { __newindex = function(self, key, value)
						if key == signal then error("refused") end
						rawset(self, key, value)
					end })
				end
				native.on["Gtk.Window"] = function() refuse(native.windows[1]) end
				native.on["WebKit2.WebView"] = function() refuse(native.views[1]) end
				open(native, "metrics_typing")
				helpers.assert_eq(#Double.logged(native, "warn"), 1, signal .. " is reported")
			end)
		end
	end)

end)

helpers.describe("the signals of a new window (Linux)", function()

	helpers.it("hands its keys to the daemon's handler, when there is one", function()
		Double.with(nil, function(manager, native)
			local window = open(native, "metrics_typing")
			helpers.assert_eq(window.on_key_press_event(window, "event"), false, "no handler: the key goes on")
			local seen
			manager.own_window_key = function(event) seen = event; return true end
			helpers.assert_eq(window.on_key_press_event(window, "event"), true)
			helpers.assert_eq(seen, "event")
			manager.own_window_key = function() return false end
			helpers.assert_eq(window.on_key_press_event(window, "event"), false)
		end)
	end)

	helpers.it("says how long the page took to load, once it is loaded", function()
		Double.with(nil, function(_, native)
			native.on["view.load_html"] = function() native.now = native.now + 40 end
			open(native, "metrics_typing")
			local view, before = native.views[1], #Double.logged(native, "info")
			for _, event in ipairs({ "STARTED", 0, "COMMITTED", 2 }) do view.on_load_changed(view, event) end
			helpers.assert_eq(#Double.logged(native, "info"), before, "not before it is loaded")
			for index, event in ipairs({ "FINISHED", 3 }) do
				view.on_load_changed(view, event)
				local lines = Double.logged(native, "info")
				helpers.assert_eq(#lines, before + index)
				helpers.assert_true(lines[#lines]:find(" 40 ms", 1, true) ~= nil, lines[#lines])
			end
		end)
	end)

end)

helpers.describe("a window whose construction is refused (Linux)", function()

	helpers.it("refuses a second window, a foreign bridge and a system without a toolkit", function()
		Double.with(nil, function(manager, native)
			open(native, "metrics_typing")
			local created, detail = manager._create_gtk_window("metrics_typing", "<html/>",
				{ bridge_name = "metrics_typing_bridge" })
			helpers.assert_eq({ created, detail }, { false, "native acquisition already owned" })
			helpers.assert_eq(#native.windows, 1)
			for label, bridge in pairs({ ["foreign"] = { bridge_name = "metrics_typing_bridge" }, ["none"] = false }) do
				created, detail = manager._create_gtk_window("ergotype", "<html/>", bridge or nil)
				helpers.assert_eq({ created, detail }, { false, "owned bridge unavailable" }, label)
				manager._destroy_gtk_window("ergotype")
			end
			helpers.assert_eq(#Double.calls(native, "ucm.register"), 1, "no channel opens for a foreign bridge")
			helpers.assert_eq(manager._create_gtk_window("unknown_app", "<html/>", {}), false)
			local named, failure = pcall(manager._app_title, "unknown_app")
			helpers.assert_eq(named, false)
			helpers.assert_true(failure:find("Unknown shared UI app: unknown_app", 1, true) ~= nil, failure)
		end)
		Double.with({ lgi = false }, function(manager)
			local created, detail = manager._create_gtk_window("ergotype", "<html/>", { bridge_name = "ergotype_bridge" })
			helpers.assert_eq({ created, detail }, { false, "GTK/WebKit unavailable" })
		end)
		Double.with(nil, function(manager, native)
			-- The display went away since the first start, whose toolkit stays loaded
			native.lgi.require = function() return { Display = { get_default = function() return nil end } } end
			manager.init()
			local created, detail = manager._create_gtk_window("ergotype", "<html/>", { bridge_name = "ergotype_bridge" })
			helpers.assert_eq({ created, detail }, { false, "GTK/WebKit unavailable" })
			helpers.assert_eq(#native.windows, 0)
		end)
	end)

	helpers.it("names the native step that refused and leaves nothing open", function()
		local function raise() error("private detail") end
		local function no() return false end
		local steps = {
			{ "Gtk.Window", raise, "native construction refused" },
			{ "Gtk.Window", no, "native acquisition revoked" },
			{ "ucm.register", raise, "bridge registration failed" },
			{ "ucm.register", no, "bridge registration failed" },
			{ "ucm.connect", raise, "bridge signal connection failed" },
			{ "ucm.connect", function() return "1" end, "bridge signal connection failed" },
			{ "ucm.connect", function() return 0 end, "bridge signal connection failed" },
			{ "WebKit2.WebView", raise, "native construction refused" },
			{ "WebKit2.WebView", no, "native acquisition revoked" },
			{ "view.load_html", raise, "native construction refused" },
			{ "window.add", raise, "native construction refused" },
			{ "window.present", raise, "native construction refused" },
		}
		for _, step in ipairs(steps) do
			Double.with(nil, function(manager, native)
				native.on[step[1]] = step[2]
				local created, detail = manager._create_gtk_window("ergotype", "<html/>", { bridge_name = "ergotype_bridge" })
				helpers.assert_eq({ created, detail }, { false, step[3] }, step[1])
				helpers.assert_eq(#Double.logged(native, "success"), 1, step[1] .. ": only the toolkit was announced")
				native.on = {}
				-- A window GTK never handed over leaves no owner; any other is retired
				if step[1] == "Gtk.Window" then
					helpers.assert_eq(manager._destroy_gtk_window("ergotype"), false, step[1] .. ": nothing to retire")
				end
			end)
		end
	end)

	helpers.it("accepts the first signal identity GObject gives", function()
		Double.with(nil, function(manager, native)
			helpers.assert_eq(manager._create_gtk_window("ergotype", "<html/>", { bridge_name = "ergotype_bridge" }), true)
			helpers.assert_eq(native.signals, 1)
		end)
	end)

	helpers.it("shows the page inside its window: an invisible view is a blank window", function()
		Double.with(nil, function(_, native)
			open(native, "ergotype")
			helpers.assert_eq(native.views[1].properties, { user_content_manager = native.ucms[1], visible = true })
		end)
	end)

	helpers.it("finds the pages from the driver root when it was loaded by a relative name", function()
		local file = assert(io.open(helpers.driver_root() .. "/core/ui/ui/webview_manager.lua", "r"))
		local source = file:read("*a")
		file:close()
		Double.with(nil, function(manager, native)
			manager.build_page_html("ergotype", "fr")
			for name, root in pairs({ ["@core/ui/ui/webview_manager.lua"] = ".", ["@/opt/driver/core/ui/ui/webview_manager.lua"] = "/opt/driver" }) do
				assert(loadstring(source, name))().build_page_html("ergotype", "fr")
				helpers.assert_eq(native.pages[#native.pages].root, root, name)
			end
			helpers.assert_eq(#native.pages, 3)
		end)
	end)

end)
