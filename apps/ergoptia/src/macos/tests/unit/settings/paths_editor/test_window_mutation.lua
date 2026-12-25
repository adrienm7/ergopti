--- tests/unit/settings/paths_editor/test_window_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Window Guards
--- DESCRIPTION:
--- The window lifecycle of settings/ui/menu/paths.lua over recording ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.settings.paths_editor_ports")

local with_editor = Ports.with_editor
local messages = Ports.messages
local opened = Ports.opened
local send = Ports.send
local step = Ports.step





-- =================================
-- =================================
-- ======= 1/ Window Opening =======
-- =================================
-- =================================

local function register_window_creation()
	helpers.it("creates the shared page with the manifest geometry", function()
		with_editor(nil, function(editor, world)
			helpers.assert_eq(editor.init("/base/", world.reload), true)
			helpers.assert_eq(editor.editor_window(), nil)
			helpers.assert_eq(editor.close_editor(), true)
			helpers.assert_eq(editor.open_editor(), true)
			helpers.assert_eq(world.bridge_name, "hsPaths")
			helpers.assert_eq(world.geometry_id, "paths_editor")
			local options = world.shown[1]
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.frame, { x = 1, y = 2, w = 620, h = 378 })
			helpers.assert_eq(options.app_id, "paths_editor")
			helpers.assert_eq(options.style_masks, 112)
			helpers.assert_true(options.usercontent == world.bridges[1])
			helpers.assert_eq(options.assets_dir, "/shared/ui/paths_editor/")
			helpers.assert_eq(options.is_current(), true)
			helpers.assert_true(editor.editor_window() == world.views[1])
		end)
	end)

	helpers.it("keeps a bare slash when the shared tree has no editor", function()
		with_editor({ shared_missing = true }, function(editor, world)
			opened(editor, world)
			helpers.assert_eq(world.shown[1].assets_dir, "/")
		end)
	end)

	helpers.it("clamps the geometry to the screen and survives a missing one", function()
		local cases = {
			{ screen = { w = 800, h = 1000 }, w = 440, h = 350 },
			{ screen = false, w = 620, h = 280, geometry = { width = 900, height = 480 }, wide = 792 },
			{ screen = "frameless", w = 620, h = 280, geometry = { width = 900, height = 480 }, wide = 792 },
			{ screen = { h = 2000 }, w = 792, h = 480, geometry = { width = 900, height = 480 } },
		}
		for _, case in ipairs(cases) do
			with_editor(nil, function(editor, world)
				world.screen = case.screen
				if case.geometry then world.geometry = case.geometry end
				opened(editor, world)
				helpers.assert_eq(world.shown[1].frame.w, case.wide or case.w)
				helpers.assert_eq(world.shown[1].frame.h, case.h)
			end)
		end
	end)

	helpers.it("uses the standard mask values when the native table lacks them", function()
		with_editor(nil, function(editor, world)
			_G.hs.webview.windowMasks.titled = nil
			_G.hs.webview.windowMasks.closable = nil
			_G.hs.webview.windowMasks.resizable = nil
			opened(editor, world)
			helpers.assert_eq(world.shown[1].style_masks, 11)
		end)
	end)
end

