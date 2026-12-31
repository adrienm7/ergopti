--- tests/unit/core/ui/webview/test_async_dialog.lua

--- ==============================================================================
--- MODULE: Asynchronous Native Dialogs
--- DESCRIPTION:
--- The arguments core/ui/ui/async_dialog.lua starts the dialog host with, and
--- what its callers learn. A secret must never be among them: every account of
--- the computer can list the arguments of a running program.
--- ==============================================================================

local h = require("tests.helpers")
local Dialog = h.load_module("core.ui.ui.async_dialog")
local NativeDialog = require("core.ui.ui.native_dialog")
local Shell = require("core.process.adapters.shell_runner")

--- Runs a case over a scripted dialog host.
--- @param answer function (args) -> the child's result, or nil to refuse its start.
--- @param body function
local function with_host(answer, body)
	local argv, run = NativeDialog.argv, Shell.run_async
	NativeDialog.argv = function() return "/lua", "/host" end
	Shell.run_async = function(_, args, _, on_done)
		local result = answer(args)
		if result == nil then return nil, "refused" end
		on_done(result)
		return {}
	end
	local ok, failure = pcall(body)
	NativeDialog.argv, Shell.run_async = argv, run
	if not ok then error(failure, 0) end
end

--- What the last callback received.
local function answer_of(start)
	local got
	start(function(value) got = { value } end)
	return assert(got, "the callback runs once")[1]
end

h.describe("asynchronous native dialogs (vault-dialog)", function()
	h.it("(vault-dialog) shows a secret from a private file, and leaves no file behind", function()
		local folder = assert(os.getenv("TMPDIR") or "/tmp")
		local seen
		with_host(function(args)
			h.assert_eq(args[2], "--title=" .. require("core.ui._generated.window_titles").compose("T"))
			for _, word in ipairs(args) do
				h.assert_nil(word:find("SECRET", 1, true), "the secret is no argument")
				local path = word:match("^%-%-text%-file=(.*)$")
				if path then
					local file = assert(io.open(path, "rb"))
					seen = { path = path, text = file:read("*a") }
					file:close()
				end
			end
			return { ok = true, code = 0, stdout = "" }
		end, function()
			h.assert_eq(answer_of(function(done) Dialog.confirm_secret("T", "SECRET", "Copy", "Close", done, folder) end), true)
		end)
		h.assert_eq(seen.text, "SECRET")
		h.assert_nil(io.open(seen.path, "rb"), "a dialog that never read it leaves nothing either")
	end)

	h.it("(vault-dialog) answers no when the dialog is closed or cannot open", function()
		for _, result in ipairs({ { ok = false, code = 1, stdout = "" }, false }) do
			with_host(function() return result or nil end, function()
				h.assert_eq(answer_of(function(done) Dialog.confirm("T", "a", "Yes", "No", done) end), false)
				h.assert_nil(answer_of(function(done) Dialog.choose_path("T", {}, done) end))
			end)
		end
	end)

	h.it("(vault-dialog) returns one absolute path and refuses anything else", function()
		for output, expected in pairs({ ["/home/me/a file\n"] = "/home/me/a file", ["relative\n"] = false,
			["/two\nlines\n"] = false }) do
			with_host(function() return { ok = true, code = 0, stdout = output } end, function()
				h.assert_eq(answer_of(function(done) Dialog.choose_path("T", { save = true }, done) end) or false, expected)
			end)
		end
	end)
end)
