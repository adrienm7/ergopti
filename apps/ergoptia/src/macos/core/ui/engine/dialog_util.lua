--- core/ui/engine/dialog_util.lua

--- ==============================================================================
--- MODULE: Dialog Util
--- DESCRIPTION:
--- Native dialog wrappers that always bring Hammerspoon to the front
--- before showing a modal. macOS only routes Return/Escape to the dialog's
--- default/cancel button when the owning app is frontmost — without an explicit
--- focus step, dialogs opened from a menubar click appear behind the current
--- app and Enter is captured by whatever the user was typing in instead.
---
--- FEATURES & RATIONALE:
--- 1. Single Source of Truth: Every dialog in the codebase goes through one
---    helper, so the "focus before open" rule cannot drift from site to site.
--- 2. Native captions: Wrappers use hs.dialog.* where its API admits a title;
---    application selection uses the existing in-process hs.osascript port.
--- 3. Safe Focus: hs.focus is wrapped in pcall so a transient focus failure
---    (rare but possible during app-switch races) never prevents the dialog
---    from opening.
--- 4. More than two buttons: an error that offers several fixes needs more
---    buttons than hs.dialog.blockAlert holds, so choose() asks through an
---    AppleScript alert (three buttons) or, beyond that, a list.
--- ==============================================================================

local hs = hs

local Logger         = require("core.logger.engine.logger")
local ModalJavascript = require("core.ui.adapters.modal_javascript")
local ShellRunner    = require("core.process.adapters.shell_runner")
local TimerScheduler = require("core.events.timer_scheduler")
local RunningApplication = require("platform.focus.running_application")
local text_utils     = require("core.text.engine.utils")
local WindowTitles   = require("core.ui.engine.window_titles")
local JsonCodec      = require("core.fs.adapters.json_codec")
local WrapSymbolInput = require("keyboard.engine.wrap_symbol_input")

-- Absolute path: this process does not inherit the login shell's PATH.
local OPEN_BIN = "/usr/bin/open"
local LOG    = "dialog_util"

local M = {}
local focus_timer_state = {}

--- Cancels one exact deferred-focus timer and retains failed cleanup for retry.
--- @param handle table TimerScheduler handle.
--- @return boolean settled True only when the native timer was released.
local function cancel_focus_timer(handle)
	focus_timer_state[handle] = false
	local ok, result_or_err = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if ok and result_or_err == true then
		focus_timer_state[handle] = nil
		return true
	end
	focus_timer_state[handle] = false
	Logger.error(LOG, "Deferred dialog-focus timer cleanup remains pending: %s.",
		tostring(result_or_err))
	return false
end