local function register_window_refusals()
	helpers.it("fails closed on a missing bridge, geometry or window", function()
		local cases = {
			{ function(w) w.no_bridge = true end, "Failed to create webview usercontent bridge.", 0 },
			{ function(w) w.bridge_raises = true end, "Failed to create webview usercontent bridge.", 0 },
			{ function(w) w.geometry = nil end, nil, 0 },
			{ function(w) w.show = function() return nil end end, "Paths editor webview could not be created.", 1 },
			{ function(w) w.show = function(options)
				options.on_webview_created(w.new_view())
				return {}
			end end, "Paths editor webview could not be created.", 1 },
			{ function(w) w.show = function(options)
				local view = w.new_view()
				options.on_webview_created(view)
				options.on_close()
				return view
			end end, "Paths editor webview could not be created.", 1 },
		}
		for _, case in ipairs(cases) do
			with_editor(nil, function(editor, world)
				case[1](world)
				editor.init("/base/", world.reload)
				world.lines = {}
				helpers.assert_eq(editor.open_editor(), false)
				helpers.assert_eq(messages(world, "error"), { case[2] })
				helpers.assert_eq(#world.shown, case[3])
				helpers.assert_eq(editor.editor_window(), nil)
				for _, bridge in ipairs(world.bridges) do helpers.assert_eq(bridge.released, 1) end
			end)
		end
	end)

	helpers.it("logs a raising factory and releases what it built", function()
		with_editor(nil, function(editor, world)
			world.show = function(options)
				options.on_webview_created(world.new_view())
				error("factory exploded")
			end
			editor.init("/base/", world.reload)
			helpers.assert_eq(editor.open_editor(), false)
			local errors = messages(world, "error")
			helpers.assert_true(errors[1]:find("^Paths editor open failed: ") ~= nil, errors[1])
			helpers.assert_true(errors[1]:find("factory exploded", 1, true) ~= nil, errors[1])
			helpers.assert_eq(errors[1]:sub(-1), ".")
			helpers.assert_eq(world.views[1].deletes, 1)
			helpers.assert_eq(world.bridges[1].released, 1)
			world.show = nil
			helpers.assert_eq(editor.open_editor(), true, "the opening guard is released")
		end)
	end)

	helpers.it("reports a UI builder that cannot load", function()
		with_editor(nil, function(editor, world)
			editor.init("/base/", world.reload)
			world.lines = {}
			local preload = package.preload["core.ui.ui.builder"]
			package.preload["core.ui.ui.builder"] = function() error("builder broke") end
			package.loaded["core.ui.ui.builder"] = nil
			local ok, result = pcall(editor.open_editor)
			package.preload["core.ui.ui.builder"] = preload
			helpers.assert_eq({ ok, result }, { true, false })
			helpers.assert_eq(messages(world, "error"), { "Failed to load ui_builder module." })
		end)
	end)
end

local function register_window_reuse()
	helpers.it("accepts a window only once per open and only for this bridge", function()
		with_editor(nil, function(editor, world)
			local answers = {}
			world.show = function(options)
				local view = world.new_view()
				answers[1] = options.on_webview_created(view)
				answers[2] = options.on_webview_created(world.new_view())
				return view
			end
			opened(editor, world)
			helpers.assert_eq(answers, { true, false })
			world.shown[1].on_close()
			helpers.assert_eq(world.shown[1].on_webview_created(world.new_view()), false,
				"a released bridge admits no window")
			helpers.assert_eq(editor.editor_window(), nil)
		end)
	end)

	helpers.it("focuses the existing window while it stays current", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			helpers.assert_eq(editor.open_editor(), true)
			helpers.assert_eq(#world.shown, 1)
			local focus = world.focuses[1]
			helpers.assert_true(focus.view == world.views[1])
			helpers.assert_eq(focus.flag, false)
			helpers.assert_eq(focus.options.is_current(), true)
			helpers.assert_eq(editor.close_editor(), true)
			helpers.assert_eq(focus.options.is_current(), false)
			helpers.assert_eq(world.shown[1].is_current(), false)
		end)
	end)

	helpers.it("replaces a window that never committed", function()
		with_editor(nil, function(editor, world)
			local nested
			world.show = function(options)
				local view = world.new_view()
				options.on_webview_created(view)
				if nested == nil then
					nested = editor.open_editor()
				end
				return view
			end
			opened(editor, world)
			helpers.assert_eq(nested, false, "a reentrant open is refused")
			helpers.assert_eq(#world.shown, 1)
		end)
	end)

	helpers.it("ignores a late native close of a previous window", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			local first = world.shown[1]
			editor.close_editor()
			helpers.assert_eq(editor.open_editor(), true)
			first.on_close()
			helpers.assert_true(editor.editor_window() == world.views[2])
			helpers.assert_eq(world.views[2].deletes, 0)
			helpers.assert_eq(first.is_current(), false)
		end)
	end)

	helpers.it("releases the bridge when the user closes the window", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.shown[1].on_close()
			helpers.assert_eq(editor.editor_window(), nil)
			helpers.assert_eq(world.views[1].deletes, 0, "the native window is already gone")
			helpers.assert_eq(world.bridges[1].released, 1)
		end)
	end)
end

helpers.describe("paths editor window", function()
	register_window_creation()
	register_window_refusals()
	register_window_reuse()
end)

