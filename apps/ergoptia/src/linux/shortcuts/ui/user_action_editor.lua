--- shortcuts/ui/user_action_editor.lua

--- ==============================================================================
--- MODULE: Command, Path and Workflow Parameter Editors (Linux)
--- DESCRIPTION:
--- Asks the tray's native dialogs for the parameter of run_command (the
--- command typed, then how it runs and what its output does), of open_path
--- (a file or folder chosen in the app's own picker) and of run_workflow (one
--- of the user's workflows, by name). Every binding editor of the driver (the
--- shortcuts menu, the menu dialogs and the physical shortcuts window) calls
--- ask() for these kinds.
---
--- FEATURES & RATIONALE:
--- 1. One editor per kind, so the three menus cannot disagree.
--- 2. A command that does not validate is returned as typed: the caller's
---    validator refuses it with the parameter's own error.
--- 3. The pickers cannot offer files and folders at once, so the user says
---    which first; ui/app_chooser opens them through ui/modal like every tray
---    dialog, which hands the grabbed keyboard to the desktop while they are open.
--- 4. Cancel at any step is a cancellation: nothing is returned.
--- 5. collect() asks for the value of any parameterized action, with the editor
---    of its kind: the binding menus and the workflow editor call it. It only
---    collects, inside a prompt sequence (text_prompt.run): a typed value waits
---    for its dialog without blocking the daemon's loop.
--- ==============================================================================

local M = {}

local ChoicePrompt = require("core.ui.ui.choice_prompt")
local TextPrompt = require("core.ui.ui.text_prompt")
local I18n = require("core.i18n.engine.i18n")
local Parameter = require("shortcuts.engine.actions.user_action_parameter")
local Logger = require("core.logger.engine.shim")

local LOG = "shortcuts.ui.user_action_editor"

--- The kinds this module edits.
M.KINDS = { command = true, path = true, workflow = true }

-- Escapes text for a dialog's --text, which is Pango markup.
local markup_plain = require("core.ui.ui.native_dialog").plain_markup

--- The choices of a closed option set, labeled through the locale.
--- @param options table Array of { value, key }.
--- @return table choices Array of { value, label }.
local function labelled(options)
	local choices = {}
	for index, option in ipairs(options) do choices[index] = { value = option.value, label = I18n.get(option.key) } end
	return choices
end

-- The output choices of run_command.
local OUTPUT_OPTIONS = {
	{ value = "none", key = "dialog.gestures.param_output_none" },
	{ value = "type", key = "dialog.gestures.param_output_type" },
	{ value = "copy", key = "dialog.gestures.param_output_copy" },
}

--- Asks for a run_command value.
--- @param title string Window title.
--- @param prompt string The kind's prompt (plain text).
--- @param prior string|nil The stored value.
--- @param deps table|nil { pick, ask } (tests).
--- @return string|nil value
function M.ask_command(title, prompt, prior, deps)
	deps = deps or {}
	-- Inside a prompt sequence (text_prompt.run): the command is typed in a dialog
	-- the daemon keeps reading the keyboard for, so the emulation types in it.
	local pick, ask = deps.pick or ChoicePrompt.pick, deps.ask or TextPrompt.await
	local stored = Parameter.parse("command", prior) or {}
	local command = ask(title, markup_plain(prompt), stored.command or "")
	if command == nil then return nil end
	local mode = pick(title, I18n.get("dialog.gestures.param_command_mode"), labelled({
		{ value = "hidden", key = "dialog.gestures.param_command_mode_hidden" },
		{ value = "terminal", key = "dialog.gestures.param_command_mode_terminal" },
	}), stored.mode)
	if mode == nil then return nil end
	local output = "none"
	if mode == "hidden" then
		output = pick(title, I18n.get("dialog.gestures.param_output"), labelled(OUTPUT_OPTIONS), stored.output)
		if output == nil then return nil end
	end
	local fields = { command = command, mode = mode, output = output }
	return Parameter.encode("command", fields) or Parameter.spell("command", fields)
end

--- Asks for an open_path value: a file or a folder, then the picker.
--- @param title string Window title.
--- @param prompt string The kind's prompt (plain text).
--- @param prior string|nil The stored value.
--- @param deps table|nil { pick, shell, modal } (tests).
--- @return string|nil value
function M.ask_path(title, prompt, prior, deps)
	deps = deps or {}
	local pick = deps.pick or ChoicePrompt.pick
	local shell = deps.shell or require("core.process.adapters.shell_runner")
	local stored = Parameter.parse("path", prior)
	local kind = pick(title, prompt, labelled({
		{ value = "file", key = "dialog.gestures.param_path_kind_file" },
		{ value = "folder", key = "dialog.gestures.param_path_kind_folder" },
	}), nil)
	if kind == nil then return nil end
	local start = stored and stored.path or (require("settings.engine.paths").home() .. "/")
	local chosen, why = require("apps.ui.chooser").pick_path(shell, title, kind == "folder", start, deps.modal)
	if not chosen then Logger.info(LOG, "No path chosen: %s.", tostring(why)) end
	return chosen
