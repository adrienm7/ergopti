--- tests/unit/hotstrings/ui/hotstring_windows/test_editor_requests.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Requests (Linux)
--- DESCRIPTION:
--- The shared request contract, the clipboard read the editor may show (a
--- password manager's content is refused before it is read), the bridge that
--- joins them, and the editor's own file on a real disk. Controlled shell, no GUI.
--- ==============================================================================

local helpers = require("tests.helpers")
local ClipboardTargets = require("tests.support.platform.input.synthetic_input.clipboard_targets")

require("tests.lua.hotstrings.editor.editor_requests_contract").run(helpers)

local HINT = "x-kde-passwordManagerHint\n"

--- Loads the adapter over a clipboard whose offered types come from `listings`,
--- one per listing.
local function with_clipboard(listings, tool, body)
	local names = { "clipboard.adapters.clipboard", "core.process.adapters.shell_runner",
		"core.ui.engine.display_server" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local s = { listed = 0, reads = 0 }
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function(name) return name == tool end,
		exec_checked = function(command)
			if ClipboardTargets.is_listing(command) then
				s.listed = s.listed + 1
				local types = listings[s.listed]
				return types ~= nil, types or "", nil
			end
			s.reads = s.reads + 1
			return true, "copied"
		end,
	}
	package.loaded["core.ui.engine.display_server"] = { is_wayland = function() return false end,
		is_x11 = function() return true end, kind = function() return "x11" end }
	local ok, detail = xpcall(function()
		body(helpers.load_module("clipboard.adapters.clipboard"), s)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(detail, 0) end
end

helpers.describe("Linux clipboard shown to the user", function()
	local TEXT = ClipboardTargets.TEXT_ONLY

	helpers.it("reads a plain text", function()
		with_clipboard({ TEXT, TEXT }, "xclip", function(clipboard)
			helpers.assert_eq({ clipboard.read_for_display() }, { "copied" })
		end)
	end)

	helpers.it("never reads what a password manager marked", function()
		with_clipboard({ TEXT .. HINT }, "xclip", function(clipboard, s)
			local text, reason = clipboard.read_for_display()
			helpers.assert_eq(text, nil)
			helpers.assert_eq(reason, "concealed")
			helpers.assert_eq(s.reads, 0, "the secret itself is not read")
		end)
	end)

	helpers.it("drops a text whose clipboard became a secret meanwhile", function()
		with_clipboard({ TEXT, TEXT .. HINT }, "xclip", function(clipboard)
			local text, reason = clipboard.read_for_display()
			helpers.assert_eq(text, nil)
			helpers.assert_eq(reason, "concealed")
		end)
	end)

	helpers.it("shows nothing where the types cannot be listed", function()
		with_clipboard({}, "xsel", function(clipboard, s)
			local text, reason = clipboard.read_for_display()
			helpers.assert_eq(text, nil)
			helpers.assert_eq(reason, "unreadable")
			helpers.assert_eq(s.reads, 0)
		end)
	end)
end)

helpers.describe("Linux hotstring editor bridge: requests", function()
	helpers.it("pushes the clipboard answer to the page", function()
		local names = { "clipboard.adapters.clipboard", "core.ui.ui.webview_manager" }
		local previous, scripts = {}, {}
		for _, name in ipairs(names) do previous[name] = package.loaded[name] end
		package.loaded["clipboard.adapters.clipboard"] = { read_for_display = function() return "a\"b" end }
		package.loaded["core.ui.ui.webview_manager"] = {
			eval_js = function(app, script) scripts[#scripts + 1] = { app, script }; return true end,
		}
		local ok, detail = xpcall(function()
			local bridge = helpers.load_module("hotstrings.ui.hotstring_editor.bridge")
			bridge.on_message({ action = "new_clipboard", data = { max_chars = 10 } }, {}, {})
			helpers.assert_eq(#scripts, 1)
			helpers.assert_eq(scripts[1][1], "hotstring_editor")
			helpers.assert_true(scripts[1][2]:find("newEntryClipboard({", 1, true) ~= nil)
			helpers.assert_true(scripts[1][2]:find('a\\"b', 1, true) ~= nil, "the text travels as JSON")
		end, debug.traceback)
		for _, name in ipairs(names) do package.loaded[name] = previous[name] end
		package.loaded["hotstrings.ui.hotstring_editor.bridge"] = nil
		if not ok then error(detail, 0) end
	end)

	helpers.it("keeps the editor's own file beside the personal hotstrings", function()
		local folder = os.tmpname()
		os.remove(folder)
		assert(require("core.process.adapters.shell_runner").run("/usr/bin/env mkdir " .. folder))
		local previous, answers = package.loaded["core.ui.ui.webview_manager"], {}
		package.loaded["core.ui.ui.webview_manager"] = {
			eval_js = function(_, script) answers[#answers + 1] = script; return true end,
		}
		local target = folder .. "/personal.editor.json"
		local ok, detail = xpcall(function()
			local bridge = helpers.load_module("hotstrings.ui.hotstring_editor.bridge")
			local state = { config = { get_config_dir = function() return folder end } }
			local function send(action, data) bridge.on_message({ action = action, data = data }, state, {}) end
			send("store_read", {})
			helpers.assert_true(answers[1]:find('"content":""', 1, true) ~= nil, "no file yet")
			send("store_write", { content = "first, longer" })
			send("store_write", { content = "second" })
			local file = assert(io.open(target, "rb"))
			helpers.assert_eq(file:read("*a"), "second")
			file:close()
			send("store_read", {})
			helpers.assert_true(answers[2]:find('"content":"second"', 1, true) ~= nil)
		end, debug.traceback)
		package.loaded["core.ui.ui.webview_manager"] = previous
		package.loaded["hotstrings.ui.hotstring_editor.bridge"] = nil
		os.remove(target)
		os.remove(folder)
		if not ok then error(detail, 0) end
	end)
end)

helpers.describe("Linux hotstring editor bridge: saves", function()
	helpers.it("answers a refused save, so the page keeps the draft it completes", function()
		local previous, scripts = package.loaded["core.ui.ui.webview_manager"], {}
		package.loaded["core.ui.ui.webview_manager"] = {
			eval_js = function(_, script) scripts[#scripts + 1] = script; return true end,
		}
		local ok, detail = xpcall(function()
			local bridge = helpers.load_module("hotstrings.ui.hotstring_editor.bridge")
			local reply = bridge.on_message({ action = "save", data = { sections_order = {}, sections = {} } }, {}, {})
			helpers.assert_eq(reply.saved, false)
			helpers.assert_true(scripts[1]:find('hotstringsSaved({"ok":false})', 1, true) ~= nil, scripts[1])
		end, debug.traceback)
		package.loaded["core.ui.ui.webview_manager"] = previous
		package.loaded["hotstrings.ui.hotstring_editor.bridge"] = nil
		if not ok then error(detail, 0) end
	end)
end)
