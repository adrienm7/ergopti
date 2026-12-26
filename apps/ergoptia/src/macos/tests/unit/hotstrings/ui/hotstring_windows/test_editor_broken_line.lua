--- tests/unit/hotstrings/ui/hotstring_windows/test_editor_broken_line.lua

--- ==============================================================================
--- MODULE: Editor Beside a Line Nobody Can Read (macOS)
--- DESCRIPTION:
--- One broken line of the personal file must not empty the editor: the other
--- hotstrings stay listed, the save is refused and the file is not rewritten.
--- ==============================================================================

local helpers = require("tests.helpers")

local function row(trigger)
	return '"' .. trigger .. '" = { output = "y", is_word = false, auto_expand = false }'
end

-- What a user may leave in the file, each between two hotstrings that are fine.
local BROKEN = {
	'"half = { output = 1 }', "k ] = 3", "broken line",
	'"late" = { output = "never closed, is_word = true }', "'open = 'x'",
	'"a\\q" = { output = "x" }', '"long" = { output = \'\'\'never closed }',
	'"list" = { output = "x", alternatives = [ "y" }',
}

local function source(broken)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]", row("first"), broken, row("last"), "" }, "\n")
end

--- Opens the real editor on a real file and returns what it was given.
--- @param content string The file.
--- @param body function Receives the dispatcher and the observed effects.
local function with_editor(content, body)
	local hs_stub = require("tests.stubs.hs")
	local dispatch
	local seen = { notifications = 0, javascript = {} }
	hs_stub.webview.windowMasks = { titled = 1, closable = 2, resizable = 8, miniaturizable = 4 }
	hs_stub.webview.usercontent.new = function()
		return { setCallback = function(_, callback) dispatch = callback end }
	end
	_G.hs = hs_stub
	package.loaded["core.ui.engine.notifications"] = {
		notify = function() seen.notifications = seen.notifications + 1 end,
	}
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function() return { width = 800, height = 700 } end,
		get_centered_frame = function(width, height) return { w = width, h = height } end,
		force_focus = function() end,
		show_webview = function()
			return {
				evaluateJavaScript = function(self, script)
					seen.javascript[#seen.javascript + 1] = script
					return self
				end,
				delete = function() end,
			}
		end,
	}
	package.loaded["hotstrings.ui.hotstring_editor"] = nil
	local path = os.tmpname()
	local file = assert(io.open(path, "wb")); assert(file:write(content)); assert(file:close())
	local ok, err = xpcall(function()
		local editor = require("hotstrings.ui.hotstring_editor")
		editor.init(path, { PERSONAL_GROUP_NAME = "personal" }, function() end, 50)
		helpers.assert_true(editor.open("menu"))
		dispatch({ body = { action = "ready" } })
		body(function(message) dispatch({ body = message }) end, seen, function()
			local handle = assert(io.open(path, "rb")); local bytes = handle:read("*a"); handle:close()
			return bytes
		end)
	end, debug.traceback)
	os.remove(path)
	package.loaded["hotstrings.ui.hotstring_editor"] = nil
	if not ok then error(err, 0) end
end

helpers.describe("hotstring editor: a broken line of the personal file (personal-broken-lines)", function()
	for index, broken in ipairs(BROKEN) do
		helpers.it("lists the other hotstrings and saves nothing, broken line " .. index, function()
			local content = source(broken)
			with_editor(content, function(send, seen, read)
				local shown = table.concat(seen.javascript, "\n")
				helpers.assert_contains(shown, "first")
				helpers.assert_contains(shown, "last")
				send({ action = "save", data = { sections = {}, sections_order = {} } })
				helpers.assert_eq(read(), content, "no line of the file is lost")
				helpers.assert_true(seen.notifications > 0, "the refusal is shown")
			end)
		end)
	end
end)
