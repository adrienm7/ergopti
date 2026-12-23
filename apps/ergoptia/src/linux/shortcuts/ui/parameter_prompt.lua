--- shortcuts/ui/parameter_prompt.lua

--- ==============================================================================
--- MODULE: Action Parameter Prompt (Linux)
--- DESCRIPTION:
--- Asks for the value of a parameterized action with the editor of its kind: a
--- picker for what the desktop can list (an application, a file, a menu row, a
--- workflow, a vision backend), a typed line for the rest. The tray's binding
--- menus and the workflow editor call it, so one kind has one editor.
---
--- FEATURES & RATIONALE:
--- 1. It only collects: the caller validates the value and stores it.
--- 2. Called inside a prompt sequence (text_prompt.run): a typed value waits
---    for its dialog without blocking the daemon's loop.
--- ==============================================================================

local M = {}

local I18n = require("core.i18n.engine.i18n")
local Logger = require("core.logger.engine.shim")
local TextPrompt = require("core.ui.ui.text_prompt")
local UserActionEditor = require("shortcuts.ui.user_action_editor")
local plain_markup = require("core.ui.ui.native_dialog").plain_markup

local LOG = "shortcuts.ui.parameter_prompt"

--- Asks for the value of one action.
--- @param gestures table The action catalogue and its prompts.
--- @param action string
--- @param spec string The parameter kind.
--- @param prior string The value to start from, "" for none.
--- @return string|nil value As collected; nil when nothing was chosen.
function M.collect(gestures, action, spec, prior)
	local prompt = gestures.get_action_parameter_prompt(action)
	if spec == "app" then
		-- An application is picked among the desktop entries, never typed.
		local chosen, why = require("apps.ui.chooser").pick(require("core.process.adapters.shell_runner"), prompt)
		if not chosen then Logger.info(LOG, "No application chosen for '%s': %s.", action, tostring(why)) end
		return chosen
	end
	local label = type(gestures.get_action_label) == "function" and gestures.get_action_label(action) or action
	-- Function replacement: a label may hold a % that gsub would read as a capture.
	local title = (I18n.get("dialog.gestures.param_title"):gsub("{1}", function() return label end))
	-- A command is typed then its options chosen; a path is picked.
	if UserActionEditor.KINDS[spec] then return UserActionEditor.ask(spec, title, prompt, prior) end
	-- A backend is picked from a list, as on the action picker page.
	if spec == "llm_vision" then return require("ai.ui.vision_parameter_prompt").ask(title, prior) end
	-- A row of the tray, listed by its menu path (menu/ui/command.lua).
	if spec == "menu_item" then return require("menu.ui.command").ask(title, prompt, prior) end
	-- Escaped: a wrap-pair sample such as <…> would be read as Pango markup.
	return TextPrompt.await(title, plain_markup(prompt), prior)
end

--- Asks for the value of a workflow step's action, and hands it over once it is
--- valid. A refusal is shown and nothing is handed over, as in the binding menus.
--- @param gestures table
--- @param action string
--- @param prior string The step's value, "" for none.
--- @param show_error function (text) Shows a refusal.
--- @param done function (value) Called once with a valid value.
--- @return boolean ran Whether the prompt could be shown.
function M.ask(gestures, action, prior, show_error, done)
	return TextPrompt.run(function()
		local spec = gestures.get_action_parameter_spec(action)
		local value = M.collect(gestures, action, spec, prior)
		if value == nil or (spec == "llm_language" and value == "") then return false end
		if not gestures.validate_action_parameter(action, value) then
			Logger.warn(LOG, "The value given for '%s' is not valid.", action)
			show_error(plain_markup(gestures.get_action_parameter_error(action)))
			return false
		end
		done(value)
		return true
	end)
end

return M
