--- tests/unit/hotstrings/ui/hotstring_windows/test_editor_requests.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Requests (macOS)
--- DESCRIPTION:
--- The shared request contract, and the pasteboard read the editor may show: an
--- item with a nspasteboard.org marker (a password manager) is refused before
--- its text is read.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.hotstrings.editor.editor_requests_contract").run(helpers)

helpers.describe("macOS clipboard shown to the user", function()
	--- Reads a pasteboard whose items list `types`, one answer per listing.
	local function read(listings, text)
		local saved, listed, reads = _G.hs, 0, 0
		_G.hs = setmetatable({ pasteboard = {
			allContentTypes = function()
				listed = listed + 1
				if listings[listed] == nil then error("daemon unavailable") end
				return listings[listed]
			end,
			getContents = function() reads = reads + 1; return text end,
		} }, { __index = saved or require("tests.stubs.hs") })
		local ok, result, reason = pcall(function()
			package.loaded["clipboard.adapters.clipboard"] = nil
			return require("clipboard.adapters.clipboard").read_for_display()
		end)
		_G.hs = saved
		package.loaded["clipboard.adapters.clipboard"] = nil
		if not ok then error(result, 0) end
		return result, reason, reads
	end
	local PLAIN = { { "public.utf8-plain-text" } }
	local SECRET = { { "public.utf8-plain-text" }, { "org.nspasteboard.ConcealedType" } }

	helpers.it("reads a plain text", function()
		helpers.assert_eq((read({ PLAIN, PLAIN }, "copied")), "copied")
	end)

	helpers.it("never reads what a password manager marked, on any item", function()
		local text, reason, reads = read({ SECRET }, "secret")
		helpers.assert_eq(text, nil)
		helpers.assert_eq(reason, "concealed")
		helpers.assert_eq(reads, 0, "the secret itself is not read")
	end)

	helpers.it("drops a text whose pasteboard became a secret or unreadable meanwhile", function()
		local text, reason = read({ PLAIN, SECRET }, "copied")
		helpers.assert_eq(text, nil)
		helpers.assert_eq(reason, "concealed")
		text, reason = read({ PLAIN }, "copied")
		helpers.assert_eq(text, nil)
		helpers.assert_eq(reason, "unreadable")
	end)

	helpers.it("says when there is no text", function()
		local text, reason = read({ {}, {} }, nil)
		helpers.assert_eq(text, nil)
		helpers.assert_eq(reason, "empty")
	end)
end)

helpers.describe("macOS panel of the import dialog", function()
	--- Runs the panel over an AppleScript that answers `ok`, `result`.
	local function choose(ok, result)
		local saved, script = _G.hs, nil
		_G.hs = setmetatable({ osascript = { applescript = function(source)
			script = source
			return ok, result
		end } }, { __index = saved or require("tests.stubs.hs") })
		package.loaded["core.ui.adapters.file_panel"] = nil
		local called, paths = pcall(function() return require("core.ui.adapters.file_panel").choose_files("Files") end)
		_G.hs = saved
		package.loaded["core.ui.adapters.file_panel"] = nil
		return called, paths, script
	end

	helpers.it("answers several paths, and none for a cancelled panel", function()
		local called, paths, script = choose(true, { "/a/x.zip", "/b/y.csv" })
		helpers.assert_true(called)
		helpers.assert_eq(paths, { "/a/x.zip", "/b/y.csv" })
		helpers.assert_true(script:find("setAllowsMultipleSelection:true", 1, true) ~= nil)
		local _, none = choose(true, {})
		helpers.assert_eq(none, {})
	end)

	helpers.it("raises when the panel cannot open, never a silent cancellation", function()
		helpers.assert_eq((choose(false, nil)), false)
	end)
end)
