--- tests/unit/updater/ui/download_window/test_progress_window_lifecycle.lua

--- ==============================================================================
--- MODULE: Progress Window Lifecycle (macOS)
--- DESCRIPTION:
--- How the one progress window is created, filled before and after its page
--- loaded, reused by the next operation, focused, closed and reported closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.download_window.progress_window_world")

local with_window, text, texts = World.with_window, World.text, World.texts

helpers.describe("progress window: creation", function()
	helpers.it("creates the corner window over its bridge and queues until the page loads", function()
		with_window(function(Window, world, lines)
			helpers.assert_eq(Window.show({ kind = "ollama_model", model = "phi" }), true)
			local options = world.options
			helpers.assert_eq(world.geometry_asked, "download_window")
			helpers.assert_eq(world.bridge, "dl_bridge")
			helpers.assert_eq(options.frame, { x = 1600 - 520 - 10, y = 1000 - 300 - 10, w = 520, h = 300 })
			helpers.assert_eq(options.title, text("ollama.download_title"))
			helpers.assert_eq(options.style_masks, { "titled", "closable", "miniaturizable", "resizable",
				"nonactivating" })
			helpers.assert_eq(options.allow_new_windows, false)
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_true(options.usercontent == world.controllers[1])
			helpers.assert_eq(options.assets_dir,
				require("core.fs.engine.paths").shared("ui/download_window") .. "/")
			helpers.assert_true(options.is_current())
			helpers.assert_eq(world.view().scripts, {}, "nothing reaches a page that did not load")
			helpers.assert_eq(options.on_navigation("didReceiveRedirect"), true)
			helpers.assert_eq(world.view().scripts, {})
			helpers.assert_eq(options.on_navigation("didFinishNavigation"), true)
			helpers.assert_eq(world.sent(), {
				string.format('setKind("ollama_model","%s","%s",1)', text("ollama.download_title"),
					text("ollama.download_subtitle")),
				'setModel("phi")',
			})
			helpers.assert_eq(texts(lines, "start"), { "Showing progress UI (kind=ollama_model, mode=download)." })
			helpers.assert_eq(texts(lines, "success"),
				{ 'Progress UI shown (title="' .. text("ollama.download_title") .. '", reusing=false).' })
			helpers.assert_eq(texts(lines, "warn"), {})
			helpers.assert_eq(lines[1].tag, "download_window")
		end)
	end)

	for _, kind in ipairs({ { "mlx_install", "mlx.install", "bootstrap" }, { "ollama_install", "ollama.install",
		"bootstrap" }, { "mlx_model", "mlx.download", "download" } }) do
		helpers.it("names the " .. kind[1] .. " kind with its own words", function()
			with_window(function(_, world, lines)
				local sent = world.open(kind[1])
				helpers.assert_eq(sent[1], string.format('setKind("%s","%s","%s",1)', kind[1],
					text(kind[2] .. "_title"), text(kind[2] .. "_subtitle")))
				helpers.assert_eq(texts(lines, "start"),
					{ "Showing progress UI (kind=" .. kind[1] .. ", mode=" .. kind[3] .. ")." })
			end)
		end)
	end

	helpers.it("names the two keyboard kinds and takes a caller's title and subtitle", function()
		with_window(function(_, world)
			local sent = world.open("karabiner_install")
			helpers.assert_true(sent[1]:find(text("download_window.kind_karabiner_install"), 1, true) ~= nil)
			helpers.assert_true(sent[1]:find(text("karabiner.downloading"), 1, true) ~= nil)
		end)
		with_window(function(_, world)
			local sent = world.open("remap_runtime_install")
			helpers.assert_true(sent[1]:find(text("karabiner.install_progress.window_title"), 1, true) ~= nil)
			helpers.assert_true(sent[1]:find(text("karabiner.install_progress.subtitle"), 1, true) ~= nil)
		end)
		with_window(function(_, world)
			local sent = world.open("mlx_install", { title = "Title", subtitle = "Step" })
			helpers.assert_eq(sent, { 'setKind("mlx_install","Title","Step",1)' })
			helpers.assert_eq(world.options.title, "Title")
		end)
		with_window(function(_, world)
			local sent = world.open("mlx_install", { title = "", subtitle = 7 })
			helpers.assert_eq(sent[1], string.format('setKind("mlx_install","%s","%s",1)',
				text("mlx.install_title"), text("mlx.install_subtitle")))
		end)
	end)
end)

