--- tests/unit/hotstrings/ui/test_hotstring_editor_saving.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Saving Tests
--- DESCRIPTION:
--- What a save writes to the personal file, what is reloaded and refreshed after
--- it, every way it is refused, and the requests the page makes of its host
--- (clipboard, export, import, drafts, backup, preferences).
--- ==============================================================================

local helpers = require("tests.helpers")
local with_editor = require("tests.support.hotstrings.editor_fixture").with_editor

local DOUBLES = { "core.timing.engine.deferred_work", "clipboard.adapters.clipboard",
	"core.ui.adapters.file_panel", "metrics.adapters.transfer_host", "core.logger.engine.shim",
	"hotstrings.engine.catalogue.editor_requests" }





-- ===============================
-- ===============================
-- ======= 1/ Harness ============
-- ===============================
-- ===============================

--- Records every native boundary the save and the page requests reach.
local function install_doubles(world)
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		world.deferred[#world.deferred + 1] = { delay = delay, fn = fn, label = label }
		return world.schedule_refused ~= true
	end }
	package.loaded["clipboard.adapters.clipboard"] = { read_for_display = function() return "clip" end }
	package.loaded["core.ui.adapters.file_panel"] = {
		save_file = function(title, name) world.save_panel = { title, name }; return "/exports/out.toml" end,
		choose_files = function(title) world.choose_title = title; return { "/in/a.yml", "/in/b.yml" } end,
	}
	package.loaded["metrics.adapters.transfer_host"] = { service = function()
		return { backup = { now = function(done) world.backup_done = done end } }
	end }
	local quiet = function() end
	package.loaded["core.logger.engine.shim"] = { debug = quiet, success = quiet,
		warn = function() world.warnings = world.warnings + 1 end,
		error = function(_, message) world.request_errors[#world.request_errors + 1] = message end }
end

--- Runs the real editor with its page open over recorded boundaries.
local function with_page(run)
	helpers.with_fresh_modules(DOUBLES, function()
		local world = { deferred = {}, warnings = 0, request_errors = {}, scripts = {}, notices = {},
			prefs = {}, refreshes = 0, reloaded = {}, written = {}, reads = {}, store_writes = {} }
		install_doubles(world)
		with_editor(function(editor, state)
			world.editor, world.state = editor, state
			package.loaded["core.logger.engine.logger"].warn = function() world.warnings = world.warnings + 1 end
			package.loaded["core.ui.engine.notifications"].notify = function(text, _, kind)
				world.notices[#world.notices + 1] = { text, kind }
			end
			local files = package.loaded["core.fs.adapters.file_system"]
			files.read_with_status = function(path, _, max_bytes)
				world.reads[#world.reads + 1] = { path = path, max_bytes = max_bytes }
				if path == "/in/a.yml" then return "abc", "ok" end
				if path == "/in/b.yml" then return "partial", "error" end
				if path:match("%.editor%.json$") then return world.store, world.store and "ok" or "absent" end
				return "source", "ok"
			end
			files.write = function(path, text)
				world.store_writes[#world.store_writes + 1] = { path, text }
				return world.write_refused ~= true
			end
			world.reload_answer = function() return true end
			world.keymap = { PERSONAL_GROUP_NAME = "mine", reload_toml = function(group, path)
				world.reloaded[#world.reloaded + 1] = { group, path }
				return world.reload_answer()
			end, set_recording_field = function(_, held) world.recording = held end }
			editor.init("/virtual/source.toml", world.keymap, function() world.refreshes = world.refreshes + 1 end)
			editor.set_update_pref(function(data) world.prefs[#world.prefs + 1] = data end)
			helpers.assert_eq(editor.open(), true)
			state.views[1].evaluateJavaScript = function(view, script, done)
				world.scripts[#world.scripts + 1] = script
				world.completion = done
				return view
			end
			--- One message from the page.
			function world.send(action, data)
				state.callbacks[1]({ body = { action = action, data = data } })
			end
			run(world)
		end)
	end)
end

local function document()
	return { sections_order = { "a", "-", "b" }, sections = {
		a = { description = "First", entries = { { trigger = "t", output = "o" } } },
		b = { entries = {} } } }
end





-- ===============================
-- ===============================
-- ======= 2/ Saving =============
-- ===============================
-- ===============================

helpers.describe("hotstring editor: what a save writes", function()
	helpers.it("writes the whole document, reloads the boot group and refreshes the menu later", function()
		with_page(function(world)
			world.send("save", document())
			helpers.assert_eq(world.state.last_written, {
				meta = { description = "editor.hotstrings.meta_desc" },
				sections_order = { "a", "-", "b" },
				sections = { a = { description = "First", entries = { { trigger = "t", output = "o" } } },
					b = { description = "b", entries = {} } } })
			helpers.assert_eq(world.reloaded, { { "mine", "/virtual/source.toml" } })
			helpers.assert_eq(world.refreshes, 0, "the menu is rebuilt outside the page's callback")
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.deferred[1].label, "hotstring_editor.refresh_menu")
			world.deferred[1].fn()
			helpers.assert_eq(world.refreshes, 1)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(#world.state.errors, 0)
		end)
	end)

	helpers.it("saves the next edit against the bytes the last one committed", function()
		with_page(function(world)
			local writer = package.loaded["core.text.engine.toml.writer"]
			local snapshots = {}
			writer.write_if_unchanged = function(path, _, snapshot)
				snapshots[#snapshots + 1] = { path, snapshot.status, snapshot.content }
				return true, nil, "version " .. #snapshots
			end
			world.send("save", document())
			world.send("save", document())
			helpers.assert_eq(snapshots, { { "/virtual/source.toml", "ok", "source" },
				{ "/virtual/source.toml", "ok", "version 1" } })
		end)
	end)

	helpers.it("logs a menu refresh that fails or cannot be scheduled", function()
		with_page(function(world)
			world.editor.set_update_menu(function() error("menu broke") end)
			world.send("save", document())
			world.deferred[1].fn()
			helpers.assert_contains(world.state.errors[1], "menu broke")
			world.schedule_refused = true
			world.send("save", document())
			helpers.assert_eq(#world.state.errors, 2)
			world.editor.set_update_menu(nil)
			world.send("save", document())
			helpers.assert_eq(#world.deferred, 2)
		end)
	end)

	helpers.it("tells the user when the file was saved but not reloaded", function()
		local failures = {
			{ answer = function() return false, "bad line 3" end, cause = "bad line 3" },
			{ answer = function() return false end, cause = "the registry refused" },
			{ answer = function() error("secret mapping") end, cause = "raised" },
			{ keymap = {}, cause = "reload API is unavailable" },
		}
		for _, failure in ipairs(failures) do
			with_page(function(world)
				world.reload_answer = failure.answer
				if failure.keymap then
					world.editor.init("/virtual/source.toml", failure.keymap, function() end)
				end
				world.send("save", document())
				helpers.assert_eq(world.notices, { { "editor.hotstrings.save_error", "error" } })
				helpers.assert_contains(world.state.errors[1], failure.cause)
				helpers.assert_true(not world.state.errors[1]:find("secret", 1, true))
				helpers.assert_eq(#world.deferred, 0)
				world.send("close")
				helpers.assert_eq(world.editor.is_open(), false, "the file holds the draft")
			end)
		end
	end)
end)

helpers.describe("hotstring editor: what a save writes (2)", function()
	helpers.it("keeps the window and says so when the file refuses the save", function()
		local answers = {
			function() return false, "the file changed" end,
			function() return true, nil, nil end,
			function() error("disk gone") end,
		}
		for index, answer in ipairs(answers) do
			with_page(function(world)
				package.loaded["core.text.engine.toml.writer"].write_if_unchanged = answer
				world.send("save", document())
				helpers.assert_eq(world.notices, { { "editor.hotstrings.save_error", "error" } })
				helpers.assert_eq(#world.reloaded, 0)
				if index == 1 then helpers.assert_contains(world.state.errors[1], "the file changed") end
				if index == 3 then helpers.assert_contains(world.state.errors[1], "disk gone") end
				world.send("close")
				helpers.assert_eq(world.editor.is_open(), true)
				helpers.assert_eq(world.warnings, 1, "why the window stayed is logged")
			end)
		end
	end)

	helpers.it("says nothing and reloads nothing once the window closed during the write", function()
		with_page(function(world)
			package.loaded["core.text.engine.toml.writer"].write_if_unchanged = function()
				world.editor.close()
				return false, "late"
			end
			world.send("save", document())
			helpers.assert_eq(#world.notices, 0)
		end)
		with_page(function(world)
			world.reload_answer = function() world.editor.close(); return false end
			world.send("save", document())
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("refuses a malformed document once, with one notification", function()
		with_page(function(world)
			world.send("save", { sections_order = { "a" }, sections = {} })
			world.send("save", "nothing")
			helpers.assert_eq(world.state.writes, 0)
			helpers.assert_eq(world.notices, { { "editor.hotstrings.save_error", "error" } })
			helpers.assert_eq(#world.state.errors, 1)
			helpers.assert_contains(world.state.errors[1], "section")
			world.send("close")
			helpers.assert_eq(world.editor.is_open(), true, "the draft lives only in the page")
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Page Requests ===========
-- ====================================
-- ====================================

helpers.describe("hotstring editor: what the page asks of the Mac", function()
	helpers.it("hands a new hotstring the clipboard", function()
		with_page(function(world)
			world.send("new_clipboard", { max_chars = 10 })
			helpers.assert_contains(world.scripts[1], "window.newEntryClipboard(")
			helpers.assert_eq(world.state.encoded, { ok = true, text = "clip" })
		end)
	end)

	helpers.it("writes an export where the user chose, and says when it cannot", function()
		with_page(function(world)
			world.send("export_file", { name = "all.toml", content = "body" })
			helpers.assert_eq(world.save_panel, { "editor.hotstrings.export", "all.toml" })
			helpers.assert_eq(world.store_writes, { { "/exports/out.toml", "body" } })
			helpers.assert_eq(world.state.encoded, { ok = true, path = "/exports/out.toml" })
			world.write_refused = true
			world.send("export_file", { name = "all.toml", content = "body" })
			helpers.assert_eq(world.state.encoded, { ok = false, reason = "save_failed" })
		end)
	end)

	helpers.it("reads the files picked for an import, bounded, and names the unread ones", function()
		with_page(function(world)
			world.send("import_pick")
			helpers.assert_eq(world.choose_title, "import.choose_files")
			helpers.assert_eq(world.reads[#world.reads - 1], { path = "/in/a.yml", max_bytes = 32 * 1024 * 1024 })
			local answer = world.state.encoded
			helpers.assert_eq(answer.ok, true)
			helpers.assert_eq(answer.files[1], { name = "a.yml", data = "YWJj" })
			helpers.assert_eq(#answer.files, 1)
			helpers.assert_eq(answer.unread[1], "b.yml")
		end)
	end)

	helpers.it("reads and writes the drafts file beside the personal one", function()
		with_page(function(world)
			world.send("store_read")
			helpers.assert_eq(world.state.encoded, { ok = true, content = "" })
			helpers.assert_eq(world.reads[#world.reads].path, "/virtual/source.editor.json")
			world.store = "{}"
			world.send("store_read")
			helpers.assert_eq(world.state.encoded, { ok = true, content = "{}" })
			world.send("store_write", { content = "kept" })
			helpers.assert_eq(world.store_writes, { { "/virtual/source.editor.json", "kept" } })
			helpers.assert_eq(#world.request_errors, 0, "a committed write is not reported")
			world.write_refused = true
			world.send("store_write", { content = "kept" })
			helpers.assert_eq(#world.request_errors, 1)
		end)
	end)

	helpers.it("answers a backup when it is done, never to a closed window", function()
		with_page(function(world)
			world.send("metrics.backup_now")
			helpers.assert_eq(#world.scripts, 0)
			world.backup_done({ ok = true })
			helpers.assert_contains(world.scripts[1], "window.metricsBackupResult(")
			helpers.assert_eq(world.state.encoded, { ok = true })
			world.send("metrics.backup_now")
			world.editor.close()
			world.backup_done({ ok = true })
			helpers.assert_eq(#world.scripts, 1)
		end)
	end)
end)

helpers.describe("hotstring editor: what the page asks of the Mac (2)", function()
	helpers.it("stores a preference the page changed and passes it on", function()
		with_page(function(world)
			world.send("save_pref", { key = "view", value = "text" })
			world.send("save_pref", { key = "auto_close", value = true })
			world.send("save_pref", { key = "default_section", value = "main" })
			world.state.callbacks[1]({ body = { action = "ready" } })
			local sent = world.state.encoded
			helpers.assert_eq({ sent.view, sent.side_form, sent.auto_close, sent.default_section }, { "text", true, true, "main" })
			world.send("save_pref", { key = "default_section" })
			world.send("save_pref", { key = "side_form", value = false })
			world.state.callbacks[1]({ body = { action = "ready" } })
			sent = world.state.encoded
			helpers.assert_eq({ sent.view, sent.side_form, sent.auto_close }, { "text", false, true })
			helpers.assert_eq(sent.default_section, nil)
			helpers.assert_eq(#world.prefs, 5)
			helpers.assert_eq(world.prefs[1], { key = "view", value = "text" })
			helpers.assert_eq(world.warnings, 0)
		end)
	end)

	helpers.it("refuses a malformed preference without changing anything", function()
		with_page(function(world)
			for _, data in ipairs({ "x", { key = "side_form", value = "yes" }, { key = "view", value = true }, { key = "auto_close" },
				{ key = "default_section", value = 3 }, { key = "trigger_char", value = "x" } }) do
				world.send("save_pref", data)
			end
			world.send("save_pref")
			helpers.assert_eq(#world.prefs, 0)
			helpers.assert_eq(world.warnings, 4)
			world.state.callbacks[1]({ body = { action = "ready" } })
			local sent = world.state.encoded
			helpers.assert_eq({ sent.view, sent.side_form, sent.auto_close, sent.trigger_char }, { "", true, false, "★" })
		end)
	end)

	helpers.it("records keys only while the trigger field says it has the focus", function()
		with_page(function(world)
			local seen = {}
			world.editor.set_on_focus_change(function(focused) seen[#seen + 1] = focused end)
			helpers.assert_eq(world.editor.is_editor_focused(), false)
			world.send("window_focus", { focused = true })
			helpers.assert_eq({ world.editor.is_editor_focused(), world.recording }, { true, true })
			world.send("window_focus", { focused = "true" })
			helpers.assert_eq({ world.editor.is_editor_focused(), world.recording }, { false, false })
			world.send("window_focus", { focused = true })
			world.send("window_focus")
			helpers.assert_eq(world.editor.is_editor_focused(), false)
			helpers.assert_eq(seen, { true, false, true, false })
			helpers.assert_eq(#world.state.errors, 0)
			world.editor.init("/virtual/source.toml", {})
			world.send("window_focus", { focused = true })
			helpers.assert_eq(#world.state.errors, 1, "a keymap that cannot claim the field is reported")
			helpers.assert_eq(#seen, 5)
		end)
	end)

	helpers.it("ignores an action it does not know", function()
		with_page(function(world)
			world.send("nonsense")
			helpers.assert_eq(world.editor.is_open(), true)
			helpers.assert_eq(#world.scripts, 0)
		end)
	end)
end)
