--- tests/unit/layouts/ui/test_ergotype_lifecycle.lua

--- ==============================================================================
--- MODULE: Typing Trainer Window (macOS) — Lifecycle And Failures
--- DESCRIPTION:
--- The trainer keeps one window: every native refusal leaves it closed and
--- reopenable, a replaced window receives nothing, and each deferred step runs
--- only for the window that asked for it.
--- ==============================================================================

local helpers = require("tests.helpers")

local STUBBED = {
	"layouts.ui.ergotype",
	"layouts.engine.manager_bridge",
	"core.logger.engine.logger",
	"core.fs.engine.paths",
	"core.ui.ui.builder",
	"core.ui.adapters.webview_channel",
	"core.timing.engine.deferred_work",
	"core.timing.engine.timings",
	"layouts.engine.registry.emulation",
	"layouts.engine.registry.registry",
}

--- A recorded WebView.
--- @param world table
--- @return table view
local function new_view(world)
	local view = { scripts = {}, deleted = 0,
		evaluateJavaScript = function(self, js)
			if world.seen.refuse_script then error("page gone") end
			self.scripts[#self.scripts + 1] = js
		end,
		delete = function(self) self.deleted = self.deleted + 1 end,
	}
	world.views[#world.views + 1] = view
	return view
end

local function stub_native(world)
	package.loaded["core.ui.adapters.webview_channel"] = {
		new = function()
			if world.refuse_channel then return nil, "no channel" end
			local channel = { detached = 0, setCallback = function(self, callback)
				self.callback = callback
				if callback == nil then self.detached = self.detached + 1 end
				return self
			end }
			world.channels[#world.channels + 1] = channel
			return channel
		end,
		resizable_style = function() return 11 end,
	}
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function() if not world.no_geometry then return { width = 1, height = 1 } end end,
		get_app_frame = function(geometry) return { from = geometry } end,
		force_focus = function(view, minimized, lifecycle)
			world.focused_view, world.seen.minimized, world.focus_owner = view, minimized, lifecycle.is_current
			return world.focus_result
		end,
		show_webview = function(opts)
			world.opts = opts
			if world.no_window then return nil end
			local view = new_view(world)
			if opts.on_webview_created(view) ~= true then return nil end
			if world.fail_after_create then return nil end
			if world.answer_another then return new_view(world) end
			return view
		end,
	}
end

--- Runs `run` with the trainer over recorded native owners.
--- @param run function Receives the module and the world.
local function with_world(run)
	helpers.with_stub_scope(STUBBED, function()
		local world = { views = {}, channels = {}, deferred = {}, errors = 0, focus_result = true, seen = {},
			assets = "/shared/ui/ergotype" }
		local logger = helpers.make_logger_stub()
		world.lines = { start = 0, success = 0, info = 0, warn = 0 }
		for level in pairs(world.lines) do logger[level] = function() world.lines[level] = world.lines[level] + 1 end end
		logger.error = function() world.errors = world.errors + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(relative)
			world.seen.asked_path = relative
			return world.assets
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, callback, name)
			world.deferred[#world.deferred + 1] = { delay = delay, run = callback, name = name }
			return true
		end }
		package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
			return section == "ui" and key == "ui_handoff_ms" and 7 or 0
		end }
		package.loaded["layouts.engine.registry.emulation"] = { status = function()
			return world.status or { active = true, id = "ergopti" }
		end }
		package.loaded["layouts.engine.registry.registry"] = {
			studio_corpus = function(_, on_done)
				world.seen.corpus_done = on_done
			end,
			studio_corpus_text = function(payload, on_done)
				world.seen.text_path = payload.path
				on_done(true, "abc")
			end,
		}
		stub_native(world)
		-- The real bridge, keeping the collaborators the window hands it.
		local bridge = require("layouts.engine.manager_bridge")
		local handle_studio = bridge.handle_studio
		bridge.handle_studio = function(deps, ...)
			world.seen.deps = deps
			return handle_studio(deps, ...)
		end
		world.send = function(body) world.channels[#world.channels].callback({ body = body }) end
		world.scripts = function(index) return world.views[index or #world.views].scripts end
		run(require("layouts.ui.ergotype"), world)
	end)
end

--- Asserts a failed open left nothing behind and that the next one succeeds.
local function expect_recoverable(window, world, heal)
	helpers.assert_eq(window.open(), false)
	helpers.assert_nil(window.window(), "no window is kept")
	helpers.assert_eq(world.errors, 1, "the failure is reported")
	heal()
	helpers.assert_eq(window.open(), true, "a later open works")
end

helpers.describe("typing trainer window (macOS): refused opening", function()
	helpers.it("stays closed without its page folder", function()
		for _, assets in ipairs({ false, "" }) do
			with_world(function(window, world)
				world.assets = assets or nil
				expect_recoverable(window, world, function() world.assets = "/x" end)
				helpers.assert_eq(#world.channels, 1, "no channel was made for the refused open")
			end)
		end
	end)

	helpers.it("stays closed without its geometry or its channel", function()
		for _, refusal in ipairs({ "no_geometry", "refuse_channel" }) do
			with_world(function(window, world)
				world[refusal] = true
				expect_recoverable(window, world, function() world[refusal] = false end)
				helpers.assert_eq(#world.views, 1, refusal .. ": one window, from the second open")
			end)
		end
	end)

	helpers.it("releases the channel and the window of a refused native build", function()
		for _, refusal in ipairs({ "no_window", "fail_after_create", "answer_another" }) do
			with_world(function(window, world)
				world[refusal] = true
				expect_recoverable(window, world, function() world[refusal] = false end)
				helpers.assert_eq(world.channels[1].detached, 1, refusal .. ": the channel is detached")
				if refusal ~= "no_window" then
					helpers.assert_eq(world.views[1].deleted, 1, refusal .. ": the candidate is deleted")
				end
			end)
		end
	end)
end)

helpers.describe("typing trainer window (macOS): the open window", function()
	helpers.it("is built from the manifest geometry and dropped with its content", function()
		with_world(function(window, world)
			helpers.assert_eq(window.open(), true)
			helpers.assert_eq(world.seen.asked_path, "ui/ergotype")
			helpers.assert_eq(world.opts.assets_dir, "/shared/ui/ergotype/")
			helpers.assert_eq(world.opts.delete_on_close, true)
			helpers.assert_eq(world.opts.style_masks, 11)
			helpers.assert_eq(world.opts.frame.from.width, 1)
			helpers.assert_true(rawequal(world.opts.usercontent, world.channels[1]))
			helpers.assert_eq(world.opts.is_current(), true)
			helpers.assert_eq(world.opts.on_webview_created({}), false, "a second view is refused")
			helpers.assert_true(rawequal(window.window(), world.views[1]))
		end)
	end)

	helpers.it("answers a re-open with what the focus answered, on that exact window", function()
		with_world(function(window, world)
			window.open()
			helpers.assert_eq(window.open(), true)
			helpers.assert_true(rawequal(world.focused_view, world.views[1]))
			helpers.assert_eq(world.seen.minimized, false)
			local owner = world.focus_owner
			helpers.assert_eq(owner(), true)
			world.focus_result = false
			helpers.assert_eq(window.open(), false, "a refused focus is reported")
			window.close()
			helpers.assert_eq(owner(), false, "a closed window no longer owns the focus")
			helpers.assert_eq(world.opts.is_current(), false)
		end)
	end)

	helpers.it("closes once, deleting the window and detaching its channel", function()
		with_world(function(window, world)
			window.open()
			helpers.assert_eq(window.close(), true)
			helpers.assert_eq(window.close(), true, "closing twice is harmless")
			helpers.assert_eq(world.views[1].deleted, 1)
			helpers.assert_eq(world.channels[1].detached, 1)
			helpers.assert_nil(window.window())
		end)
	end)

	helpers.it("forgets a window the user closed, and only that one", function()
		with_world(function(window, world)
			window.open()
			local first_close = world.opts.on_close
			first_close()
			helpers.assert_nil(window.window())
			window.open()
			helpers.assert_eq(#world.views, 2, "a new window is built")
			first_close()
			helpers.assert_true(rawequal(window.window(), world.views[2]), "a late close spares the successor")
		end)
	end)
end)

helpers.describe("typing trainer window (macOS): deferred work and late callbacks", function()
	helpers.it("pushes initData after the handoff delay, to the navigated window only", function()
		with_world(function(window, world)
			window.open()
			local navigate = world.opts.on_navigation
			helpers.assert_eq(navigate("didStartNavigation"), true)
			helpers.assert_eq(#world.deferred, 0, "only a finished navigation counts")
			helpers.assert_eq(navigate("didFinishNavigation"), true)
			helpers.assert_eq(world.deferred[1].delay, 7)
			helpers.assert_eq(world.deferred[1].name, "ergotype.navigation")
			window.close()
			window.open()
			world.deferred[1].run()
			helpers.assert_eq(#world.scripts(2), 0, "the successor gets nothing from its predecessor")
			helpers.assert_eq(navigate("didFinishNavigation"), true)
			helpers.assert_eq(#world.deferred, 1, "a replaced window schedules nothing")
		end)
	end)

	helpers.it("ignores a message with no window behind it", function()
		with_world(function(window, world)
			window.open()
			local late = world.channels[1].callback
			window.close()
			window.open()
			late({ body = "ready" })
			late(nil)
			helpers.assert_eq(#world.scripts(1), 0)
			helpers.assert_eq(#world.scripts(2), 0)
			world.channels[2].callback(nil)
			helpers.assert_eq(#world.scripts(2), 0, "an empty message is no message")
		end)
	end)

	helpers.it("opens from its menu command once the menu has closed", function()
		with_world(function(window, world)
			window.menu_command()()
			helpers.assert_nil(window.window(), "not inside the menu callback")
			helpers.assert_eq(world.deferred[1].delay, 7)
			helpers.assert_eq(world.deferred[1].name, "ergotype.open")
			world.deferred[1].run()
			helpers.assert_true(window.window() ~= nil)
		end)
	end)
end)

helpers.describe("typing trainer window (macOS): corpus answers and refused pushes", function()
	helpers.it("drops a corpus that arrives after its window closed", function()
		with_world(function(window, world)
			window.open()
			world.send({ action = "studio_corpus", request = 1, id = "fr" })
			window.close()
			window.open()
			world.seen.corpus_done(true, "window.X=1")
			helpers.assert_eq(#world.scripts(1), 0)
			helpers.assert_eq(#world.scripts(2), 0)
		end)
	end)

	helpers.it("defers the corpus text read out of the page message", function()
		with_world(function(window, world)
			window.open()
			world.send({ action = "studio_corpus_text", request = 2, path = "fr/a.txt", sha256 = "00", bytes = 3 })
			helpers.assert_nil(world.seen.text_path, "nothing is read inside the message")
			helpers.assert_eq(world.deferred[1].name, "ergotype.read_corpus_text")
			helpers.assert_eq(world.deferred[1].delay, 0)
			world.deferred[1].run()
			helpers.assert_eq(world.seen.text_path, "fr/a.txt")
			helpers.assert_eq(#world.scripts(), 1)
		end)
	end)

	helpers.it("writes a refused corpus request in the log", function()
		with_world(function(window, world)
			window.open()
			local before = world.lines.warn
			world.send({ action = "studio_corpus_text", request = 0, path = "fr/a.txt" })
			helpers.assert_eq({ world.lines.warn - before, #world.deferred }, { 1, 0 })
		end)
	end)

	helpers.it("reports a page that refuses a push or a corpus script", function()
		with_world(function(window, world)
			window.open()
			world.seen.refuse_script = true
			world.send("ready")
			helpers.assert_eq(world.errors, 1, "the refused push")
			world.send({ action = "studio_corpus", request = 1, id = "fr" })
			local before = world.errors
			world.seen.corpus_done(true, "window.X=1")
			helpers.assert_true(world.errors - before >= 2, "the refused script and the refused answer")
		end)
	end)

	helpers.it("answers the corpus bridge whether each push reached the page", function()
		with_world(function(window, world)
			window.open()
			world.send({ action = "studio_corpus", request = 1, id = "fr" })
			local deps = world.seen.deps
			helpers.assert_eq(deps.push("f", { a = 1 }), true)
			helpers.assert_eq(world.scripts()[1], 'if(window.f)window.f({"a":1})')
			helpers.assert_eq(deps.run_script("window.X=1"), true)
			helpers.assert_eq(deps.push("f", { a = print }), false, "an unencodable payload")
			helpers.assert_eq(world.errors, 1)
			world.seen.refuse_script = true
			helpers.assert_eq(deps.push("f", {}), false)
			helpers.assert_eq(deps.run_script("y"), false)
			helpers.assert_eq(world.errors, 3)
			world.seen.refuse_script = false
			window.close()
			helpers.assert_eq(deps.push("f", {}), false, "a closed window")
			helpers.assert_eq(deps.run_script("z"), false)
			helpers.assert_eq(#world.scripts(1), 2)
			helpers.assert_eq(world.errors, 3, "a closed window is no failure")
		end)
	end)

	helpers.it("sends no layout for an emulation without an id", function()
		with_world(function(window, world)
			window.open()
			world.status = { active = true }
			world.send("ready")
			helpers.assert_contains(world.scripts()[1], '"layout":""')
		end)
	end)
end)

helpers.describe("typing trainer window (macOS): what the log says", function()
	helpers.it("pairs each opening and reports each close once, by the app or by the user", function()
		with_world(function(window, world)
			window.close()
			helpers.assert_eq(world.lines, { start = 0, success = 0, info = 0, warn = 0 }, "nothing was open")
			window.open()
			helpers.assert_eq(world.lines, { start = 1, success = 1, info = 0, warn = 0 })
			window.close()
			window.close()
			helpers.assert_eq(world.lines.info, 1)
			window.open()
			world.opts.on_close()
			world.opts.on_close()
			helpers.assert_eq(world.lines, { start = 2, success = 2, info = 2, warn = 0 })
		end)
	end)

	helpers.it("refuses an unknown message once, and none of a closed window's", function()
		with_world(function(window, world)
			window.open()
			local late = world.channels[1].callback
			for _, body in ipairs({ { action = "studio_save" }, "studio_corpus", {} }) do world.send(body) end
			helpers.assert_eq({ world.lines.warn, #world.scripts() }, { 3, 0 })
			window.close()
			late({ body = { action = "studio_save" } })
			helpers.assert_eq(world.lines.warn, 3)
		end)
	end)
end)
