--- tests/unit/updater/ui/download_window/test_progress_window_reentry.lua

--- ==============================================================================
--- MODULE: Progress Window Reentrant Callbacks (macOS)
--- DESCRIPTION:
--- Creation callbacks that close or replace the window while it is built, focus
--- over a window that changed, the callbacks' log labels and stray messages.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.download_window.progress_window_world")

local with_window, texts = World.with_window, World.texts

--- A view a custom factory can publish.
local function bare_view()
	return { evaluateJavaScript = function(self) return self end, delete = function() end }
end

helpers.describe("progress window: creation callbacks", function()
	helpers.it("fails a creation whose window the user closed meanwhile", function()
		with_window(function(Window, world)
			world.factory = function(options)
				local created = bare_view()
				options.on_webview_created(created)
				options.on_close()
				return created
			end
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), false)
			helpers.assert_eq(Window.is_active(), false)
		end)
	end)

	helpers.it("admits one view, and none from a replaced creation", function()
		with_window(function(Window, world)
			local answers = {}
			world.factory = function(options)
				local created = bare_view()
				answers[#answers + 1] = options.on_webview_created(created)
				answers[#answers + 1] = options.on_webview_created(bare_view())
				return created
			end
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), true)
			local first = world.options
			Window.hide()
			helpers.assert_eq(first.on_webview_created(bare_view()), false)
			helpers.assert_eq(answers, { true, false })
			helpers.assert_eq(Window.is_active(), false)
		end)
	end)

	helpers.it("leaves a newer window open when an older creation fails", function()
		with_window(function(Window, world)
			world.factory = function()
				world.factory = nil
				Window.hide()
				assert(Window.show({ kind = "mlx_install" }))
				return nil
			end
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), false)
			helpers.assert_eq(Window.is_active(), true)
		end)
	end)

	helpers.it("closes before any window, and after a creation that had no controller", function()
		with_window(function(Window, world, lines)
			helpers.assert_eq(Window.hide(), true)
			local new = hs.webview.usercontent.new
			hs.webview.usercontent.new = function() error("no controller") end
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), false)
			hs.webview.usercontent.new = new
			helpers.assert_eq(#texts(lines, "error"), 1, "only the refused creation")
			helpers.assert_eq(Window.show({ kind = "mlx_model" }), true)
			helpers.assert_eq(#world.views, 1)
		end)
	end)
end)

helpers.describe("progress window: focus over a changed window", function()
	for label, hook in pairs({ show = "on_show", lookup = "on_own" }) do
		for change, apply in pairs({
			closed = function(Window) Window.hide() end,
			replaced = function(Window) Window.show({ kind = "mlx_install" }) end,
		}) do
			helpers.it("answers false when " .. change .. " during the " .. label, function()
				with_window(function(Window, world)
					world.open("mlx_model")
					if hook == "on_show" then world.view().hswindow = nil end
					world[hook] = function() apply(Window) end
					helpers.assert_eq(Window.focus(), false)
					helpers.assert_eq(world.focused, 0)
				end)
			end)
		end
	end

	for label, hook in pairs({ show = "on_show", lookup = "on_own" }) do
		helpers.it("answers false when a close is refused during the " .. label, function()
			with_window(function(Window, world)
				world.open("mlx_model")
				if hook == "on_show" then world.view().hswindow = nil end
				world.delete = function() error("busy") end
				world[hook] = function() Window.hide() end
				helpers.assert_eq(Window.focus(), false)
				helpers.assert_eq(world.focused, 0)
			end)
		end)
	end

	helpers.it("succeeds when the system names no window to focus", function()
		with_window(function(Window, world)
			world.open("mlx_model")
			package.loaded["core.ui.adapters.own_window"].for_webview = function() return nil end
			helpers.assert_eq(Window.focus(), true)
			helpers.assert_eq(world.focused, 0)
		end)
	end)
end)

helpers.describe("progress window: labels and stray messages", function()
	helpers.it("names each callback it runs", function()
		with_window(function(_, world)
			local nothing = function() end
			world.open("mlx_model", { on_abort = nothing, on_cancel = nothing })
			local labels = {}
			require("core.logger.engine.logger").callback = function(_, label)
				labels[#labels + 1] = label
				return true
			end
			world.message("cancel")
			world.options.on_close()
			helpers.assert_eq(labels, { "Download abort callback", "Download cancel callback",
				"Download abort callback", "Download cancel callback" })
		end)
	end)

	helpers.it("ignores a message that is no table and an action it does not know", function()
		with_window(function(_, world)
			world.open("mlx_model")
			world.controllers[1].fn(nil)
			world.controllers[1].fn(7)
			world.message("unknown")
			helpers.assert_nil(world.view().moved)
			world.view().frame = nil
			world.message("expand")
			helpers.assert_eq(#world.terminal, 0)
		end)
	end)

	for _, kind in ipairs({ "ollama_install", "karabiner_install", "remap_runtime_install" }) do
		helpers.it("shows the install log in a terminal for " .. kind, function()
			with_window(function(_, world)
				world.open(kind)
				world.message("terminal")
				helpers.assert_true(world.terminal[1].source:find("tail -f '", 1, true) ~= nil,
					world.terminal[1].source)
			end)
		end)
	end
end)
