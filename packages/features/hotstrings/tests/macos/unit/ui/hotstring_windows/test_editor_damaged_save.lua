--- tests/unit/hotstrings/ui/hotstring_windows/test_editor_damaged_save.lua

--- ==============================================================================
--- MODULE: Saving From the Editor Opened on a Damaged File (macOS)
--- DESCRIPTION:
--- The editor lists the readable lines of a damaged personal file. A save from it
--- would erase the lines left out, so none is written, and the user is told which
--- line to correct instead of being told that another program holds the file.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.damaged_file_world")

local PATH = "/virtual/personal_hotstrings.toml"
local EDITOR = "hotstrings.ui.hotstring_editor"
local OWNED = { EDITOR, "core.fs.adapters.file_system", "core.text.engine.toml.writer", "core.text.engine.toml.reader",
	"core.text.engine.toml_codec.writer", "core.text.engine.toml_codec.reader", "core.ui.engine.notifications",
	"core.ui.ui.builder", "core.i18n.engine.i18n", "hotstrings.engine.catalogue.readable_source" }

--- The reader refuses the whole file for some of these, and skips others alone.
local DAMAGED = {
	{ "a half character", '"b" = { output = "\\uD800" }' },
	{ "a forbidden escape", '"b" = "bad \\q"' },
	{ "a literal text never closed", "\"b\" = { output = 'unclosed }" },
	{ "a text going on after its closing apostrophe", "'b' = { output = 'it''s', is_word = true }" },
	{ "a trigger written twice", '"a" = { output = "again" }' },
	{ "a line that says nothing", "b [" },
	{ "a line without an equals sign", "broken line" },
	{ "a hotstring cut short after its equals sign", '"b" =' },
	{ "an equals sign without a name", "= = =" },
	{ "a text without its quotes", '"b" = by the way' },
}

--- Opens the real editor on `disk.content`, shows its page, then saves one section.
--- @param disk table { content } in memory; `status` for a file that cannot be read,
---   `later_status` for one that can no longer be read once the page is shown again.
--- @return table Every notice, "title|body" each.
--- @return string The scripts the page received.
local function save_from(disk)
	local told, scripts = {}, {}
	helpers.with_fresh_modules(OWNED, function()
		local hs_stub, dispatch = require("tests.stubs.hs"), nil
		hs_stub.webview.windowMasks = { titled = 1, closable = 2, resizable = 8, miniaturizable = 4 }
		hs_stub.webview.usercontent.new = function()
			return { setCallback = function(_, callback) dispatch = callback end }
		end
		_G.hs = hs_stub
		package.loaded["core.fs.adapters.file_system"] = {
			read_with_status = function()
				if disk.raises then error("secret detail", 0) end
				if disk.status then return nil, disk.status end
				return disk.content, "ok"
			end,
			write_if_unchanged = function(_, content) disk.content = content; return true end,
		}
		package.loaded["core.text.engine.toml.reader"] = {
			parse = function() return require("core.text.engine.toml_codec.reader").parse_text(disk.content) end,
		}
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key .. (key:find("err_file_line", 1, true) and " {1}" or "") end,
			get_locale = function() return "en" end,
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, body) told[#told + 1] = title .. "|" .. tostring(body); return true end,
		}
		package.loaded["core.ui.ui.builder"] = {
			get_app_geometry = function() return { width = 800, height = 700 } end,
			get_centered_frame = function(width, height) return { w = width, h = height } end,
			force_focus = function() end,
			show_webview = function()
				return {
					evaluateJavaScript = function(self, script) scripts[#scripts + 1] = script; return self end,
					delete = function() end,
				}
			end,
		}
		local editor = require(EDITOR)
		editor.init(PATH, { PERSONAL_GROUP_NAME = "personal", reload_toml = function() return true end }, function() end, 50)
		helpers.assert_true(editor.open("menu"))
		dispatch({ body = { action = "ready" } })
		if disk.later_status then
			disk.status = disk.later_status
			dispatch({ body = { action = "ready" } })
		end
		dispatch({ body = { action = "save", data = { sections_order = { "a" },
			sections = { a = { description = "A", entries = {} } } } } })
	end)
	return told, table.concat(scripts, "\n")
end

helpers.describe("hotstring editor: a save from a damaged file (editor-damaged-save)", function()
	for _, case in ipairs(DAMAGED) do
		helpers.it("writes nothing and names the line: " .. case[1], function()
			local content = World.source(World.row("a"), case[2], World.row("z"))
			local disk = { content = content }
			local told, page = save_from(disk)
			helpers.assert_eq(disk.content, content, "the damaged line is still in the file")
			helpers.assert_eq(told, { "editor.hotstrings.save_error|editor.hotstrings.err_file_line 5" })
			helpers.assert_contains(page, '"trigger":"z"', "the other hotstrings are listed")
		end)
	end

	helpers.it("saves a healthy file", function()
		local disk = { content = World.source(World.row("a")) }
		helpers.assert_eq((save_from(disk)), {})
		helpers.assert_nil(disk.content:find('"a" = {', 1, true), "the section was emptied")
	end)

	helpers.it("logs that it stays read-only when the read itself raises", function()
		local Logger = require("core.logger.engine.logger")
		local original, lines = Logger.error, {}
		Logger.error = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
		local ok, told = pcall(save_from, { raises = true })
		Logger.error = original
		helpers.assert_true(ok, tostring(told))
		helpers.assert_eq(told, { "editor.hotstrings.save_error|editor.hotstrings.err_write" })
		local log = table.concat(lines, "\n")
		helpers.assert_contains(log, "Personal hotstrings file could not be read; editor remains read-only")
		helpers.assert_true(not log:find("secret", 1, true), "the detail may hold a private path")
	end)

	helpers.it("still says that another program may hold a file that cannot be read", function()
		helpers.assert_eq((save_from({ status = "error" })), { "editor.hotstrings.save_error|editor.hotstrings.err_write" })
	end)

	helpers.it("forgets the damaged line of a file it can no longer read", function()
		local content = World.source(World.row("a"), "broken line", World.row("z"))
		helpers.assert_eq((save_from({ content = content, later_status = "error" })),
			{ "editor.hotstrings.save_error|editor.hotstrings.err_write" })
	end)
end)
