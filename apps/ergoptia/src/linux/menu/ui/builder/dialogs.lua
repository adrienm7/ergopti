--- menu/ui/builder/dialogs.lua

--- ==============================================================================
--- MODULE: Linux Menu Dialogs
--- DESCRIPTION:
--- The native dialogs (Ergopti's own, core/ui/ui/native_dialog.lua), prompts and
--- binding helpers the tray's section builders share: placeholder filling, shell quoting, exit-status normalisation, text
--- prompts, error and information messages, the yes/no question, and the action
--- picker and slot-binding rows.
--- ==============================================================================

local M = {}

local WindowTitles = require("core.ui.engine.window_titles")
local Logger = require("core.logger.engine.shim")
local Modal = require("core.ui.ui.modal")
local NativeDialog = require("core.ui.ui.native_dialog")
local TextPrompt = require("core.ui.ui.text_prompt")
local SettingEditors = require("keyboard.engine.setting_editors")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local LOG = "menu.ui.builder.dialogs"

--- Substitutes a single placeholder in a translated template.
---
--- Plain indices rather than gsub: a release tag or an interval code is data,
--- and a "%" in it would be read as a capture reference in gsub's REPLACEMENT
--- string and raise "invalid use of '%'".
--- @param template string The translated string, containing `placeholder`.
--- @param placeholder string The literal token to replace, e.g. "{tag}".
--- @param value any The value to substitute.
--- @return string The filled template.
local function _fill(template, placeholder, value)
	local at = template:find(placeholder, 1, true)
	if not at then return template .. " " .. tostring(value) end
	return template:sub(1, at - 1) .. tostring(value) .. template:sub(at + #placeholder)
end

local function shell_quote(value)
	return require("core.text.engine.utils_core").shell_quote(value or "")
end

--- Normalises a child-process exit status across interpreters.
---
--- Production runs LuaJIT (Lua 5.1 semantics): os.execute and pipe:close
--- return a NUMBER, 0 for success. From Lua 5.2 the same success reads as
--- `true`. A bare `if not status` is therefore never true on LuaJIT — not
--- even for a failure — so Cancel and "binary absent" both read as success.
--- Every dialog site below goes through this helper.
--- @param status any
--- @return boolean
local function succeeded(status)
	return status == true or status == 0
end

--- Asks the user for a line of text without blocking the daemon's event loop,
--- so the emulation and the hotstrings type in the dialog like in any window.
--- @param title string Window title.
--- @param prompt string The question.
--- @param initial string|nil Pre-filled value.
--- @param on_answer function Receives the entered text, or nil when cancelled.
--- @return boolean opened False when the dialog could not start (logged).
local function prompt_text_async(title, prompt, initial, on_answer)
	return TextPrompt.ask_async(title, prompt, initial, false, nil, on_answer)
end

--- Shows a message the user must acknowledge.
--- @param message string Already-localised text.
--- @param title string|nil Already-localised window title.
--- @param fallback string|nil Safe diagnostic for a failed dialog.
local function show_error(message, title, fallback)
	local command = NativeDialog.command() .. " --error"
		.. " --title=" .. shell_quote(WindowTitles.compose(title == nil and i18n_safe("common.error_title") or title))
		.. " --text=" .. shell_quote(message) .. " 2>/dev/null"
	if not succeeded(Modal.run(function() return os.execute(command) end)) then
		-- No dialog could open: the refusal still has to reach someone, and a
		-- silent rejection reads as a menu row that does nothing when clicked.
		Logger.error(LOG, "%s", tostring(fallback or message))
	end
end

--- Shows an informational message the user must acknowledge.
--- @param title string Already-localised window title.
--- @param message string Already-localised text.
--- @param fallback string|nil Safe diagnostic for a failed dialog.
local function show_info(title, message, fallback)
	local command = NativeDialog.command() .. " --info --title=" .. shell_quote(WindowTitles.compose(title))
		.. " --text=" .. shell_quote(message) .. " 2>/dev/null"
	if not succeeded(Modal.run(function() return os.execute(command) end)) then
		-- No dialog could open: the outcome is still recorded where a user can find it.
		Logger.info(LOG, "%s", tostring(fallback or message))
	end
end

--- Escapes text for a dialog's --text, which is Pango markup: a config value
--- holding "<" or "&" would otherwise blank the dialog.
--- @param text string
--- @return string
local function plain_markup(text)
	return NativeDialog.plain_markup(text)
end

--- Prompts and persists the parameter required by one action before binding it.
---
--- A parameter typed as text is asked asynchronously (text_prompt.ask_async):
--- the daemon keeps reading the keyboard, so the emulation and the hotstrings
--- type in the dialog like in any window. The assignment then completes in the
--- dialog's answer, and `on_done` learns its outcome; until then the call only
--- reports that the dialog opened.
--- @param ctx table Menu context with an optional prompt test boundary.
--- @param gestures table Shared action catalogue and parameter store.
--- @param binding string Exact binding identity used during dispatch.
--- @param action string Action identifier.
--- @param assign function Publishes the binding only after its parameter is durable.
--- @param picked string|nil A value the action picker's own editor collected: it
---   is validated and stored without a prompt.
--- @param on_done function|nil Receives the outcome of an assignment completed
---   after an asynchronous prompt (true when committed, false otherwise).
--- @return boolean assigned True when the whole user-visible assignment succeeded,
---   or, for a typed parameter, when its dialog opened.
local function assign_parameterized_action(ctx, gestures, binding, action, assign, picked, on_done)
	local spec = type(gestures.get_action_parameter_spec) == "function"
		and gestures.get_action_parameter_spec(action) or nil
	local bindings = package.loaded["settings.engine.preferences.program_binding_transaction"]
	if spec ~= "program" and type(bindings) == "table" and bindings.pending() then
		Logger.error(LOG, "Binding edit refused while private user program compensation remains pending.")
		return false
	end
	if not spec then return assign() == true end

	--- Validates the collected value and commits the binding with it.
	--- @param value string|nil The parameter; nil when nothing was chosen.
	--- @return boolean committed
	local function finish(value)
		if value == nil or (spec == "llm_language" and value == "") then return false end
		if type(gestures.validate_action_parameter) ~= "function"
			or not gestures.validate_action_parameter(action, value)
		then
			Logger.warn(LOG, "Invalid parameter for binding '%s' action '%s'.",
				tostring(binding), tostring(action))
			show_error(plain_markup(gestures.get_action_parameter_error(action)))
			return false
		end
		-- A rejected assignment cannot leave its parameter durably changed.
		return require("settings.engine.preferences.program_binding_transaction").apply(binding, value, ctx.is_paused, action)
	end

	local prior = type(gestures.get_action_parameter) == "function"
		and gestures.get_action_parameter(binding, action) or ""
	if type(picked) == "string" then return finish(picked) end
	if type(ctx.prompt_action_parameter) == "function" then
		return finish(ctx.prompt_action_parameter(binding, action, spec, prior))
	end
	--- Collects the parameter inside a prompt sequence: a typed value waits for
	--- its dialog (text_prompt.await) without blocking the daemon's loop.
	--- @return string|nil value
	local function collect()
		if spec == "app" then
			-- An application is picked among the desktop entries, never typed.
			local chosen, why = require("apps.ui.chooser").pick(require("core.process.adapters.shell_runner"),
				gestures.get_action_parameter_prompt(action))
			if not chosen then Logger.info(LOG, "No application chosen for '%s': %s.", tostring(binding), tostring(why)) end
			return chosen
		end
		local label = type(gestures.get_action_label) == "function"
			and gestures.get_action_label(action) or action
		local title = _fill(i18n_safe("dialog.gestures.param_title"), "{1}", label)
		if require("shortcuts.ui.user_action_editor").KINDS[spec] then
			-- A command is typed then its options chosen; a path is picked.
			return require("shortcuts.ui.user_action_editor").ask(spec, title, gestures.get_action_parameter_prompt(action), prior)
		end
		-- A backend is picked from a list, as on the action picker page.
		if spec == "llm_vision" then return require("ai.ui.vision_parameter_prompt").ask(title, prior) end
		-- A row of the tray, listed by its menu path (menu/ui/command.lua).
		if spec == "menu_item" then
			return require("menu.ui.command").ask(title, gestures.get_action_parameter_prompt(action), prior)
		end
		-- The prompt belongs to the parameter kind (the gestures manager owns it).
		-- Escaped: a wrap-pair sample such as <…> would be read as Pango markup.
		return TextPrompt.await(title, plain_markup(gestures.get_action_parameter_prompt(action)), prior)
	end
	local waiting, outcome = false, nil
	local ran = TextPrompt.run(function()
		local committed = finish(collect())
		outcome = committed
		if waiting and type(on_done) == "function" then on_done(committed) end
		return committed
	end)
	waiting = true
	if not ran then return false end
	if outcome ~= nil then return outcome end
	return true
end

--- Opens the shared searchable action catalogue for one current assignment.
--- @param title string Already-localised target label.
--- @param current string Current action id.
--- @param binding string The binding the pick is for: the picker's own editor
---   starts from the value it holds for a send_* action.
--- @param on_confirm function Transactional assignment callback, given the action
---   id and the value the picker's editor collected, if any.
--- @return boolean opened
local function open_action_picker(title, current, binding, on_confirm, selected_items)
	local ok_picker, Picker = pcall(require, "shortcuts.ui.action_picker.bridge")
	local ok_gestures, Gestures = pcall(require, "gestures.engine.manager")
	if not ok_picker or type(Picker.open) ~= "function" or not ok_gestures then
		Logger.error(LOG, "Action picker is unavailable for '%s'.", tostring(title))
		return false
	end
	local Paths = require("settings.engine.paths")
	local path = Paths.config("config.toml")
	local items = type(selected_items) == "table" and selected_items or Gestures.get_picker_items()
	local editor = Gestures.get_picker_parameter_fields(items, binding)
	return Picker.open({
		title = title,
		current = current or "none",
		items = items,
		send_vocabulary = editor.send_vocabulary,
		parameter_strings = editor.parameter_strings,
		prompt_choices = editor.prompt_choices,
		vision_choices = editor.vision_choices,
		language_choices = editor.language_choices,
		default_count = editor.default_count,
		edit_current_label = editor.edit_current_label,
	}, function(option, _state, picked)
		if Paths.config("config.toml") ~= path then
			Logger.warn(LOG, "Action picker confirmation refused after its configuration folder changed.")
			return false
		end
		return on_confirm(option, picked)
	end)
end

--- The rows under one bindable slot: the searchable picker and, when the slot
--- is bound, a row that clears it.
---
--- The whole catalogue used to be inlined here, about 640 rows per slot — for
--- each of the 39 gesture slots and every keyboard slot — which no tray menu
--- can present usably and which the picker, with its headings and search,
--- already offers.
--- @param slot_label string Already-localised target label.
--- @param bound string The action currently bound ("none" when unbound).
--- @param binding string The binding the slot dispatches its action under.
--- @param assign function(option, picked) Transactional assignment; true on commit.
--- @param ref table|nil The setting, for the windows that open its picker too
---   (keyboard/engine/setting_editors.lua); nil offers it to none.
--- @return table Provider rows.
local function slot_binding_rows(slot_label, bound, binding, assign, ref)
	if not ManifestMenu then return {} end
	local function pick() open_action_picker(slot_label, bound, binding, assign) end
	local function clear() assign("none") end
	local rows = ManifestMenu.template_rows("slot_binding_frame", {
		[require("settings.engine.keys").COMMAND.SLOT_BINDING_PICK] = pick,
		[require("settings.engine.keys").COMMAND.SLOT_BINDING_CLEAR] = clear,
	}, {
		["slot_binding_has_action"] = function() return bound ~= "none" end,
	}, {})
	-- A missing late declaration must withdraw the entire slot submenu. The
	-- renderer may already have translated earlier rows; no picker or write runs.
	if type(rows) ~= "table" or #rows ~= (bound ~= "none" and 2 or 1) then return {} end
	if ref ~= nil then SettingEditors.offer(ref, pick) end
	return rows
end

--- Asks a yes/no question.
---
--- Returns nil rather than false when the dialog could not be shown at all, so a
--- caller can tell "the user said no" from "there was nobody to ask" — the second
--- must not be recorded as a choice.
--- @param title string Already-translated.
--- @param text string Already-translated.
--- @param ok_label string Already-translated.
--- @param cancel_label string Already-translated.
--- @return boolean|nil
local function ask_yes_no(title, text, ok_label, cancel_label, default_cancel)
	local command = NativeDialog.command() .. " --question --title=" .. shell_quote(WindowTitles.compose(title))
		.. " --text=" .. shell_quote(text)
		.. " --ok-label=" .. shell_quote(ok_label)
		.. " --cancel-label=" .. shell_quote(cancel_label)
		.. (default_cancel and " --default-cancel" or "")
		.. " 2>/dev/null"
	-- The dialog exits 0 for OK and 1 for Cancel; any other end (no display,
	-- no GTK 3) is nobody answering, which must not be recorded as a No.
	local status, how, code = Modal.run(function() return os.execute(command) end)
	if succeeded(status) then return true end
	if NativeDialog.exit_code(status, how, code) == NativeDialog.EXIT_CANCELLED then return false end
	Logger.error(LOG, "No dialog could ask '%s' (status %s).", tostring(title), tostring(code or status))
	return nil
end

--- Asks a question with three answers: OK, a second action and Cancel, in one
--- dialog rather than two chained questions. The host prints the extra
--- button's label with the cancellation status, as zenity does, so the label
--- tells the second action from Cancel.
--- @param title string Already-translated.
--- @param text string Already-translated.
--- @param ok_label string Already-translated.
--- @param extra_label string Already-translated, not empty.
--- @param cancel_label string Already-translated.
--- @return string|nil answer "ok", "extra" or "cancel"; nil when no dialog could ask.
local function ask_choice(title, text, ok_label, extra_label, cancel_label)
	assert(type(extra_label) == "string" and extra_label ~= "", "a three-way question needs its extra label")
	local Shell = require("core.process.adapters.shell_runner")
	local Errors = require("diagnostics.engine.adapter_errors")
	local command = NativeDialog.command() .. " --question --title=" .. shell_quote(WindowTitles.compose(title))
		.. " --text=" .. shell_quote(text)
		.. " --ok-label=" .. shell_quote(ok_label)
		.. " --extra-button=" .. shell_quote(extra_label)
		.. " --cancel-label=" .. shell_quote(cancel_label)
		.. " 2>/dev/null"
	local ok, output, message, reason, status = Modal.run(function() return Shell.exec_checked(command) end)
	if ok == true then return "ok" end
	if reason == Errors.COMMAND_EXITED_NONZERO and status == NativeDialog.EXIT_CANCELLED then
		local printed = tostring(output or ""):gsub("[\r\n]+$", "")
		return printed == extra_label and "extra" or "cancel"
	end
	-- No display, no GTK 3: nobody answered, which must not read as Cancel.
	Logger.error(LOG, "No dialog could ask '%s' (%s).", tostring(title), tostring(message or status))
	return nil
end

M._fill = _fill
M.shell_quote = shell_quote
M.succeeded = succeeded
M.prompt_text_async = prompt_text_async
M.show_error = show_error
M.show_info = show_info
M.plain_markup = plain_markup
M.assign_parameterized_action = assign_parameterized_action
M.open_action_picker = open_action_picker
M.slot_binding_rows = slot_binding_rows
M.ask_yes_no = ask_yes_no
M.ask_choice = ask_choice

return M