local function register_stale_window()
	helpers.it("is current only for the window it created", function()
		with_editor(nil, function(editor, world)
			local early
			world.show = function(options)
				early = options.is_current()
				local view = world.new_view()
				options.on_webview_created(view)
				return view
			end
			opened(editor, world)
			helpers.assert_eq(early, false, "no window is current before it exists")
		end)
	end)

	helpers.it("lets an old focus or navigation touch no successor", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			editor.open_editor()
			local focus, navigate = world.focuses[1], world.shown[1].on_navigation
			editor.close_editor()
			editor.open_editor()
			helpers.assert_eq(focus.options.is_current(), false)
			world.lines = {}
			helpers.assert_eq(navigate("didFinishNavigation"), true)
			helpers.assert_eq(world.deferred, {})
			helpers.assert_eq(world.lines, {})
		end)
	end)

	helpers.it("runs nothing scheduled by a closed window", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "browse" })
			editor.close_editor()
			world.lines = {}
			step(world)
			helpers.assert_eq(world.lines, {})
			helpers.assert_eq(world.pickers, {})
		end)
	end)

	helpers.it("reports a schedule refused while the window is still being built", function()
		with_editor(nil, function(editor, world)
			world.defer_result = false
			world.show = function(options)
				local view = world.new_view()
				options.on_webview_created(view)
				options.on_navigation("didFinishNavigation")
				return view
			end
			editor.init("/base/", world.reload)
			editor.open_editor()
			helpers.assert_eq(messages(world, "error"),
				{ "Paths editor delivery scheduling refused; repeats suppressed for this window." })
		end)
	end)

	helpers.it("answers closed while the bridge of a gone window is released", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			local during
			local bridge = world.bridges[1]
			local release = bridge.setCallback
			bridge.setCallback = function(self, callback)
				if callback == nil then during = editor.close_editor() end
				return release(self, callback)
			end
			helpers.assert_eq(editor.close_editor(), true)
			helpers.assert_eq(during, true)
		end)
	end)
end

helpers.describe("paths editor stale window", function()
	register_stale_window()
end)





-- =================================
-- =================================
-- ======= 2/ Window Closing =======
-- =================================
-- =================================

local function register_close()
	helpers.it("deletes the window and releases the bridge once", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			helpers.assert_eq(editor.close_editor(), true)
			helpers.assert_eq(world.views[1].deletes, 1)
			helpers.assert_eq(world.bridges[1].released, 1)
			helpers.assert_eq(editor.editor_window(), nil)
			helpers.assert_eq(editor.close_editor(), true)
			helpers.assert_eq(world.views[1].deletes, 1)
			helpers.assert_eq(world.lines, {})
		end)
	end)

	helpers.it("retains the window when the native delete does not commit", function()
		for _, mode in ipairs({ "raise", "false" }) do
			with_editor(nil, function(editor, world)
				opened(editor, world)
				if mode == "raise" then world.delete_raises = true else world.delete_result = false end
				helpers.assert_eq(editor.close_editor(), false)
				helpers.assert_true(editor.editor_window() == world.views[1])
				helpers.assert_eq(world.bridges[1].released, 0)
				local errors = messages(world, "error")
				helpers.assert_true(errors[1]:find("^Paths editor close did not commit; exact WebView retained: ") ~= nil,
					errors[1])
				helpers.assert_eq(errors[1]:sub(-1), ".")
				helpers.assert_eq(editor.open_editor(), false, "a retained uncommitted window blocks reopening")
				helpers.assert_eq(#world.shown, 1)
				helpers.assert_eq(world.views[1].deletes, 2, "one retry, no second cleanup")
				world.delete_raises, world.delete_result = false, nil
				helpers.assert_eq(editor.open_editor(), true)
				helpers.assert_eq(#world.shown, 2)
			end)
		end
	end)

	helpers.it("retains the bridge when its release does not commit", function()
		for _, mode in ipairs({ "raise", "other" }) do
			with_editor(nil, function(editor, world)
				opened(editor, world)
				if mode == "raise" then world.release_raises = true else world.release_result = {} end
				helpers.assert_eq(editor.close_editor(), false)
				local errors = messages(world, "error")
				helpers.assert_true(errors[1]:find("^Paths editor callback cleanup remains pending: ") ~= nil, errors[1])
				helpers.assert_eq(errors[1]:sub(-1), ".")
				helpers.assert_eq(editor.open_editor(), false)
				helpers.assert_eq(world.bridges[1].released, 2, "one retry, no second cleanup")
				helpers.assert_eq(#world.shown, 1)
				world.release_raises, world.release_result = false, nil
				helpers.assert_eq(editor.open_editor(), true)
				helpers.assert_eq(world.bridges[1].released, 3)
				helpers.assert_eq(#world.bridges, 2)
			end)
		end
	end)

	helpers.it("refuses reentrant opens and closes while closing", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			local during
			world.on_delete = function()
				during = { editor.close_editor(), editor.open_editor() }
				world.shown[1].on_close()
			end
			helpers.assert_eq(editor.close_editor(), true)
			helpers.assert_eq(during, { false, false })
			helpers.assert_eq(world.bridges[1].released, 1)
			helpers.assert_eq(#world.shown, 1)
		end)
	end)
end

helpers.describe("paths editor close", function()
	register_close()
end)
