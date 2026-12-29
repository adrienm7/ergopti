--- tests/unit/updater/ui/download_window/test_review_progress_window_creation.lua

--- ==============================================================================
--- MODULE: Progress Window Creation Guards (macOS)
--- DESCRIPTION:
--- What the window refuses while the builder is still creating it, which views
--- it accepts as its own and where it asks the builder to find its assets.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.download_window.progress_window_world")

local with_window, texts = World.with_window, World.texts

--- A native view a case's own builder hands to the window.
local function native_view()
	local view = { scripts = {} }
	function view.evaluateJavaScript(self, code)
		self.scripts[#self.scripts + 1] = code
		return self
	end
	function view.delete() end
	return view
end

--- How many times the window reported itself ready.
local function ready_reports(lines)
	local count = 0
	for _, text in ipairs(texts(lines, "debug")) do
		if text:sub(1, 12) == "Window ready" then count = count + 1 end
	end
	return count
end

helpers.describe("progress window: while the builder is creating it", function()
	helpers.it("is not active and ignores its page until the view is committed", function()
		with_window(function(Window, world, lines)
			local view, seen = native_view(), {}
			world.factory = function(options)
				assert(options.on_webview_created(view) == true)
				options.on_navigation("didFinishNavigation")
				seen.active = Window.is_active()
				world.message("cancel")
				seen.ready = ready_reports(lines)
				return view
			end
			local cancels = 0
			assert(Window.show({ kind = "ollama_model", on_cancel = function() cancels = cancels + 1 end }))
			helpers.assert_eq(seen, { active = false, ready = 0 })
			helpers.assert_eq(cancels, 0)
			helpers.assert_eq(ready_reports(lines), 1)
		end)
	end)

	helpers.it("disregards a navigation reported before the view is registered", function()
		with_window(function(Window, world)
			local view = native_view()
			world.factory = function(options)
				options.on_navigation("didFinishNavigation")
				assert(options.on_webview_created(view) == true)
				return view
			end
			assert(Window.show({ kind = "ollama_model" }))
			helpers.assert_eq(view.scripts, {})
			world.follow.options.on_loaded()
			helpers.assert_eq(view.scripts[1]:sub(1, 8), "setKind(")
		end)
	end)

	helpers.it("refuses a builder that returns another view than the one registered", function()
		with_window(function(Window, world)
			world.factory = function(options)
				assert(options.on_webview_created(native_view()) == true)
				return native_view()
			end
			helpers.assert_eq(Window.show({ kind = "ollama_model" }), false)
			helpers.assert_eq(Window.is_active(), false)
		end)
	end)
end)

helpers.describe("progress window: assets", function()
	helpers.it("never asks for a relative folder when the shared tree is not found", function()
		-- The stubbed path port resolves through the helpers, so the refusal goes there.
		local shared = helpers.shared
		helpers.shared = function(rel)
			if rel == "ui/download_window" then return nil end
			return shared(rel)
		end
		local ok, err = pcall(with_window, function(Window, world)
			assert(Window.show({ kind = "ollama_model" }))
			helpers.assert_eq(world.options.assets_dir, "/")
		end)
		helpers.shared = shared
		assert(ok, err)
	end)
end)
