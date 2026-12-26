--- tests/unit/hotstrings/ui/hotstring_editor/test_ports.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Request Ports And Openings (Linux)
--- DESCRIPTION:
--- The clipboard, save dialog and files behind the editor's requests, and the
--- openings asked for by the palette and the shortcut.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Recorder = require("tests.support.hotstrings.log_recorder")

local SWAPPED = { "hotstrings.ui.hotstring_editor.request_ports", "hotstrings.ui.hotstring_editor.opening",
	"hotstrings.ui.hotstring_editor.bridge", "core.logger.engine.shim", "core.text.engine.json",
	"clipboard.adapters.clipboard", "apps.ui.chooser", "core.fs.adapters.file_system", "settings.engine.paths",
	"core.ui.ui.webview_manager", "hotstrings.engine.catalogue.typed_word",
	"hotstrings.engine.catalogue.selected_text", "hotstrings.adapters.editor_selection", "core.events.timer_scheduler" }

--- Runs `body` with the swapped modules restored afterwards.
local function swapped(body)
	local saved = {}
	for _, name in ipairs(SWAPPED) do saved[name] = package.loaded[name] end
	local ok, problem = xpcall(body, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = saved[name] end
	if not ok then error(problem, 0) end
end

--- Builds the ports over recording files and a configurable host.
local function ports_world()
	local world = { stored = "old", status = "ok", writes = {}, failed = 0, path = "/p/personal.toml" }
	package.loaded["core.fs.adapters.file_system"] = {
		write = function(path, text) world.written = { path, text }; return world.write_answer end,
		read_with_status = function(path) world.read_path = path; return world.stored, world.status end,
		write_if_unchanged = function(path, text, expected)
			world.writes[#world.writes + 1] = { path, text, expected }
			return world.publish_answer
		end,
	}
	local logger, said = Recorder.recorder()
	package.loaded["core.logger.engine.shim"] = logger
	world.said = said
	package.loaded["hotstrings.ui.hotstring_editor.request_ports"] = nil
	world.host = {
		push = function() return "pushed" end,
		personal_path = function() return world.path end,
		save_refused = function() return world.refused end,
		store_failed = function() world.failed = world.failed + 1 end,
		save_title = function() return "Title" end,
	}
	world.ports = require("hotstrings.ui.hotstring_editor.request_ports").new(world.host)
	return world
end

local function drafts(outputs)
	local list = {}
	for index, output in ipairs(outputs) do list[index] = { at = output, section = "a" } end
	return Json.encode({ version = 1, drafts = Json.array(list) })
end

helpers.describe("hotstring editor request ports", function()
	helpers.it("passes the page push and the clipboard answer through", function()
		swapped(function()
			local w = ports_world()
			helpers.assert_eq(w.ports.push, w.host.push)
			package.loaded["clipboard.adapters.clipboard"] = { read_for_display = function() return nil, "concealed" end }
			helpers.assert_eq({ w.ports.read_clipboard() }, { nil, "concealed" })
		end)
	end)

	helpers.it("asks where to save, starting in the home folder", function()
		swapped(function()
			local w = ports_world()
			local asked
			package.loaded["settings.engine.paths"] = { home = function() return "/home/x" end }
			package.loaded["apps.ui.chooser"] = { pick_path = function(shell, title, folder, start, extra, options)
				asked = { shell == require("core.process.adapters.shell_runner"), title, folder, start, extra, options }
				return w.picked, "why-not"
			end }
			w.picked = "/x.json"
			helpers.assert_eq(w.ports.save_path("a.json"), "/x.json")
			helpers.assert_eq(asked, { true, "Title", false, "/home/x/a.json", nil, { save = true, filter = "*.json" } })
			helpers.assert_eq(w.said(), "")
			w.picked = nil
			helpers.assert_eq(w.ports.save_path("a.json"), nil)
			helpers.assert_eq(w.said(), "info bridge.hsEditor No export file chosen: why-not.")
		end)
	end)

	helpers.it("reports an export written only when the file system confirms it", function()
		swapped(function()
			local w = ports_world()
			w.write_answer = "yes"
			helpers.assert_eq(w.ports.write_file("/f", "t"), false)
			w.write_answer = true
			helpers.assert_eq(w.ports.write_file("/f", "t"), true)
			helpers.assert_eq(w.written, { "/f", "t" })
		end)
	end)

end)

helpers.describe("hotstring editor request ports, continued", function()
	helpers.it("reads the drafts beside the personal file, or says it cannot", function()
		swapped(function()
			local w = ports_world()
			helpers.assert_eq({ w.ports.read_store() }, { "old", "ok" })
			helpers.assert_eq(w.read_path, "/p/personal.editor.json")
			w.path, w.read_path = nil, nil
			helpers.assert_eq({ w.ports.read_store() }, { nil, "error" })
			helpers.assert_eq(w.read_path, nil)
		end)
	end)

	helpers.it("publishes the drafts over the bytes it read", function()
		swapped(function()
			local w = ports_world()
			w.publish_answer = true
			helpers.assert_eq(w.ports.write_store("new"), true)
			helpers.assert_eq(w.writes, { { "/p/personal.editor.json", "new", { status = "ok", content = "old" } } })
			helpers.assert_eq(w.failed, 0)
			w.stored, w.status, w.refused = nil, "absent", true
			helpers.assert_eq(w.ports.write_store("next"), true)
			helpers.assert_eq(w.writes[2][2], "next")
		end)
	end)

	helpers.it("keeps the dropped drafts only while the last save was refused", function()
		swapped(function()
			local w = ports_world()
			w.publish_answer = true
			w.stored = drafts({ "kept" })
			w.ports.write_store(drafts({}))
			helpers.assert_eq(w.writes[1][2], drafts({}))
			w.refused = true
			w.ports.write_store(drafts({}))
			helpers.assert_eq(Json.decode(w.writes[2][2]).drafts[1].at, "kept")
			w.status, w.stored = "error", drafts({ "kept" })
			w.ports.write_store(drafts({}))
			helpers.assert_eq(w.writes[3][2], drafts({}))
		end)
	end)

	helpers.it("tells the user when the drafts were not written", function()
		swapped(function()
			local w = ports_world()
			w.publish_answer = "yes"
			helpers.assert_eq(w.ports.write_store("new"), false)
			helpers.assert_eq(w.failed, 1)
			w.path = nil
			helpers.assert_eq(w.ports.write_store("new"), false)
			helpers.assert_eq(w.failed, 2)
			helpers.assert_eq(#w.writes, 1)
		end)
	end)
end)

--- Loads the opening module over a recording manager and pending-intent owner.
local function opening_world()
	local world = { scripts = {}, intents = {}, shows = {}, show_answer = true }
	package.loaded["core.ui.ui.webview_manager"] = {
		current_epoch = function(app) world.asked = app; return world.epoch end,
		eval_js = function(app, script) world.scripts[#world.scripts + 1] = { app, script } end,
		show = function(app) world.shows[#world.shows + 1] = app; return world.show_answer end,
		is_frontmost = function(app) return app == "hotstring_editor" and world.front end,
	}
	package.loaded["hotstrings.ui.hotstring_editor.bridge"] = {
		set_pending_intent = function(intent) world.intents[#world.intents + 1] = intent end,
	}
	package.loaded["hotstrings.ui.hotstring_editor.opening"] = nil
	return world
end

helpers.describe("hotstring editor openings", function()
	helpers.it("hands an open editor the request and brings it forward", function()
		swapped(function()
			local w = opening_world()
			w.epoch = 4
			local opening = require("hotstrings.ui.hotstring_editor.opening")
			helpers.assert_eq(opening.open_with_intent({ kind = "edit", trigger = "t" }), true)
			helpers.assert_eq(w.asked, "hotstring_editor")
			helpers.assert_eq(w.shows, { "hotstring_editor" })
			helpers.assert_eq(w.scripts[1][1], "hotstring_editor")
			local encoded = w.scripts[1][2]:match("^if%(window%.openIntent%)window%.openIntent%((.*)%)$")
			helpers.assert_eq(Json.decode(encoded), { kind = "edit", trigger = "t" })
			helpers.assert_eq(w.intents, {})
			w.show_answer = "yes"
			helpers.assert_eq(opening.open_with_intent({ kind = "edit", trigger = "t" }), false)
		end)
	end)

	helpers.it("leaves a closed editor the request for its opening", function()
		swapped(function()
			local w = opening_world()
			local opening = require("hotstrings.ui.hotstring_editor.opening")
			local intent = { kind = "edit", trigger = "t" }
			helpers.assert_eq(opening.open_with_intent(intent), true)
			helpers.assert_eq(w.intents, { intent })
			helpers.assert_eq(w.scripts, {})
			helpers.assert_eq(w.shows, { "hotstring_editor" })
			w.show_answer = 1
			helpers.assert_eq(opening.open_with_intent(intent), false)
		end)
	end)

	helpers.it("raises on a request it cannot encode", function()
		swapped(function()
			local w = opening_world()
			w.epoch = 4
			package.loaded["core.text.engine.json"] = { encode = function() return nil end }
			local opening = require("hotstrings.ui.hotstring_editor.opening")
			local ok, problem = pcall(opening.open_with_intent, {})
			helpers.assert_eq(ok, false)
			helpers.assert_true(problem:find("the editor's request could not be encoded", 1, true) ~= nil, problem)
			helpers.assert_eq(w.scripts, {})
		end)
	end)
end)

helpers.describe("hotstring editor shortcut wiring", function()
	helpers.it("keeps the last typed word of the daemon's engine", function()
		swapped(function()
			local w = opening_world()
			local deps, attached, later
			package.loaded["hotstrings.engine.catalogue.typed_word"] = { new = function(given)
				deps = given
				return "tracker"
			end }
			package.loaded["core.events.timer_scheduler"] = { after = function(seconds, fn) later = { seconds, fn } end }
			local options
			package.loaded["hotstrings.engine.catalogue.selected_text"] = { open_from_shortcut = function(o) options = o end }
			local capture = function() end
			package.loaded["hotstrings.adapters.editor_selection"] = { capture = capture }
			local opening = require("hotstrings.ui.hotstring_editor.opening")
			opening.init({ attach_typed_word = function(_, tracker) attached = tracker end,
				typed_word = function() return "word" end })
			helpers.assert_eq(attached, "tracker")
			helpers.assert_eq(deps.now_ms, require("core.logger.engine.monotonic").now_ms)
			local callback = function() end
			deps.after(2500, callback)
			helpers.assert_eq(later, { 2.5, callback })
			local toggle = function() end
			opening.open_from_shortcut(toggle)
			helpers.assert_eq({ options.toggle, options.open, options.capture },
				{ toggle, opening.open_with_intent, capture })
			helpers.assert_eq(options.typed_word(), "word")
			helpers.assert_eq(options.is_open(), false)
			w.epoch, w.front = 3, true
			helpers.assert_eq(options.is_open(), true)
			helpers.assert_eq(options.in_editor(), true)
		end)
	end)
end)
