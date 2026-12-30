--- tests/unit/hotstrings/ui/hotstring_editor/test_damaged_save.lua

--- ==============================================================================
--- MODULE: Saving From the Editor Opened on a Damaged File (Linux)
--- DESCRIPTION:
--- The editor lists the readable lines of a damaged personal file. A save from it
--- would erase the lines left out, so none is written, and the window names the
--- line to correct instead of saying that another program holds the file.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.editor_bridge_world")

--- The reader refuses the whole file for some of these, and skips others alone.
local DAMAGED = {
	{ "a half character", '"b" = { output = "\\uD800" }' },
	{ "a forbidden escape", '"b" = "bad \\q"' },
	{ "a literal text never closed", "\"b\" = { output = 'unclosed }" },
	{ "a text going on after its closing apostrophe", "'b' = { output = 'it''s', is_word = true }" },
	{ "a trigger written twice", '"old" = { output = "again" }' },
	{ "a line that says nothing", "b [" },
	{ "a line without an equals sign", "broken line" },
	{ "a hotstring cut short after its equals sign", '"b" =' },
	{ "an equals sign without a name", "= = =" },
	{ "a text without its quotes", '"b" = by the way' },
}

local function alert(reason)
	return 'if(window.showAlert)showAlert("T:editor.hotstrings.save_error\\nT:' .. reason .. '")'
end

helpers.describe("hotstring editor: a save from a damaged file (editor-damaged-save)", function()
	for _, case in ipairs(DAMAGED) do
		helpers.it("writes nothing and names the line: " .. case[1], function()
			World.with(function(w)
				w.i18n.get = function(key) return "T:" .. key .. (key:find("err_file_line", 1, true) and " {1}" or "") end
				local content = World.SOURCE .. case[2] .. '\n"last" = { output = "z" }\n'
				w.put(content)
				helpers.assert_true(w.ready())
				helpers.assert_eq(#w.payload().sections[1].entries, 2, "the other hotstrings are listed")
				helpers.assert_eq(w.save(), { saved = false })
				helpers.assert_eq(w.read(), content, "the damaged line is still in the file")
				helpers.assert_eq(#w.writes, 0)
				helpers.assert_eq(w.page.scripts[#w.page.scripts].script, alert("editor.hotstrings.err_file_line 5"))
			end)
		end)
	end

	helpers.it("names the line of the file it opened, even once corrected", function()
		World.with(function(w)
			w.i18n.get = function(key) return "T:" .. key .. (key:find("err_file_line", 1, true) and " {1}" or "") end
			w.put(World.SOURCE .. DAMAGED[1][2] .. "\n")
			helpers.assert_true(w.ready())
			w.put(World.SOURCE)
			helpers.assert_eq(w.save(), { saved = false }, "the window still shows the file without that line")
			helpers.assert_eq(w.page.scripts[#w.page.scripts].script, alert("editor.hotstrings.err_file_line 5"))
		end)
	end)
end)
