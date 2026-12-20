--- tests/unit/layouts/ui/test_ergotype_window.lua

--- ==============================================================================
--- MODULE: Typing Trainer Window (macOS) — Message Routing
--- DESCRIPTION:
--- Drives layouts/ui/ergotype.lua through its bridge as the page does: ready
--- (the string host_bridge.js posts) answers initData with the layout the app
--- emulates, a finished navigation sends it too, the corpus messages answer
--- with the Studio's shapes, and an unknown action is refused with a log line
--- and no push. Every payload is read back from the JavaScript the window
--- evaluates, decoded as the page decodes it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local STUBBED = {
	"layouts.ui.ergotype",
	"layouts.engine.manager_bridge",
	"core.logger.engine.logger",
	"core.ui.ui.builder",
	"core.ui.adapters.webview_channel",
	"core.timing.engine.deferred_work",
	"core.timing.engine.timings",
	"layouts.engine.registry.emulation",
	"layouts.engine.registry.registry",
}

--- Opens the window over stubbed ports.
--- @param emulation table The emulation status the page should receive.
--- @return table world { send(body), last(fn_name), evaluated, warnings, opts, created }
local function open_window(emulation)
	local evaluated, warnings = {}, {}
	local world = { evaluated = evaluated, warnings = warnings, created = 0, focused = 0 }
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, message, ...) warnings[#warnings + 1] = string.format(message, ...) end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(_, callback) callback(); return true end,
	}
	package.loaded["core.timing.engine.timings"] = { sec = function() return 0 end }
	package.loaded["layouts.engine.registry.emulation"] = { status = function() return emulation end }
	package.loaded["layouts.engine.registry.registry"] = {
		studio_corpus = function(payload, on_done)
			world.corpus_asked = payload.id
			on_done(true, "window.LAYOUT_ANALYSIS_CORPORA={fr:{}}")
		end,
		studio_corpus_text = function(payload, on_done)
			world.text_asked = payload
			on_done(true, "abc")
		end,
	}
	package.loaded["core.ui.adapters.webview_channel"] = {
		new = function(name)
			world.bridge = name
			return { setCallback = function(self, callback) world.callback = callback; return self end }
		end,
		resizable_style = function() return 11 end,
	}
	local view = {
		evaluateJavaScript = function(_, js) evaluated[#evaluated + 1] = js end,
		delete = function() end,
	}
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function(id) world.geometry_id = id; return { width = 1100, height = 860 } end,
		get_app_frame = function() return { x = 0, y = 0, w = 1100, h = 860 } end,
		force_focus = function() world.focused = world.focused + 1; return true end,
		show_webview = function(opts)
			world.created = world.created + 1
			world.opts = opts
			if opts.on_webview_created(view) ~= true then return nil end
			return view
		end,
	}
	world.Window = require("layouts.ui.ergotype")
	world.opened = world.Window.open()

	--- Posts one page message through the bridge.
	function world.send(body) world.callback({ body = body }) end

	--- Every payload a page function received, decoded as the page does.
	function world.all(function_name)
		local prefix = "if(window." .. function_name .. ")window." .. function_name .. "("
		local found = {}
		for _, js in ipairs(evaluated) do
			if js:sub(1, #prefix) == prefix then
				found[#found + 1] = assert(Json.decode(js:sub(#prefix + 1, -2)), function_name .. " payload is JSON")
			end
		end
		return found
	end

	--- The last payload a page function received.
	function world.last(function_name)
		local found = world.all(function_name)
		return found[#found]
	end
	return world
end

helpers.describe("typing trainer window (macOS): message routing", function()
	helpers.it("opens the ergotype page on its bridge and geometry", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = true, id = "ergopti" })
			helpers.assert_true(world.opened, "the window opens")
			helpers.assert_eq(world.bridge, "ergotype_bridge", "the page posts to ergotype_bridge")
			helpers.assert_eq(world.opts.app_id, "ergotype", "the window carries the page's app id")
			helpers.assert_eq(world.geometry_id, "ergotype", "its geometry is the manifest's entry")
			helpers.assert_true(world.opts.assets_dir:sub(-#"ui/ergotype/") == "ui/ergotype/",
				"the assets are the shared ergotype page")
			helpers.assert_true(world.Window.window() ~= nil, "window() answers the open window")
		end)
	end)

	helpers.it("answers ready with the emulated layout and the corpus text loader", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = true, id = "ergopti" })
			world.send("ready")
			local init = world.last("initData")
			helpers.assert_not_nil(init, "the page gets its first data")
			helpers.assert_eq(init.layout, "ergopti", "the page trains on the emulated layout")
			helpers.assert_eq(init.corpus_text, true, "the host offers the corpus texts")
		end)
	end)

	helpers.it("sends an empty layout while no layout is emulated", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = false, id = "ergopti" })
			world.send({ action = "ready" })
			helpers.assert_eq(world.last("initData").layout, "", "no emulated layout is offered")
		end)
	end)

	helpers.it("sends initData after a finished navigation too", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = true, id = "ergopti" })
			helpers.assert_eq(#world.all("initData"), 0, "nothing is pushed before the page loads")
			world.opts.on_navigation("didFinishNavigation")
			helpers.assert_eq(world.last("initData").layout, "ergopti", "a missed ready is recovered")
		end)
	end)

	helpers.it("answers studio_corpus with the tables then studioCorpus", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = true, id = "ergopti" })
			world.send({ action = "studio_corpus", request = 3, id = "fr" })
			helpers.assert_eq(world.corpus_asked, "fr", "the registry reads the asked corpus")
			local ran = false
			for _, js in ipairs(world.evaluated) do
				if js == "window.LAYOUT_ANALYSIS_CORPORA={fr:{}}" then ran = true end
			end
			helpers.assert_true(ran, "the corpus tables run in the page")
			local answer = world.last("studioCorpus")
			helpers.assert_eq(answer.request, 3, "the answer names the request")
			helpers.assert_eq(answer.ok, true, "the corpus is loaded")
		end)
	end)

	helpers.it("answers studio_corpus_text with the base64 text", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = true, id = "ergopti" })
			world.send({ action = "studio_corpus_text", request = 4, path = "fr/text.txt", sha256 = "00", bytes = 3 })
			helpers.assert_eq(world.text_asked.path, "fr/text.txt", "the registry reads the asked text")
			local answer = world.last("studioCorpusText")
			helpers.assert_eq(answer.request, 4, "the answer names the request")
			helpers.assert_eq(answer.ok, true, "the text is read")
			helpers.assert_eq(answer.data, "YWJj", "the text travels as base64")
		end)
	end)

	helpers.it("refuses an unknown action with a log line and no push", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = true, id = "ergopti" })
			world.send({ action = "uninstall", id = "ergopti" })
			helpers.assert_eq(#world.evaluated, 0, "nothing is pushed for an unknown action")
			helpers.assert_eq(#world.warnings, 1, "the refusal is logged")
			helpers.assert_true(world.warnings[1]:find("uninstall", 1, true) ~= nil, "the log names the action")
		end)
	end)

	helpers.it("focuses the open window instead of opening a second one", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window({ active = true, id = "ergopti" })
			helpers.assert_true(world.Window.open(), "a second open succeeds")
			helpers.assert_eq(world.created, 1, "no second window is built")
			helpers.assert_eq(world.focused, 1, "the open window is focused")
			-- A message the native channel delivers late, after the close.
			local late = world.callback
			world.Window.close()
			helpers.assert_nil(world.Window.window(), "close forgets the window")
			helpers.assert_nil(world.callback, "close detaches the channel")
			late({ body = "ready" })
			helpers.assert_eq(#world.all("initData"), 0, "a closed window's message is ignored")
		end)
	end)
end)
