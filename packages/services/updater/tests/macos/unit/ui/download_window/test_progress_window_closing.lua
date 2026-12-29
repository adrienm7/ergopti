--- tests/unit/updater/ui/download_window/test_progress_window_closing.lua

--- ==============================================================================
--- MODULE: Progress Window Closing And Page Messages (macOS)
--- DESCRIPTION:
--- Focus, programmatic and native close, what a refused release retains, and
--- each button of the page: cancel, resolve, retry, terminal and expand.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.download_window.progress_window_world")

local with_window, texts = World.with_window, World.texts

--- Every caller callback, recording its call.
local function callbacks()
	local calls = {}
	local opts = {}
	for _, name in ipairs({ "on_abort", "on_cancel", "on_resolve", "on_retry_start", "on_retry" }) do
		opts[name] = function() calls[#calls + 1] = name end
	end
	return opts, calls
end

helpers.describe("progress window: focus and close", function()
	helpers.it("shows and focuses the active window only", function()
		with_window(function(Window, world)
			helpers.assert_eq(Window.focus(), false)
			world.open("mlx_model")
			helpers.assert_eq(Window.focus(), true)
			helpers.assert_eq({ world.view().shows, world.focused }, { 1, 1 })
			helpers.assert_true(world.own_asked == world.view())
		end)
	end)

	for label, during in pairs({
		closed_on_show = function(Window, world) world.on_show = function() Window.hide() end end,
		replaced_on_show = function(Window, world)
			world.on_show = function() Window.show({ kind = "mlx_install" }) end
		end,
		closed_on_lookup = function(Window, world) world.on_own = function() Window.hide() end end,
		replaced_on_lookup = function(Window, world)
			world.on_own = function() Window.show({ kind = "mlx_install" }) end
		end,
	}) do
		helpers.it("focuses nothing for a window that changed (" .. label .. ")", function()
			with_window(function(Window, world)
				world.open("mlx_model")
				during(Window, world)
				helpers.assert_eq(Window.focus(), false)
				helpers.assert_eq(world.focused, 0)
			end)
		end)
	end

	helpers.it("focuses a view that exposes no native window", function()
		with_window(function(Window, world)
			world.open("mlx_model")
			world.view().hswindow = nil
			helpers.assert_eq(Window.focus(), true)
			helpers.assert_eq(world.focused, 0)
		end)
	end)
end)

helpers.describe("progress window: programmatic close", function()
	helpers.it("deletes the window and releases its controller once", function()
		with_window(function(Window, world)
			world.open("mlx_model")
			local first = world.view()
			helpers.assert_eq(Window.is_active(), true)
			helpers.assert_eq(Window.hide(), true)
			helpers.assert_eq({ first.deletes, Window.is_active() }, { 1, false })
			helpers.assert_nil(world.controllers[1].fn)
			helpers.assert_eq(Window.hide(), true)
			helpers.assert_eq(first.deletes, 1)
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), true)
			helpers.assert_eq(#world.views, 2)
		end)
	end)

	helpers.it("refuses a view without a delete method and keeps it", function()
		with_window(function(Window, world, lines)
			world.open("mlx_model")
			world.view().delete = nil
			helpers.assert_eq(Window.hide(), false)
			helpers.assert_eq(texts(lines, "error"),
				{ "Download window close refused; owned WebView has no delete method." })
			helpers.assert_eq(Window.hide(), false, "a second close is tried again, not swallowed")
			helpers.assert_eq(#texts(lines, "error"), 2)
		end)
	end)

	helpers.it("keeps a window or controller that refused its release for a later close", function()
		with_window(function(Window, world, lines)
			world.open("mlx_model")
			world.delete = function() error("busy") end
			helpers.assert_eq(Window.hide(), false)
			helpers.assert_true(texts(lines, "error")[1]:find(
				"Download window close did not commit; exact WebView retained: ", 1, true) == 1)
			world.delete = nil
			world.release = function(fn) if not fn then error("held") end end
			helpers.assert_eq(Window.hide(), false)
			helpers.assert_true(texts(lines, "error")[2]:find(
				"Download window controller release did not commit; exact controller retained: ", 1, true) == 1)
			world.release = nil
			helpers.assert_eq(Window.hide(), true)
			helpers.assert_nil(world.controllers[1].fn)
		end)
	end)

	helpers.it("ignores a close requested while it is closing", function()
		with_window(function(Window, world)
			world.open("mlx_model")
			local nested
			world.delete = function() nested = Window.hide() end
			helpers.assert_eq(Window.hide(), true)
			helpers.assert_eq(nested, false)
		end)
	end)
end)

helpers.describe("progress window: a close by the user", function()
	helpers.it("aborts and cancels once when the user closes the window", function()
		with_window(function(Window, world, lines)
			local opts, calls = callbacks()
			world.open("mlx_model", opts)
			local first = world.view()
			world.options.on_close()
			world.options.on_close()
			helpers.assert_eq(calls, { "on_abort", "on_cancel" })
			helpers.assert_eq(first.deletes, 0, "the native side already closes it")
			helpers.assert_eq(Window.is_active(), false)
			helpers.assert_eq(world.options.is_current(), false)
			local debug_lines = texts(lines, "debug")
			helpers.assert_eq(debug_lines[#debug_lines], "Native window closed (session=1).")
		end)
	end)

	helpers.it("cancels nothing when the driver itself closes the window", function()
		with_window(function(Window, world)
			local opts, calls = callbacks()
			world.open("mlx_model", opts)
			world.delete = function() world.options.on_close() end
			helpers.assert_eq(Window.hide(), true)
			helpers.assert_eq(calls, {})
		end)
	end)

	helpers.it("forgets the previous callbacks once hidden", function()
		with_window(function(Window, world)
			local opts, calls = callbacks()
			world.open("mlx_model", opts)
			Window.hide()
			world.open("mlx_model")
			world.message("cancel")
			world.message("resolve")
			world.message("retry")
			helpers.assert_eq(calls, {})
		end)
	end)
end)

helpers.describe("progress window: the page's buttons", function()
	helpers.it("routes cancel, resolve and retry to the operation's callbacks", function()
		with_window(function(_, world, lines)
			local opts, calls = callbacks()
			world.open("mlx_model", opts)
			world.message("cancel")
			world.message("resolve")
			world.message("retry")
			world.message("unknown")
			helpers.assert_eq(calls, { "on_abort", "on_cancel", "on_resolve", "on_retry_start", "on_retry" })
			helpers.assert_eq(#world.terminal, 0)
			helpers.assert_eq(texts(lines, "error"), {})
		end)
	end)

	helpers.it("ignores another operation's, a retired window's and a malformed message", function()
		with_window(function(Window, world, lines)
			local opts, calls = callbacks()
			world.open("mlx_model", opts)
			local receive = world.controllers[1].fn
			world.message("cancel", 7)
			receive("text")
			receive({ body = "text" })
			helpers.assert_eq(calls, {})
			local debug_lines = texts(lines, "debug")
			helpers.assert_eq(debug_lines[#debug_lines],
				"Discarding unowned operation bridge callback (session=1).")
			Window.hide()
			receive({ body = { action = "cancel", session = 1 } })
			debug_lines = texts(lines, "debug")
			helpers.assert_eq(debug_lines[#debug_lines], "Discarding retired window bridge callback.")
			helpers.assert_eq(calls, {})
		end)
	end)

	helpers.it("opens a terminal on the model's command", function()
		with_window(function(_, world, lines)
			world.open("ollama_model", { model = "phi" })
			world.message("terminal")
			local source = world.terminal[1].source
			helpers.assert_true(source:find('tell application "Terminal"', 1, true) == 1, source)
			helpers.assert_true(source:find("ollama pull 'phi'", 1, true) ~= nil, source)
			helpers.assert_true(source:find("activate", 1, true) ~= nil)
			world.terminal[1].done(true)
			helpers.assert_eq(texts(lines, "error"), {})
			world.terminal[1].done(false)
			helpers.assert_eq(texts(lines, "error"), { "Terminal AppleScript failed after launch." })
		end)
	end)

	helpers.it("uses the caller's command, the install log, or an empty model", function()
		with_window(function(_, world)
			world.open("mlx_model", { terminal_cmd = "tail -f /tmp/x" })
			world.message("terminal")
			helpers.assert_true(world.terminal[1].source:find("tail -f /tmp/x", 1, true) ~= nil)
		end)
		with_window(function(_, world, lines)
			world.open("mlx_install")
			world.terminal_start = false
			world.message("terminal")
			helpers.assert_true(world.terminal[1].source:find("tail -f '", 1, true) ~= nil)
			helpers.assert_eq(texts(lines, "error"), { "Terminal AppleScript could not start." })
		end)
		with_window(function(Window, world)
			world.open("mlx_model")
			Window._terminal_cmd, Window._current_model = nil, nil
			world.message("terminal")
			helpers.assert_true(world.terminal[1].source:find("ollama pull ''", 1, true) ~= nil,
				world.terminal[1].source)
		end)
	end)
end)

helpers.describe("progress window: the expand button", function()
	helpers.it("grows the window to half the screen, keeping its bottom edge", function()
		with_window(function(_, world)
			world.open("mlx_model")
			world.message("expand")
			helpers.assert_eq(world.view().moved, { x = 100, y = 800 - 500, w = 520, h = 500 })
		end)
	end)

	helpers.it("never shrinks a window already as tall, and expands on a default screen", function()
		with_window(function(_, world)
			world.open("mlx_model")
			world.view().geometry.h = 500
			world.message("expand")
			helpers.assert_nil(world.view().moved)
		end)
		for _, screen in ipairs({ false, {}, { frame = function() return {} end } }) do
			with_window(function(_, world)
				world.open("mlx_model")
				world.screen = screen or nil
				world.message("expand")
				helpers.assert_eq(world.view().moved.h, 540)
			end)
		end
	end)
end)