end

--- Asks for a run_workflow value: one of the user's workflows, by name.
--- @param title string Window title.
--- @param prompt string The kind's prompt (plain text).
--- @param prior string|nil The stored value.
--- @param deps table|nil { pick, workflows, notify } (tests).
--- @return string|nil value The workflow id.
function M.ask_workflow(title, prompt, prior, deps)
	deps = deps or {}
	local pick = deps.pick or ChoicePrompt.pick
	local workflows = deps.workflows or require("shortcuts.engine.workflows")
	local choices = workflows.choices()
	if choices == nil then return nil end
	if #choices == 0 then
		Logger.info(LOG, "No workflow to assign: the user has none yet.")
		local notify = deps.notify or function(text)
			require("platform.focus.application_notifier").send(text, { level = "info" })
		end
		notify(I18n.get("workflows.none_defined"))
		return nil
	end
	return pick(title, prompt, choices, prior)
end

--- Asks for a value of one of KINDS.
--- @param spec string command, path or workflow.
--- @param title string Window title.
--- @param prompt string The kind's prompt (plain text).
--- @param prior string|nil The stored value.
--- @return string|nil value
function M.ask(spec, title, prompt, prior)
	if spec == "command" then return M.ask_command(title, prompt, prior) end
	if spec == "path" then return M.ask_path(title, prompt, prior) end
	if spec == "workflow" then return M.ask_workflow(title, prompt, prior) end
	error("user_action_editor: no editor for parameter kind '" .. tostring(spec) .. "'", 2)
end

--- Asks for the value of one action.
--- @param gestures table The action catalogue and its prompts.
--- @param action string
--- @param spec string The parameter kind.
--- @param prior string The value to start from, "" for none.
--- @return string|nil value As collected; nil when nothing was chosen.
function M.collect(gestures, action, spec, prior)
	-- Read only by the kinds that show it: a backend is listed, never typed.
	local function wording() return gestures.get_action_parameter_prompt(action) end
	if spec == "app" then
		-- An application is picked among the desktop entries, never typed.
		local chosen, why = require("apps.ui.chooser").pick(require("core.process.adapters.shell_runner"), wording())
		if not chosen then Logger.info(LOG, "No application chosen for '%s': %s.", action, tostring(why)) end
		return chosen
	end
	local label = type(gestures.get_action_label) == "function" and gestures.get_action_label(action) or action
	-- Function replacement: a label may hold a % that gsub would read as a capture.
	local title = (I18n.get("dialog.gestures.param_title"):gsub("{1}", function() return label end))
	-- A command is typed then its options chosen; a path is picked.
	if M.KINDS[spec] then return M.ask(spec, title, wording(), prior) end
	-- A backend is picked from a list, as on the action picker page.
	if spec == "llm_vision" then return require("ai.ui.vision_parameter_prompt").ask(title, prior) end
	-- A row of the tray, listed by its menu path (menu/ui/command.lua).
	if spec == "menu_item" then return require("menu.ui.command").ask(title, wording(), prior) end
	-- A layout of the menu, by its name.
	if spec == "emulated_layout" then
		return ChoicePrompt.pick(title, wording(), require("layouts.engine.emulation.switch").choices(), prior)
	end
	-- Escaped: a wrap-pair sample such as <…> would be read as Pango markup.
	return TextPrompt.await(title, markup_plain(wording()), prior)
end

--- Asks for the value of a workflow step's action, and hands it over once it is
--- valid. A refusal is shown and nothing is handed over, as in the binding menus.
--- @param gestures table
--- @param action string
--- @param prior string The step's value, "" for none.
--- @param show_error function (text) Shows a refusal.
--- @param done function (value) Called once with a valid value.
--- @return boolean ran Whether the prompt could be shown.
function M.ask_step(gestures, action, prior, show_error, done)
	return TextPrompt.run(function()
		local spec = gestures.get_action_parameter_spec(action)
		local value = M.collect(gestures, action, spec, prior)
		if value == nil or (spec == "llm_language" and value == "") then return false end
		if not gestures.validate_action_parameter(action, value) then
			Logger.warn(LOG, "The value given for '%s' is not valid.", action)
			show_error(markup_plain(gestures.get_action_parameter_error(action)))
			return false
		end
		done(value)
		return true
	end)
end

return M
