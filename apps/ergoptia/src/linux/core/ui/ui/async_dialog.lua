--- core/ui/ui/async_dialog.lua

--- ==============================================================================
--- MODULE: Asynchronous Native Dialogs (Linux)
--- DESCRIPTION:
--- Messages, questions and file choosers of the app's own dialog host
--- (core/ui/ui/native_dialog.lua) that never block the daemon: the loop watches
--- the child, so the grabbed keyboard keeps typing in the dialog, with the
--- emulation and the hotstrings. core/ui/ui/text_prompt.lua asks for a text.
---
--- FEATURES & RATIONALE:
--- 1. The answer arrives once, in the callback, whatever closed the dialog.
--- 2. A dialog that could not open answers like a canceled one, after an error
---    in the log: nobody was there to accept anything.
--- 3. A secret is never an argument, which every account can list: it reaches
---    the dialog in a private file the dialog deletes as it reads it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local NativeDialog = require("core.ui.ui.native_dialog")
local PrivateFile = require("core.fs.engine.private_file")
local Shell = require("core.process.adapters.shell_runner")
local WindowTitles = require("core.ui._generated.window_titles")

local LOG = "core.ui.ui.async_dialog"

--- Opens one dialog.
--- @param title string Already-translated window title, for the log too.
--- @param words table The host's arguments after its title.
--- @param on_result function (accepted, stdout), once; no stdout when it did not open.
local function open(title, words, on_result)
	local interpreter, host = NativeDialog.argv()
	local args = { host, "--title=" .. WindowTitles.compose(title) }
	for _, word in ipairs(words) do args[#args + 1] = word end
	local handle, refusal = Shell.run_async(interpreter, args, { timeout_ms = NativeDialog.UNATTENDED_DIALOG_TIMEOUT_MS }, function(result)
		if result.ok ~= true and result.code ~= NativeDialog.EXIT_CANCELLED then
			Logger.error(LOG, "The dialog '%s' failed: %s.", tostring(title), tostring(result.error))
		end
		on_result(result.ok == true, tostring(result.stdout))
	end)
	if not handle then
		Logger.error(LOG, "The dialog '%s' could not open: %s.", tostring(title), tostring(refusal))
		on_result(false)
	end
end

--- Asks a yes/no question. Enter and Escape both answer no.
--- @param title string
--- @param text string Plain text.
--- @param ok string Label of the accepting button.
--- @param cancel string
--- @param on_answer function Receives a boolean.
function M.confirm(title, text, ok, cancel, on_answer)
	open(title, { "--question", "--no-markup", "--default-cancel", "--text=" .. text, "--ok-label=" .. ok,
		"--cancel-label=" .. cancel }, on_answer)
end

--- Asks which of two things to do, or neither. Enter answers the first, Escape neither.
--- @param title string
--- @param text string Plain text.
--- @param choices table Two different labels, the default first.
--- @param cancel string
--- @param on_answer function Receives 1, 2 or nil.
function M.choose_among(title, text, choices, cancel, on_answer)
	assert(#choices == 2 and choices[1] ~= choices[2], "a question offers two different choices")
	open(title, { "--question", "--no-markup", "--text=" .. text, "--ok-label=" .. choices[1],
		"--extra-button=" .. choices[2], "--cancel-label=" .. cancel }, function(accepted, stdout)
			-- The extra button answers like a canceled question, with its label
			local extra = not accepted and tostring(stdout):gsub("\n$", "") == choices[2]
			on_answer(accepted and 1 or extra and 2 or nil)
		end)
end

--- Shows a message.
--- @param kind string "info", "warning" or "error"
--- @param title string
--- @param text string Plain text.
--- @param on_closed function|nil Called once it is closed, or could not open.
function M.message(kind, title, text, on_closed)
	assert(kind == "info" or kind == "warning" or kind == "error", "unknown message kind")
	open(title, { "--" .. kind, "--no-markup", "--text=" .. text }, on_closed or function() end)
end

--- Asks a question whose text no argument may hold.
--- @param title string
--- @param text string Plain text, the secret in it.
--- @param ok string
--- @param cancel string
--- @param on_answer function Receives a boolean.
--- @param runtime_dir string|nil The session's private folder (test seam).
function M.confirm_secret(title, text, ok, cancel, on_answer, runtime_dir)
	runtime_dir = runtime_dir or os.getenv("XDG_RUNTIME_DIR")
	if type(runtime_dir) ~= "string" or runtime_dir:sub(1, 1) ~= "/" then
		-- The driver's own state folder is private too, only not in memory
		runtime_dir = require("settings.engine.paths").state_home()
	end
	local random = assert(io.open("/dev/urandom", "rb"))
	local name = assert(random:read(16)):gsub(".", function(ch) return string.format("%02x", ch:byte()) end)
	random:close()
	local path = runtime_dir .. "/ergopti-dialog-" .. name
	local written, reason = PrivateFile.create(path, text)
	if not written then
		Logger.error(LOG, "The dialog '%s' could not open: %s.", tostring(title), tostring(reason))
		return on_answer(false)
	end
	open(title, { "--question", "--no-markup", "--default-cancel", "--text-file=" .. path, "--ok-label=" .. ok,
		"--cancel-label=" .. cancel }, function(accepted)
		-- Gone already, unless the dialog never started
		os.remove(path)
		on_answer(accepted)
	end)
end

--- Asks for one path.
--- @param title string
--- @param options table { folder = boolean, save = boolean, filter = "*.ext", start = path the chooser opens on }
--- @param on_answer function Receives the absolute path, or nil.
function M.choose_path(title, options, on_answer)
	local words = { "--file-selection" }
	if options.folder then words[#words + 1] = "--directory" end
	if options.save then
		words[#words + 1] = "--save"
		words[#words + 1] = "--confirm-overwrite"
	end
	if options.filter then words[#words + 1] = "--file-filter=" .. options.filter end
	if options.start then words[#words + 1] = "--filename=" .. options.start end
	open(title, words, function(accepted, stdout)
		-- One LF ends the answer; another belongs to the name, which a path may not hold here
		local path = accepted and stdout:gsub("\n$", "") or nil
		if path and (path:sub(1, 1) ~= "/" or path:find("[%z\1-\31]")) then path = nil end
		on_answer(path)
	end)
end

return M
