--- tests/unit/core/ui/webview/test_native_dialog_command.lua

--- ==============================================================================
--- MODULE: Native Dialog Command
--- DESCRIPTION:
--- The words that start Ergopti's dialog host, the exit status read back from
--- os.execute and the escaping of a markup dialog's text.
--- ==============================================================================

local h = require("tests.helpers")
local Native = h.load_module("core.ui.ui.native_dialog")

--- Seams naming an interpreter and a driver root.
local function deps(interpreter, root)
	return {
		exepath = function() return interpreter end,
		driver_root = function() return root end,
		quote = function(value) return "<" .. value .. ">" end,
	}
end

h.describe("native dialog command", function()
	h.it("starts the driver's host with the daemon's interpreter", function()
		local seams = deps("/opt/luajit", "/srv/driver")
		h.assert_eq({ Native.argv(seams) }, { "/opt/luajit", "/srv/driver/core/ui/ui/dialog_host.lua" })
		h.assert_eq(Native.command(seams), "</opt/luajit> </srv/driver/core/ui/ui/dialog_host.lua>")
	end)

	h.it("refuses a path that is not absolute", function()
		for _, case in ipairs({ { nil, "/r" }, { "luajit", "/r" }, { 4, "/r" }, { "/l", nil }, { "/l", "r" }, { "/l", 4 } }) do
			local ok, failure = pcall(Native.argv, deps(case[1], case[2]))
			h.assert_eq(ok, false)
			h.assert_contains(tostring(failure), "the native dialog needs")
		end
	end)

	h.it("uses the daemon's own executable, root and shell quoting", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local exepath = require("luv").exepath()
		local root = require("core.fs.engine.paths").driver_root()
		h.assert_eq({ Native.argv() }, { exepath, root .. "/" .. Native.HOST })
		h.assert_eq(Native.command(), quote(exepath) .. " " .. quote(root .. "/" .. Native.HOST))
		local file = io.open(root .. "/" .. Native.HOST, "rb")
		h.assert_not_nil(file, "the host exists where the command points")
		file:close()
	end)

	h.it("reads an exit code from either interpreter's os.execute", function()
		local cases = {
			{ { true }, 0 },
			{ { nil, "exit", 3 }, 3 },
			{ { nil, "signal", 9 }, nil },
			{ { nil, "exit", "3" }, nil },
			{ { 0 }, 0 },
			{ { 256 }, 1 },
			{ { 512 }, 2 },
			{ { 69 * 256 }, 69 },
			{ { 255 * 256 }, 255 },
			{ { 1 }, nil },
			{ { 255 }, nil },
			{ { 257 }, nil },
			{ { -256 }, nil },
			{ { 256.5 }, nil },
			{ { "256" }, nil },
			{ { false }, nil },
		}
		for index, case in ipairs(cases) do
			local status, how, code = case[1][1], case[1][2], case[1][3]
			h.assert_eq(Native.exit_code(status, how, code), case[2], "case " .. index)
		end
	end)

	h.it("escapes every markup character, the ampersand first", function()
		h.assert_eq(Native.plain_markup("a<b>&<c>&"), "a&lt;b&gt;&amp;&lt;c&gt;&amp;")
		h.assert_eq(Native.plain_markup(12), "12")
		h.assert_eq(select("#", Native.plain_markup("&")), 1, "no substitution count")
	end)

	h.it("names the statuses and the life of an unattended dialog", function()
		h.assert_eq(Native.EXIT_CANCELLED, 1)
		h.assert_eq(Native.EXIT_UNAVAILABLE, 69)
		h.assert_eq(Native.UNATTENDED_DIALOG_TIMEOUT_MS, 86400000)
	end)
end)
