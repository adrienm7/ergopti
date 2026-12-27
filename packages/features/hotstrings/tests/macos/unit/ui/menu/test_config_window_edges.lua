--- hotstrings/tests/macos/unit/ui/menu/test_config_window_edges.lua

--- ==============================================================================
--- MODULE: Hotstrings Configuration Window Edges
--- DESCRIPTION:
--- The state the window reads from extensions and personal files, the delivery
--- failures it reports, and what a message or a window event outside its
--- session leaves alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.config_window_fixture")

local MODULE = "hotstrings.ui.hotstrings_config_window"

--- Loads the window again over replaced boundaries, restoring nothing: the
--- fixture already restores every module it finds changed.
local function reload(boundaries)
	for name, value in pairs(boundaries or {}) do package.loaded[name] = value end
	package.loaded[MODULE] = nil
	return require(MODULE)
end

--- One extension on disk whose manifest holds `manifest`.
local function extension(window, state, manifest, options)
	options = options or {}
	local listed = {}
	_G.hs.fs = { attributes = function() return { mode = "directory" } end }
	window = reload({
		["core.fs.engine.dir"] = { entries = function(dir)
			listed[#listed + 1] = dir
			if dir == (options.root or "/ext") then return { "demo" } end
			if dir:match("/hotstrings$") then return options.files or { "words.toml" } end
			return {}
		end },
		["core.fs.adapters.file_system"] = { read_with_status = function() return table.unpack(manifest) end },
		["core.text.engine.toml.reader"] = { parse = function() return { sections_order = {} }, true end },
	})
	local config = package.loaded["hotstrings.engine.catalogue.config"]
	config.resolve_ext = function() return {} end
	window.setup({ extensions_dir = options.root or "/ext" })
	local build = Fixture.prepare_personal_window
	return build(window, "/personal"), listed, state
end

local function label_of(state_view)
	for _, group in ipairs(state_view.groups) do
		if group.key == "ext:demo" then return group.label end
	end
	return nil
end

local function navigate(state) state.options[#state.options].on_navigation("didFinishNavigation") end

helpers.describe("configuration window: what it reads", function()
	helpers.it("names an extension by the last manifest line, with any line ending", function()
		for _, manifest in ipairs({ 'name = "Demo pack"', '[extension]\r\nname = "Demo pack"\r\n' }) do
			Fixture.with_window(function(window, state)
				helpers.assert_eq(label_of((extension(window, state, { manifest, "ok" }))), "Demo pack")
				helpers.assert_eq(state.errors, {})
			end)
		end
	end)

	helpers.it("reports why a manifest could not be read", function()
		Fixture.with_window(function(window, state)
			local view = extension(window, state, { nil, "denied", "no permission" })
			helpers.assert_eq(label_of(view), "demo")
			helpers.assert_true(state.errors[1]:find("no permission", 1, true) ~= nil, state.errors[1])
		end)
	end)

	helpers.it("lists an extension folder of any name, and only real folders", function()
		Fixture.with_window(function(window, state)
			local view = extension(window, state, { 'name = "D"', "ok" }, { root = "mutated" })
			helpers.assert_eq(label_of(view), "D")
		end)
		Fixture.with_window(function(window)
			local listed = {}
			window = reload({ ["core.fs.engine.dir"] = { entries = function(dir)
				listed[#listed + 1] = dir or false
				return {}
			end } })
			Fixture.prepare_personal_window(window, "/personal")
			helpers.assert_eq(listed, {})
		end)
	end)

	helpers.it("shows a category whose file declares no default", function()
		Fixture.with_window(function(window)
			local config = package.loaded["hotstrings.engine.catalogue.config"]
			config.get_toml_defaults = function() return nil end
			local view = Fixture.prepare_personal_window(window, "/personal")
			helpers.assert_eq(view.categories[1].delay_default_ms, 0)
		end)
	end)

	helpers.it("names a missing shared default loudly", function()
		Fixture.with_window(function(window)
			local config = package.loaded["hotstrings.engine.catalogue.config"]
			config.get_global_default_delay_ms = function() return nil end
			local ok, err = pcall(Fixture.prepare_personal_window, window, "/personal")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("get_global_default_delay_ms() returned nil", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("configuration window: what it keeps", function()
	helpers.it("forgets a personal binding the next read no longer finds", function()
		Fixture.with_window(function(window)
			local root, owner, _, context = Fixture.install_personal_binding("/virtual/personal.toml", "[_meta]\n")
			window = reload()
			Fixture.prepare_personal_window(window, root)
			package.loaded["hotstrings.engine.catalogue.personal_hotstrings"].adoptions = function() return {} end
			Fixture.prepare_personal_window(window, root)
			local committed = window._on_message({ body = { action = "clear_delay", group = "personal", category = owner } })
			helpers.assert_eq({ committed, context.applications }, { false, 0 })
		end)
	end)

	helpers.it("records only the directories it was really given", function()
		Fixture.with_window(function(window)
			local debugged = {}
			package.loaded["core.logger.engine.logger"].debug = function(module, format, ...)
				debugged[#debugged + 1] = { module, string.format(format, ...) }
			end
			window.setup({ personal_dir = "", extensions_dir = "" })
			window.setup({ personal_dir = 4 })
			helpers.assert_eq(debugged, {})
			window.setup({ personal_dir = "mutated" })
			helpers.assert_eq(debugged, { { "hotstrings_config_window", "Personal dir configured: 'mutated'." } })
		end)
	end)

	helpers.it("points the page at no folder when the shared tree is unknown", function()
		Fixture.with_window(function(window, state)
			window = reload({ ["core.fs.engine.paths"] = { shared = function() return nil end } })
			helpers.assert_true(window.open())
			helpers.assert_eq(state.options[1].assets_dir, "/")
		end)
	end)
end)

helpers.describe("configuration window: delivery", function()
	helpers.it("says how each delivery to the page failed", function()
		for mode, expected in pairs({ encode = "encoding failed", sync_error = "execution failed",
			throw = "submission raised", ["false"] = "submission refused" }) do
			Fixture.with_window(function(window, state)
				helpers.assert_true(window.open())
				if mode == "encode" then state.encode_mode = "throw" else state.eval_mode = mode end
				navigate(state)
				navigate(state)
				helpers.assert_eq(#state.errors, 1, mode .. " reported once")
				helpers.assert_true(state.errors[1]:find("setData " .. expected, 1, true) ~= nil, state.errors[1])
			end)
		end
	end)

	helpers.it("hands the page its state through setData", function()
		Fixture.with_window(function(window, state)
			helpers.assert_true(window.open())
			local scripts = {}
			state.views[1].evaluateJavaScript = function(self, script)
				scripts[#scripts + 1] = script
				return self
			end
			navigate(state)
			helpers.assert_eq(scripts, { "setData({})" })
		end)
	end)

	helpers.it("sends nothing to a page that is still being built", function()
		Fixture.with_window(function(window, state)
			local builder = package.loaded["core.ui.ui.builder"]
			local show = builder.show_webview
			builder.show_webview = function(options)
				options.on_navigation("didFinishNavigation")
				return show(options)
			end
			helpers.assert_true(window.open())
			helpers.assert_eq(state.errors, {})
		end)
	end)
end)

helpers.describe("configuration window: session", function()
	helpers.it("withdraws the session at once when the window closes while being built", function()
		Fixture.with_window(function(window)
			local builder = package.loaded["core.ui.ui.builder"]
			local show = builder.show_webview
			local current
			builder.show_webview = function(options)
				local view = show(options)
				options.on_close()
				current = options.is_current()
				return view
			end
			helpers.assert_eq(window.open(), false)
			helpers.assert_eq(current, false)
		end)
	end)

	helpers.it("logs a close the window refused", function()
		Fixture.with_window(function(window, state)
			helpers.assert_true(window.open())
			state.refuse_delete = true
			helpers.assert_eq(window.close(), false)
			helpers.assert_true(state.errors[1]:find("did not commit", 1, true) ~= nil)
		end)
	end)

	helpers.it("calls no refresh nobody registered, and refuses a retired session", function()
		Fixture.with_window(function(window, state)
			local calls = 0
			package.loaded["core.logger.engine.logger"].callback = function() calls = calls + 1 end
			local message = { body = { action = "set_delay", category = "rolls", ms = 100 } }
			helpers.assert_eq(window._on_message(message), true)
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(window._on_message(message, { retired = true }), false)
			helpers.assert_eq(state.writes, 1)
		end)
	end)
end)