helpers.describe("progress window: refused kinds and model names", function()
	helpers.it("refuses a call without a known kind", function()
		with_window(function(Window, world, lines)
			for _, opts in ipairs({ false, "kind", {}, { kind = 7 }, { kind = "other" } }) do
				helpers.assert_eq(Window.show(opts or nil), false)
			end
			helpers.assert_eq(#texts(lines, "error"), 5)
			helpers.assert_eq(texts(lines, "error")[1], "M.show() requires opts.kind as valid preset.")
			helpers.assert_eq(Window.session_id(), 0)
			helpers.assert_eq(#world.views, 0)
		end)
	end)
end)

helpers.describe("progress window: what a new window receives", function()
	helpers.it("names the model from a table, a repository or nothing", function()
		for _, case in ipairs({ { { name = "a" }, "a" }, { { repo = "r" }, "r" }, { 7, "inconnu" },
			{ false, "inconnu" } }) do
			with_window(function(_, world)
				local sent = world.open("mlx_model", { model = case[1] or nil })
				helpers.assert_eq(sent[2], 'setModel("' .. case[2] .. '")')
			end)
		end
	end)

	helpers.it("escapes what it sends to the page", function()
		with_window(function(_, world)
			local sent = world.open("mlx_install", { title = 'a"b\\c', subtitle = "d\r\n\1e" })
			helpers.assert_eq(sent[1], 'setKind("mlx_install","a\\"b\\\\c","d\\u000d\\u000a\\u0001e",1)')
		end)
	end)
end)

helpers.describe("progress window: a window that cannot open", function()
	helpers.it("opens nothing without a geometry", function()
		with_window(function(Window, world, lines)
			world.no_geometry = true
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), false)
			helpers.assert_eq(texts(lines, "error"), {
				"No geometry for 'download_window' in apps.manifest.json — cannot place the window.",
				"Download window not opened — geometry unavailable.",
			})
			helpers.assert_eq({ #world.views, #world.controllers }, { 0, 0 })
			helpers.assert_eq(Window.is_active(), false)
		end)
	end)

	helpers.it("places the window on a default screen when the host names none", function()
		for _, screen in ipairs({ false, {} }) do
			with_window(function(Window, world)
				world.screen = screen or nil
				Window.show({ kind = "mlx_model" })
				helpers.assert_eq(world.options.frame, { x = 1920 - 530, y = 1080 - 310, w = 520, h = 300 })
			end)
		end
	end)

	for label, factory in pairs({
		nothing = function() return nil end,
		refused = function() return false end,
		another = function() return {} end,
		raised = function() error("factory failed") end,
		unpublished = function(options)
			options.on_webview_created({ delete = function() end })
			return nil
		end,
	}) do
		helpers.it("reports a window that could not be created (" .. label .. ")", function()
			with_window(function(Window, world, lines)
				world.factory = factory
				helpers.assert_eq(Window.show({ kind = "mlx_model" }), false)
				local failure = texts(lines, "error")[1]
				helpers.assert_eq(failure:sub(1, 41), "Download window webview creation failed: ")
				helpers.assert_eq(Window.is_active(), false)
				world.factory = nil
				helpers.assert_eq(Window.show({ kind = "mlx_model" }), true, "the next operation can open")
			end)
		end)
	end
end)

helpers.describe("progress window: a page that loads late", function()
	helpers.it("delivers the queue once the page answers without its event", function()
		with_window(function(Window, world, lines)
			Window.show({ kind = "mlx_install" })
			local follow = world.follow.options
			helpers.assert_true(world.follow.view == world.view())
			helpers.assert_eq(follow.waiting(), true)
			follow.on_loaded()
			helpers.assert_eq(#world.sent(), 1)
			helpers.assert_eq(follow.waiting(), false)
			helpers.assert_eq(texts(lines, "debug"), { "Window ready; flushing 1 commands (session=1)." })
		end)
	end)

	helpers.it("delivers at once when the page loaded during its creation", function()
		with_window(function(Window, world)
			world.factory = function(options)
				local created = { scripts = {}, delete = function() end }
				function created:evaluateJavaScript(code)
					self.scripts[#self.scripts + 1] = code
					return self
				end
				world.views[#world.views + 1] = created
				options.on_webview_created(created)
				options.on_navigation("didFinishNavigation")
				return created
			end
			helpers.assert_eq(Window.show({ kind = "mlx_install" }), true)
			helpers.assert_eq(#world.view().scripts, 1)
		end)
	end)

	helpers.it("says how many log lines the queue dropped", function()
		with_window(function(Window, world, lines)
			Window.show({ kind = "mlx_install" })
			for index = 1, 201 do Window.append_log("line " .. index) end
			world.options.on_navigation("didFinishNavigation")
			helpers.assert_eq(texts(lines, "warn"), { "Pending log tail truncated by 1 lines (session=1)." })
		end)
	end)

	helpers.it("sends nothing more of a flush whose window was replaced meanwhile", function()
		with_window(function(Window, world)
			Window.show({ kind = "ollama_model", model = "a" })
			local first = world.view()
			local evaluate = first.evaluateJavaScript
			first.evaluateJavaScript = function(self, code)
				evaluate(self, code)
				first.evaluateJavaScript = evaluate
				Window.show({ kind = "mlx_model", model = "b" })
				return self
			end
			world.options.on_navigation("didFinishNavigation")
			helpers.assert_true(#first.scripts >= 1)
			for index = 2, #first.scripts do
				helpers.assert_nil(first.scripts[index]:find('"a"', 1, true), first.scripts[index])
			end
		end)
	end)
end)

helpers.describe("progress window: the next operation", function()
	helpers.it("resets the loaded page and fills it again", function()
		with_window(function(Window, world, lines)
			world.open("ollama_model", { model = "a" })
			helpers.assert_eq(Window.show({ kind = "mlx_install" }), true)
			local sent = world.sent()
			helpers.assert_eq({ sent[1], sent[2] }, { "resetUI()", string.format('setKind("mlx_install","%s","%s",2)',
				text("mlx.install_title"), text("mlx.install_subtitle")) })
			helpers.assert_eq(#world.views, 1)
			helpers.assert_eq(Window.session_id(), 2)
			helpers.assert_true(texts(lines, "success")[2]:find("reusing=true", 1, true) ~= nil)
		end)
	end)

	helpers.it("drops the previous queue of a page that never loaded, without resetting it", function()
		with_window(function(Window, world)
			Window.show({ kind = "ollama_model", model = "a" })
			Window.show({ kind = "mlx_install", title = "T", subtitle = "S" })
			world.options.on_navigation("didFinishNavigation")
			local sent = world.sent()
			helpers.assert_eq(sent[1], 'setKind("mlx_install","T","S",2)')
			for _, code in ipairs(sent) do helpers.assert_nil(code:find("resetUI", 1, true), code) end
		end)
	end)

	helpers.it("refuses a new operation while a close has not committed", function()
		with_window(function(Window, world, lines)
			world.open("mlx_model")
			world.delete = function() error("busy") end
			helpers.assert_eq(Window.hide(), false)
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), false)
			local errors = texts(lines, "error")
			helpers.assert_eq(errors[#errors],
				"Progress UI show refused; native cleanup remains pending (session=1).")
		end)
	end)
end)
