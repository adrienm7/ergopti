--- tests/unit/menu/ui/shortcuts/test_keep_awake_library_ports_mut.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Library Window Lifecycle and Ports (macOS)
--- DESCRIPTION:
--- The window options, the bridge's admission of messages, the close paths and
--- every port menu/ui/keep_awake_library.lua hands the shared library host,
--- with each native double recording its arguments.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.small_modules_recorder_mut")

local MODULE = "menu.ui.keep_awake_library"
local LOG = "menu.ui.keep_awake_library"

--- The double of the capture actions, which also names the library store.
--- @param f table The fixture.
--- @param call function Records one port call.
--- @return table double
local function mode_doubles(f, call)
	return {
		library = function() return "library-store" end,
		vision = function()
			return {
				new_capture_path = function() return "/tmp/out.png" end,
				import_image = function(source, out, done)
					call("import_image", source, out)
					done(f.vision_answer, f.vision_reason)
				end,
			}
		end,
	}
end

--- The doubles of every module the window reads.
--- @param f table The fixture.
--- @param options table|nil
--- @param call function Records one port call.
--- @param logger table
--- @return table doubles Module name -> double.
local function module_doubles(f, options, call, logger)
	local mode = mode_doubles(f, call)
	return {
		["core.logger.engine.logger"] = logger,
		["core.fs.engine.paths"] = { shared = function(relative)
			if options and options.shared_missing then return nil end
			return "/shared/" .. relative
		end },
		["shortcuts.engine.keep_awake.library_host"] = {
			APP_ID = "keep_awake_library",
			BRIDGE = "hsKeepAwake",
			new = function(ports)
				local host = { ports = ports }
				host.on_message = function(body) f.messages[#f.messages + 1] = { host, body } end
				f.hosts[#f.hosts + 1] = host
				return host
			end,
		},
		["core.ui.ui.builder"] = {
			get_app_geometry = function(id)
				call("geometry", id)
				return f.geometry
			end,
			get_app_frame = function(geometry) return { from = geometry } end,
			force_focus = function(view, flag, opts) f.focus[#f.focus + 1] = { view, flag, opts } end,
			show_webview = function(opts)
				f.shows[#f.shows + 1] = opts
				return f.show(opts)
			end,
		},
		["core.ui.adapters.webview_channel"] = {
			new = function(name)
				call("channel", name)
				if f.refusal then return nil, f.refusal end
				local channel = { callbacks = {} }
				channel.setCallback = function(self, callback)
					self.callbacks[#self.callbacks + 1] = callback or "cleared"
					return self
				end
				f.channels[#f.channels + 1] = channel
				return channel
			end,
			resizable_style = function() return 11 end,
		},
		["core.i18n.engine.i18n"] = { get = function(key) return "T:" .. key end },
		["core.fs.adapters.file_system"] = {
			read_with_status = function(path)
				call("read", path)
				return f.read_body, f.read_status
			end,
			write = function(path, bytes)
				call("write", path, bytes)
				return f.written
			end,
			remove_exact = function(path) call("remove", path) end,
		},
		["core.ui.adapters.file_panel"] = {
			choose_file = function(title, kind)
				call("choose_file", title, kind)
				return f.chosen
			end,
			save_file = function(title, name)
				call("save_file", title, name)
				return "/saved/" .. name
			end,
		},
		["shortcuts.engine.actions.auto_click"] = mode,
		["shortcuts.engine.actions.ocr_capture"] = {
			select_region = function(callback) callback(f.region_path, f.region_reason) end,
		},
		["platform.system.screen_text_ports"] = { pointer_screen_scale = function()
			call("scale")
			return 2
		end },
	}
end

--- Gives the fixture its WebView double and the builder that creates one.
--- @param f table The fixture.
local function add_view_doubles(f)
	--- A WebView double.
	f.new_view = function()
		local view = { js = {}, deletes = 0 }
		view.evaluateJavaScript = function(self, js) self.js[#self.js + 1] = js end
		view.delete = function(self) self.deletes = self.deletes + 1 end
		f.views[#f.views + 1] = view
		return view
	end
	--- The default builder: creates the view, offers it, answers it.
	f.show = function(opts)
		local view = f.new_view()
		if opts.on_webview_created(view) ~= true then return nil end
		return view
	end
end

--- Runs a body over a fresh window module and its doubles.
--- @param options table|nil { shared_missing = true }
--- @param body function Receives (Window, fixture).
local function with_window(options, body)
	local logger, take = Recorder.logger()
	local f = { take = take, hosts = {}, shows = {}, channels = {}, views = {}, calls = {}, messages = {},
		focus = {}, geometry = { width = 700 } }
	local function call(...) f.calls[#f.calls + 1] = { ... } end

	add_view_doubles(f)
	Recorder.with_modules({ MODULE }, module_doubles(f, options, call, logger),
		function() body(require(MODULE), f) end)
end

--- Opens a window and returns its host ports.
local function ports_of(window, f)
	helpers.assert_eq(window.open(), true)
	f.calls = {}
	return f.hosts[#f.hosts].ports
end





-- ===============================
-- ===============================
-- ======= 1/ Lifecycle ==========
-- ===============================
-- ===============================

helpers.describe("keep-awake library window: opening", function()
	helpers.it("builds one window with its channel, frame and assets", function()
		with_window(nil, function(window, f)
			helpers.assert_eq(window.window(), nil)
			helpers.assert_eq(window.open(), true)
			helpers.assert_true(rawequal(window.window(), f.views[1]))
			helpers.assert_eq(f.calls, { { "channel", "hsKeepAwake" }, { "geometry", "keep_awake_library" } })
			local opts = f.shows[1]
			helpers.assert_eq(opts.delete_on_close, true)
			helpers.assert_eq(opts.frame, { from = { width = 700 } })
			helpers.assert_eq(opts.app_id, "keep_awake_library")
			helpers.assert_eq(opts.style_masks, 11)
			helpers.assert_true(rawequal(opts.usercontent, f.channels[1]))
			helpers.assert_eq(opts.assets_dir, "/shared/ui/keep_awake_library/")
			helpers.assert_eq(opts.on_navigation(), true)
			helpers.assert_eq(opts.is_current(), true)
			helpers.assert_eq(f.take(), { "info " .. LOG .. ": Anti-sleep library window opened." })
		end)
	end)

	helpers.it("uses the root folder when the shared assets are not found", function()
		with_window({ shared_missing = true }, function(window, f)
			window.open()
			helpers.assert_eq(f.shows[1].assets_dir, "/")
		end)
	end)

	helpers.it("focuses the open window instead of opening another", function()
		with_window(nil, function(window, f)
			window.open()
			helpers.assert_eq(window.open(), true)
			helpers.assert_eq(#f.shows, 1)
			helpers.assert_eq(#f.focus, 1)
			helpers.assert_true(rawequal(f.focus[1][1], f.views[1]))
			helpers.assert_eq(f.focus[1][2], false)
			helpers.assert_eq(f.focus[1][3].is_current(), true)
			f.hosts[1].ports.close()
			helpers.assert_eq(f.focus[1][3].is_current(), false)
		end)
	end)

	helpers.it("reports a refused channel", function()
		with_window(nil, function(window, f)
			f.refusal = "no webkit"
			helpers.assert_eq(window.open(), false)
			helpers.assert_eq(f.shows, {})
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. ": The library window channel could not be created: no webkit." })
		end)
	end)

	helpers.it("opens nothing without a geometry", function()
		with_window(nil, function(window, f)
			f.geometry = nil
			helpers.assert_eq(window.open(), false)
			helpers.assert_eq(f.shows, {})
		end)
	end)

	helpers.it("refuses a second view and keeps the first", function()
		with_window(nil, function(window, f)
			window.open()
			local other = f.new_view()
			helpers.assert_eq(f.shows[1].on_webview_created(other), false)
			helpers.assert_true(rawequal(window.window(), f.views[1]))
			helpers.assert_eq(#f.hosts, 1)
		end)
	end)
end)

helpers.describe("keep-awake library window: opening", function()
	helpers.it("is current only for the view it created", function()
		with_window(nil, function(window, f)
			local seen = {}
			f.show = function(opts)
				seen.before = opts.is_current()
				local view = f.new_view()
				opts.on_webview_created(view)
				seen.after = opts.is_current()
				return view
			end
			window.open()
			helpers.assert_eq(seen, { before = false, after = true })
		end)
	end)

	helpers.it("closes and reports a window the builder did not deliver", function()
		for _, case in ipairs({ "nothing", "no_view", "another" }) do
			with_window(nil, function(window, f)
				f.show = function(opts)
					if case == "nothing" then return nil end
					local view = f.new_view()
					opts.on_webview_created(view)
					if case == "no_view" then return nil end
					return f.new_view()
				end
				helpers.assert_eq(window.open(), false)
				helpers.assert_eq(window.window(), nil)
				helpers.assert_eq(f.take(), { "error " .. LOG .. ": The library window could not be created." })
				if case ~= "nothing" then
					helpers.assert_eq(f.views[1].deletes, 1)
					helpers.assert_eq(f.channels[1].callbacks[2], "cleared")
				end
			end)
		end
	end)
end)

helpers.describe("keep-awake library window: closing", function()
	helpers.it("deletes the view, clears the channel and can open again", function()
		with_window(nil, function(window, f)
			window.open()
			f.hosts[1].ports.close()
			helpers.assert_eq(window.window(), nil)
			helpers.assert_eq(f.views[1].deletes, 1)
			helpers.assert_eq(f.channels[1].callbacks[2], "cleared")
			f.hosts[1].ports.close()
			helpers.assert_eq(f.views[1].deletes, 1)
			helpers.assert_eq(window.open(), true)
			helpers.assert_eq(#f.shows, 2)
		end)
	end)

	helpers.it("forgets the window the user closed, never a newer one", function()
		with_window(nil, function(window, f)
			window.open()
			f.shows[1].on_close()
			helpers.assert_eq(window.window(), nil)
			window.open()
			f.shows[1].on_close()
			helpers.assert_true(rawequal(window.window(), f.views[2]))
		end)
	end)

	helpers.it("still closes when the native handles raise", function()
		with_window(nil, function(window, f)
			window.open()
			f.views[1].delete = function() error("stale view") end
			f.channels[1].setCallback = function() error("stale channel") end
			f.hosts[1].ports.close()
			helpers.assert_eq(window.window(), nil)
		end)
	end)
end)

helpers.describe("keep-awake library window: messages", function()
	helpers.it("hands the open window's table bodies to its host only", function()
		with_window(nil, function(window, f)
			local early
			f.show = function(opts)
				early = f.channels[#f.channels].callbacks[1]
				if #f.channels == 1 then early({ body = { action = "too-early" } }) end
				local view = f.new_view()
				opts.on_webview_created(view)
				return view
			end
			window.open()
			local bridge = f.channels[1].callbacks[1]
			bridge(nil)
			bridge({ body = "text" })
			bridge({ body = { action = "ready" } })
			helpers.assert_eq(#f.messages, 1)
			helpers.assert_true(rawequal(f.messages[1][1], f.hosts[1]))
			helpers.assert_eq(f.messages[1][2], { action = "ready" })
			f.hosts[1].ports.close()
			bridge({ body = { action = "stale" } })
			window.open()
			bridge({ body = { action = "stale" } })
			helpers.assert_eq(#f.messages, 1)
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Ports ============
-- =============================
-- =============================

helpers.describe("keep-awake library window: host ports", function()
	helpers.it("names the store, the platform and the translator", function()
		with_window(nil, function(window, f)
			local ports = ports_of(window, f)
			helpers.assert_eq(ports.library, "library-store")
			helpers.assert_eq(ports.os_name, "macos")
			helpers.assert_eq(ports.separator, "/")
			helpers.assert_eq(ports.translate("a.b"), "T:a.b")
		end)
	end)

	helpers.it("pushes a payload into its own page only", function()
		with_window(nil, function(window, f)
			local ports = ports_of(window, f)
			f.take()
			ports.push("onDoc", { ok = true })
			helpers.assert_eq(f.views[1].js, { 'if(window.onDoc) window.onDoc({"ok":true})' })
			ports.push("onDoc", { bad = function() end })
			helpers.assert_eq(#f.views[1].js, 1)
			helpers.assert_eq(f.take(), { "error " .. LOG .. ": Could not encode the onDoc library-window payload." })
			ports.close()
			ports.push("onDoc", { ok = true })
			window.open()
			ports.push("onDoc", { ok = true })
			helpers.assert_eq(#f.views[1].js, 1)
			helpers.assert_eq(f.views[2].js, {})
		end)
	end)

	helpers.it("adds the pointer's screen scale to a captured region only", function()
		with_window(nil, function(window, f)
			local ports = ports_of(window, f)
			local answers = {}
			local function keep(...) answers[#answers + 1] = { n = select("#", ...), ... } end
			f.region_path = "/tmp/region.png"
			ports.capture_region(keep)
			f.region_path, f.region_reason = nil, "cancelled"
			ports.capture_region(keep)
			helpers.assert_eq(answers, { { n = 3, "/tmp/region.png", nil, 2 }, { n = 3, nil, "cancelled", nil } })
			helpers.assert_eq(f.calls, { { "scale" } })
		end)
	end)

	helpers.it("converts a chosen image through the vision worker", function()
		with_window(nil, function(window, f)
			local ports = ports_of(window, f)
			local answers = {}
			local function keep(...) answers[#answers + 1] = { n = select("#", ...), ... } end
			ports.convert_image(keep)
			helpers.assert_eq(f.calls, { { "choose_file", "T:keepawake.library.import_image", "images" } })
			f.chosen, f.vision_answer = "/pictures/a.heic", true
			ports.convert_image(keep)
			f.vision_answer, f.vision_reason = nil, "unreadable"
			ports.convert_image(keep)
			helpers.assert_eq(f.calls[3], { "import_image", "/pictures/a.heic", "/tmp/out.png" })
			helpers.assert_eq(answers, { { n = 2, nil, "cancelled" }, { n = 1, "/tmp/out.png" },
				{ n = 2, nil, "unreadable" } })
		end)
	end)

	helpers.it("opens the native save and open panels", function()
		with_window(nil, function(window, f)
			local ports = ports_of(window, f)
			f.chosen = "/in.json"
			helpers.assert_eq(ports.save_path("p.json"), "/saved/p.json")
			helpers.assert_eq(ports.open_path(), "/in.json")
			helpers.assert_eq(f.calls, { { "save_file", "T:keepawake.library.export", "p.json" },
				{ "choose_file", "T:keepawake.library.import", "preset" } })
		end)
	end)
end)

helpers.describe("keep-awake library window: host ports", function()
	helpers.it("reads, writes and removes through the file adapter", function()
		with_window(nil, function(window, f)
			local ports = ports_of(window, f)
			f.read_body, f.read_status = "content", "ok"
			helpers.assert_eq(ports.read_file("/a"), "content")
			f.read_status = "unreadable"
			helpers.assert_eq(ports.read_file("/b"), nil)
			f.written = true
			helpers.assert_eq(ports.write_file("/c", "bytes"), true)
			f.written = "partial"
			helpers.assert_eq(ports.write_file("/d", "bytes"), false)
			ports.remove_file("/e")
			helpers.assert_eq(f.calls, { { "read", "/a" }, { "read", "/b" }, { "write", "/c", "bytes" },
				{ "write", "/d", "bytes" }, { "remove", "/e" } })
		end)
	end)
end)