--- Retries only rejected/fired timer cleanup; committed pending nudges stay live.
local function retry_focus_timer_cleanup()
	local snapshot = {}
	for handle, committed in pairs(focus_timer_state) do
		if committed ~= true then snapshot[#snapshot + 1] = handle end
	end
	for _, handle in ipairs(snapshot) do cancel_focus_timer(handle) end
end





-- ==========================================
-- ==========================================
-- ======= 1/ Focused Dialog Wrappers =======
-- ==========================================
-- ==========================================

--- Brings Hammerspoon to the front so the next modal dialog receives keyboard
--- focus. Wrapped in pcall because hs.focus can briefly fail during app
--- transitions and we never want that to stop the caller from opening its
--- dialog.
---
--- @param defer_open boolean|nil True only for the NON-BLOCKING wrapper. The
---   deferred `open` below cannot run before a modal dialog is dismissed — the
---   dialog owns the runloop — so for the blocking wrappers it is dead with
---   respect to its purpose while keeping its side effect: it fires after the
---   user has dismissed the dialog and moved on, and raises Hammerspoon over
---   whatever they switched to. Two synchronous do_focus() calls are what
---   actually focuses the dialog; this third mechanism only helps the case where
---   the runloop keeps turning.
local function focus_hammerspoon(defer_open)
	retry_focus_timer_cleanup()
	local function do_focus()
		local ok, err = pcall(function() return hs.focus(true) end)
		if not ok then
			Logger.debug(LOG, "hs.focus raised before dialog: %s.", tostring(err))
		end
		pcall(function()
			local app = RunningApplication.current()
			if app then app:activate(true) end
		end)
	end

	do_focus()
	do_focus()
	-- Third mechanism: raise the app again a tenth of a second later, for the case
	-- where the dialog was opened from a menubar click and the click itself steals
	-- focus back after the two calls above.
	--
	-- It only reaches a dialog whose runloop keeps turning. hs.dialog.blockAlert
	-- and hs.dialog.textPrompt park the main thread and its default runloop until
	-- the user dismisses them, so a timer armed here cannot fire until after
	-- dismissal — at which point there is no dialog left to focus and the raise
	-- lands on whatever the user switched to instead. That is why only the
	-- non-blocking wrapper asks for it.
	if not defer_open then return end
	local schedule_ok, handle_or_err, committed = xpcall(function()
		local bundlePath = hs.processInfo.bundlePath
		if bundlePath then
			-- Asynchronous, and argv rather than a shell string. `open` waits on
			-- Launch Services, so the blocking form parked the single runloop for that
			-- whole window immediately before putting up a modal dialog — the one
			-- moment the driver can least afford to stop servicing the keyboard tap.
			-- The argv form also retires the hand-rolled single-quote escaping, which
			-- duplicated text_utils.shell_quote and covered only the quote.
			--
			-- The GC pitfall the old comment worried about is handled by the spawner:
			-- it pins the task in its own long-lived table before starting it and
			-- releases it in the completion callback.
			local candidate = nil
			local handle, timer_committed = TimerScheduler.after(require("core.timing.engine.timings").sec("ui", "dialog_focus_delay_ms"), function()
				if focus_timer_state[candidate] ~= true then return end
				focus_timer_state[candidate] = false
				if candidate.timer == nil then
					focus_timer_state[candidate] = nil
				else
					cancel_focus_timer(candidate)
				end
				local spawn_handle = ShellRunner.spawn(OPEN_BIN, { bundlePath })
				if spawn_handle then spawn_handle.start() end
			end)
			candidate = handle
			return handle, timer_committed
		end
		return nil, false
	end, debug.traceback)
	local candidate = handle_or_err
	if type(candidate) == "table" then focus_timer_state[candidate] = committed == true end
	if not schedule_ok or type(candidate) ~= "table" or committed ~= true then
		if type(candidate) == "table" then cancel_focus_timer(candidate) end
		Logger.error(LOG, "Deferred dialog-focus timer could not be committed: %s.",
			tostring(handle_or_err))
		return false
	end
	return true, candidate
end

--- Focus-aware wrapper around hs.dialog.blockAlert.
--- Returns whatever hs.dialog.blockAlert returns (clicked button name).
--- @return string The text of the button that was clicked.
function M.block_alert(...)
	focus_hammerspoon()
	return Logger.run_modal(hs.dialog.blockAlert, ...)
end

--- Focus-aware wrapper around hs.dialog.textPrompt.
--- Returns whatever hs.dialog.textPrompt returns (clicked button + text).
--- @return string The text of the button that was clicked.
--- @return string The text entered by the user.
function M.text_prompt(...)
	focus_hammerspoon()
	return Logger.run_modal(hs.dialog.textPrompt, ...)
end

-- An NSAlert whose OK button follows its text field: a JavaScript for
-- Automation script run in process, like the AppleScript panels above. The
-- field's NSControlTextDidChangeNotification re-runs the shared character rule
-- on every edit; the observer is removed before the script returns, so no
-- callback outlives its script. ergoptiCountCharacters is the caret-step rule
-- of _shared/keyboard/engine/wrap_symbol_input.lua, which hands it its ranges;
-- the test-wrap-symbol-input JS gate replays the shared corpus through it.
M.SYMBOL_PROMPT_JS = [==[
ObjC.import('Cocoa');
function ergoptiCountCharacters(text, ranges) {
	var count = 0, previous = -1, regionalOpen = false, afterJoiner = false;
	for (var character of text) {
		var code = character.codePointAt(0);
		var regional = code >= 0x1f1e6 && code <= 0x1f1ff;
		var extendsCluster = code === 0x200d || ranges.some(function (range) { return code >= range[0] && code <= range[1]; });
		var joins = previous >= 0 && (extendsCluster || afterJoiner
			|| (previous === 0x0d && code === 0x0a) || (regional && regionalOpen));
		if (!joins) count += 1;
		regionalOpen = regional && !(joins && regionalOpen);
		afterJoiner = code === 0x200d;
		previous = code;
	}
	return count;
}
function ergoptiAcceptsSymbol(text, options) {
	if (options.allowEmpty && text === '') return true;
	if (/[\u0000-\u001f\u007f-\u009f]/.test(text)) return false;
	return ergoptiCountCharacters(text, options.ranges) === 1;
}
function ergoptiSymbolPrompt(options) {
	var alert = $.NSAlert.alloc.init;
	alert.messageText = $(options.title);
	alert.informativeText = $(options.message);
	var okButton = alert.addButtonWithTitle($(options.ok));
	alert.addButtonWithTitle($(options.cancel));
	var field = $.NSTextField.alloc.initWithFrame($.NSMakeRect(0, 0, 260, 24));
	alert.accessoryView = field;
	var refresh = function () { okButton.enabled = ergoptiAcceptsSymbol(field.stringValue.js, options); };
	var center = $.NSNotificationCenter.defaultCenter;
	var observer = center.addObserverForNameObjectQueueUsingBlock(
		$('NSControlTextDidChangeNotification'), field, $.NSOperationQueue.mainQueue, function () { refresh(); });
	try {
		refresh();
		alert.layout;
		alert.window.initialFirstResponder = field;
		var response = alert.runModal;
		if (response !== 1000) return JSON.stringify({ button: 'cancel' });
		return JSON.stringify({ button: 'ok', value: field.stringValue.js });
	} finally {
		center.removeObserver(observer);
	}
}
]==]

--- Builds the in-process script of the live-validated symbol prompt.
--- @param title string Translated, brandless title.
--- @param message string Translated question.
--- @param allow_empty boolean Whether an empty answer is accepted.
--- @param ok_label string Label of the OK button.
--- @param cancel_label string Label of the cancel button.
--- @return string script
function M.symbol_prompt_script(title, message, allow_empty, ok_label, cancel_label)
	local options = JsonCodec.encode({
		title = WindowTitles.compose(title), message = message, ok = ok_label, cancel = cancel_label,
		allowEmpty = allow_empty == true, ranges = WrapSymbolInput.CLUSTER_EXTENDERS,
	})
	assert(type(options) == "string", "the symbol prompt options must encode")
	return M.SYMBOL_PROMPT_JS .. "\nergoptiSymbolPrompt(" .. options .. ");\n"
end

--- Focus-aware wrap-symbol prompt: OK stays disabled until the field holds an
--- answer the shared rule accepts (one user-perceived character, or nothing
--- when allow_empty). Modal, like text_prompt, and returns the same pair.
--- @param title string Translated, brandless title.
--- @param message string Translated question.
--- @param allow_empty boolean Whether an empty answer is accepted.
--- @param ok_label string Label of the OK button.
--- @param cancel_label string Label of the cancel button.
--- @return string button The label of the button that closed the dialog.
--- @return string text The text typed ("" when cancelled).
function M.symbol_prompt(title, message, allow_empty, ok_label, cancel_label)
	focus_hammerspoon()
	local ok, result = ModalJavascript.run(
		M.symbol_prompt_script(title, message, allow_empty, ok_label, cancel_label))
	if ok ~= true or type(result) ~= "string" then
		error("dialog_util.symbol_prompt: the native symbol prompt failed", 2)
	end
	local answer, decode_error = JsonCodec.decode(result)
	if decode_error or type(answer) ~= "table" then
		error("dialog_util.symbol_prompt: the native symbol prompt answered no JSON object", 2)
	end
	if answer.button ~= "ok" then return cancel_label, "" end
	if type(answer.value) ~= "string" then
		error("dialog_util.symbol_prompt: the native symbol prompt answered OK without text", 2)
	end
	return ok_label, answer.value
end

-- An AppleScript alert holds three buttons: the cancel one and two choices
local MAX_ALERT_CHOICES = 2

--- Quotes a list of labels as an AppleScript list literal, ready to sit in a
--- string.format pattern: a "%" in a label (a model name) is doubled.
--- @param labels table Array of strings.
--- @return string
local function applescript_list(labels)
	local quoted = {}
	for index, label in ipairs(labels) do
		quoted[index] = '"' .. text_utils.applescript_escape(label) .. '"'
	end
	return (("{" .. table.concat(quoted, ", ") .. "}"):gsub("%%", "%%%%"))
end

--- Builds the AppleScript that asks for one of several choices. Up to two are
--- buttons of one alert, the first the default at the right; more are a list,
--- because an alert holds three buttons at most. Both return the chosen label,
--- or "" when the user cancels.
--- @param title string Window title.
--- @param message string Text above the choices.
--- @param choices table Labels, the preferred first.
--- @param cancel_label string Label of the cancel button.
--- @param ok_label string Label of the list's confirm button.
--- @return string script
function M.choose_script(title, message, choices, cancel_label, ok_label)
	title = WindowTitles.compose(title)
	if #choices <= MAX_ALERT_CHOICES then
		-- AppleScript lays the buttons out from left to right
		local buttons = { cancel_label }
		for index = #choices, 1, -1 do buttons[#buttons + 1] = choices[index] end
		return text_utils.applescript_format([[
try
	set answer to display dialog "%s" with title "%s" buttons ]] .. applescript_list(buttons)
			.. [[ default button "%s" cancel button "%s" with icon caution
	return button returned of answer
on error number -128
	return ""
end try]], message, title, choices[1], cancel_label)
	end
	return text_utils.applescript_format([[
set picked to choose from list ]] .. applescript_list(choices)
		.. [[ with title "%s" with prompt "%s" default items {"%s"} OK button name "%s" cancel button name "%s"
if picked is false then return ""
return item 1 of picked]], title, message, choices[1], ok_label, cancel_label)
end

--- Focus-aware choice among several labelled fixes, with a cancel button.
--- Modal like block_alert: opened from a menu or a notification click, never
--- from the keyboard tap.
--- @param title string Window title.
--- @param message string Text above the choices.
--- @param choices table Non-empty array of distinct labels, the preferred first.
--- @param cancel_label string Label of the cancel button.
--- @param ok_label string Label of the confirm button when the choices are a list.
--- @return integer|nil index The chosen label's index, nil when cancelled.
function M.choose(title, message, choices, cancel_label, ok_label)
	if type(choices) ~= "table" or #choices == 0 then
		error("dialog_util.choose: at least one choice is required", 2)
	end
	local seen = { [cancel_label] = true }
	for _, label in ipairs(choices) do
		if type(label) ~= "string" or label == "" or seen[label] then
			error("dialog_util.choose: choices must be distinct non-empty labels", 2)
		end
		seen[label] = true
	end
	for _, value in ipairs({ title, message, cancel_label, ok_label }) do
		if type(value) ~= "string" or value == "" then
			error("dialog_util.choose: title, message and button labels are required", 2)
		end
	end
	focus_hammerspoon()
	local ok, answer, raw = Logger.run_modal(hs.osascript.applescript,
		M.choose_script(title, message, choices, cancel_label, ok_label))
	if ok ~= true or type(answer) ~= "string" then
		error("dialog_util.choose: the dialog failed: " .. tostring(raw), 2)
	end
	if answer == "" then return nil end
	for index, label in ipairs(choices) do
		if label == answer then return index end
	end
	error("dialog_util.choose: the dialog answered an unknown choice", 2)
end

--- The folder the application chooser opens on.
local APPLICATIONS_DIR = "/Applications"

--- Builds the native application-only panel through the in-process AppleScript port.
--- Hammerspoon's chooseFileOrFolder API has no caption argument.
--- @param message string The panel's unchanged message.
--- @param title string|nil The translated, brandless parameter title.
--- @return string script The escaped native panel source.
function M.application_picker_script(message, title)
	return text_utils.applescript_format([[
use framework "AppKit"
use scripting additions
set panel to current application's NSOpenPanel's openPanel()
panel's setTitle:"%s"
panel's setMessage:"%s"
panel's setDirectoryURL:(current application's NSURL's fileURLWithPath:"%s")
panel's setCanChooseFiles:true
panel's setCanChooseDirectories:false
panel's setAllowsMultipleSelection:false
panel's setAllowedFileTypes:{"app"}
panel's setResolvesAliases:true
set response to panel's runModal()
if response is not (current application's NSModalResponseOK) then return missing value
set chosenURLs to panel's |URLs|()
if (chosenURLs's |count|()) is 0 then return missing value
set chosenURL to chosenURLs's firstObject()
return (chosenURL's |path|()) as text
]], WindowTitles.compose(title), message, APPLICATIONS_DIR)
end

--- Focus-aware application chooser: an open panel on /Applications that
--- accepts application bundles only. Modal, like text_prompt, and opened from
--- a menu, never from the keyboard tap.
--- @param message string The panel's message.
--- @param title string|nil The translated, brandless parameter title.
--- @return string|nil path The chosen .app path, nil when cancelled.
function M.choose_application(message, title)
	focus_hammerspoon()
	local ok, path = Logger.run_modal(hs.osascript.applescript,
		M.application_picker_script(message, title))
	if ok ~= true then
		error("dialog_util.choose_application: the native application picker failed", 2)
	end
	return type(path) == "string" and path ~= "" and path or nil
end

--- The folder the file-or-folder chooser opens on when no stored path exists: the user's home.
local HOME_DIR = os.getenv("HOME") or "/"

--- The folder the open_path chooser opens on: the stored path's, as on Windows
--- and Linux, so editing a binding starts from the item it opens today. A
--- stored file opens its folder (the panel's directory must be a folder); a
--- path that is gone or cannot be inspected opens the home folder.
--- @param stored string|nil The stored absolute path, nil when none is stored.
--- @param followed_mode function|nil fn(path) -> status, mode (tests); file_system.followed_mode.
--- @return string directory Absolute folder.
function M.path_picker_directory(stored, followed_mode)
	if type(stored) ~= "string" or stored:sub(1, 1) ~= "/" then return HOME_DIR end
	followed_mode = followed_mode or require("core.fs.adapters.file_system").followed_mode
	local status, mode = followed_mode(stored)
	if status ~= "present" then return HOME_DIR end
	if mode == "directory" then return stored end
	local parent = stored:match("^(.*)/[^/]+/*$")
	if parent == nil then return HOME_DIR end
	return parent == "" and "/" or parent
end

--- Builds the native file-or-folder panel of the open_path editor through the
--- in-process AppleScript port: any file or folder may be chosen, and an alias
--- resolves to the item it names.
--- @param message string The panel's unchanged message.
--- @param title string|nil The translated, brandless parameter title.
--- @param directory string|nil The folder it opens on; the home folder when nil.
--- @return string script The escaped native panel source.
function M.path_picker_script(message, title, directory)
	return text_utils.applescript_format([[
use framework "AppKit"
use scripting additions
set panel to current application's NSOpenPanel's openPanel()
panel's setTitle:"%s"
panel's setMessage:"%s"
panel's setDirectoryURL:(current application's NSURL's fileURLWithPath:"%s")
panel's setCanChooseFiles:true
panel's setCanChooseDirectories:true
panel's setAllowsMultipleSelection:false
panel's setTreatsFilePackagesAsDirectories:false
panel's setResolvesAliases:true
set response to panel's runModal()
if response is not (current application's NSModalResponseOK) then return missing value
set chosenURLs to panel's |URLs|()
if (chosenURLs's |count|()) is 0 then return missing value
set chosenURL to chosenURLs's firstObject()
return (chosenURL's |path|()) as text
]], WindowTitles.compose(title), message, directory or HOME_DIR)
end

--- Focus-aware file-or-folder chooser for the open_path editor. Modal, like
--- choose_application, and opened from a menu, never from the keyboard tap.
--- @param message string The panel's message.
--- @param title string|nil The translated, brandless parameter title.
--- @param stored string|nil The stored path the panel opens on (its folder for a file).
--- @return string|nil path The chosen path, nil when cancelled.
function M.choose_path(message, title, stored)
	focus_hammerspoon()
	local ok, path = Logger.run_modal(hs.osascript.applescript,
		M.path_picker_script(message, title, M.path_picker_directory(stored)))
	if ok ~= true then
		error("dialog_util.choose_path: the native file-or-folder picker failed", 2)
	end
	return type(path) == "string" and path ~= "" and path or nil
end

--- Builds the native open panel of the layout editor: one layout file of the
--- given types (an Ergopti source, a .keylayout or another tool's layout
--- file), from the user's home. The layout manager webview cannot rely on
--- <input type="file"> (WKWebView needs a UI delegate for it), so the host
--- opens the file itself.
--- @param message string The panel's unchanged message.
--- @param title string|nil The translated, brandless parameter title.
--- @param extensions table The file types, lowercase (source.pick_extensions of the layout defaults).
--- @return string script The escaped native panel source.
function M.layout_source_picker_script(message, title, extensions)
	if type(extensions) ~= "table" or #extensions == 0 then
		error("dialog_util.layout_source_picker_script: no file type to offer", 2)
	end
	local types = {}
	for _, extension in ipairs(extensions) do
		-- Checked before it enters the script, so a type can never break out of its quotes.
		if type(extension) ~= "string" or not extension:match("^[a-z_]+$") then
			error("dialog_util.layout_source_picker_script: a file type is not a lowercase extension", 2)
		end
		types[#types + 1] = '"' .. extension .. '"'
	end
	return text_utils.applescript_format([[
use framework "AppKit"
use scripting additions
set panel to current application's NSOpenPanel's openPanel()
panel's setTitle:"%s"
panel's setMessage:"%s"
panel's setDirectoryURL:(current application's NSURL's fileURLWithPath:"%s")
panel's setCanChooseFiles:true
panel's setCanChooseDirectories:false
panel's setAllowsMultipleSelection:false
panel's setAllowedFileTypes:{]] .. table.concat(types, ", ") .. [[}
panel's setResolvesAliases:true
set response to panel's runModal()
if response is not (current application's NSModalResponseOK) then return missing value
set chosenURLs to panel's |URLs|()
if (chosenURLs's |count|()) is 0 then return missing value
set chosenURL to chosenURLs's firstObject()
return (chosenURL's |path|()) as text
]], WindowTitles.compose(title), message, HOME_DIR)
end

--- Focus-aware open panel of the layout editor. Modal, like choose_path, and
--- opened from a page button, never from the keyboard tap.
--- @param message string The panel's message.
--- @param title string|nil The translated, brandless parameter title.
--- @param extensions table The file types the panel offers.
--- @return string|nil path The chosen file, nil when cancelled.
function M.choose_layout_source(message, title, extensions)
	local script = M.layout_source_picker_script(message, title, extensions)
	focus_hammerspoon()
	local ok, path = Logger.run_modal(hs.osascript.applescript, script)
	if ok ~= true then
		error("dialog_util.choose_layout_source: the native open panel failed", 2)
	end
	return type(path) == "string" and path ~= "" and path or nil
end

-- hs.dialog.alert(x, y, callback, message, informativeText, buttonOne,
-- buttonTwo, style): at most eight arguments, the optional ones strings.
local ALERT_MAX_ARGS = 8

--- Refuses a call that does not have hs.dialog.alert's shape, before anything
--- is focused or shown. A caller once passed hs.alert.show's (message,
--- duration): the native call raised deep inside and took its caller down.
--- @param args table table.pack of the call's arguments.
local function assert_alert_shape(args)
	local x, y, callback, message = args[1], args[2], args[3], args[4]
	if type(x) ~= "number" or type(y) ~= "number" or type(callback) ~= "function"
		or type(message) ~= "string" then
		error(string.format("dialog_util.alert(x, y, callback, message, ...) called with (%s, %s, %s, %s)",
			type(x), type(y), type(callback), type(message)), 3)
	end
	if args.n > ALERT_MAX_ARGS then
		error(string.format("dialog_util.alert takes at most %d arguments, got %d", ALERT_MAX_ARGS, args.n), 3)
	end
	for index = 5, args.n do
		if args[index] ~= nil and type(args[index]) ~= "string" then
			error(string.format("dialog_util.alert argument %d must be a string or nil, got %s",
				index, type(args[index])), 3)
		end
	end
end

--- Focus-aware wrapper around hs.dialog.alert (the non-blocking variant).
--- Focusing is still useful so the alert renders on top of the user's current
--- app and its auto-dismiss / button-click behaviour is predictable.
--- @param ... any hs.dialog.alert's arguments: x, y, callback, message,
---        then the optional informativeText, buttonOne, buttonTwo and style.
function M.alert(...)
	local args = table.pack(...)
	assert_alert_shape(args)
	-- The only wrapper whose dialog does not park the runloop, so the only one
	-- the deferred raise can reach in time to do what it is for.
	local _, focus_timer = focus_hammerspoon(true)
	local callback = args[3]
	local function retire_focus_timer()
		local handle = focus_timer
		focus_timer = nil
		if handle ~= nil then cancel_focus_timer(handle) end
	end
	if type(callback) == "function" then
		args[3] = function(...)
			-- The native wrapper deletes its alert before delivering this callback.
			-- Revoke the delayed raise before user work can restore another app.
			retire_focus_timer()
			return callback(...)
		end
	end
	local result = table.pack(pcall(hs.dialog.alert, table.unpack(args, 1, args.n)))
	if not result[1] then
		retire_focus_timer()
		error(result[2], 0)
	end
	return table.unpack(result, 2, result.n)
end

return M
