--- common/shortcuts/engine/actions/parameter_validation.lua

--- ==============================================================================
--- MODULE: Action Parameter Validation
--- DESCRIPTION:
--- Whether a value is a valid parameter for an action's parameter kind, for the
--- bindings both Lua drivers store (gestures, shortcuts, script chords).
---
--- FEATURES & RATIONALE:
--- 1. One rule on both Lua drivers: the macOS gesture actions and the Linux
---    gesture manager each spelled every kind. Each driver passes what it owns:
---    its wrap pairs, its send-input vocabulary and its translation targets.
--- 2. Syntax only: whether a prompt, a provider, an application, a path or a
---    shortcut still exists is checked when the action runs, so deleting a
---    custom prompt does not wipe the bindings that name it. A menu item is
---    the exception: the manifest ships with the driver, so a reference it
---    does not hold is stale and refused at once.
--- 3. Fail fast: a kind no validator knows raises instead of accepting anything.
--- ==============================================================================

local PromptAction = require("ai.engine.prediction.prompt_action")
local Vision = require("ai.engine.prediction.vision")
local AppParameter = require("apps.engine.parameter")
local ProgramParameter = require("settings.engine.program_parameter")
local UserActionParameter = require("shortcuts.engine.actions.user_action_parameter")

local M = {}

--- Validates one action parameter.
--- @param spec string|nil The action's parameter kind; nil accepts anything.
--- @param value any The parameter.
--- @param ports table { wrap_pair(value) -> boolean, send_input(spec, value) -> boolean|nil (nil: not
---   a send-input kind), translation_valid(target) -> boolean, menu_item(value) -> boolean (the
---   reference names a runnable row of the manifest), unknown(spec) raising }.
--- @return boolean valid
function M.validate(spec, value, ports)
	if not spec then return true end
	if spec == "wrap_pair" then return ports.wrap_pair(value) end
	local sent = ports.send_input(spec, value)
	if sent ~= nil then return sent end
	if spec == "llm_prompt" then
		local parsed = PromptAction.parse(value)
		return parsed ~= nil and (parsed.translation_target == nil or ports.translation_valid(parsed.translation_target))
	end
	if spec == "llm_vision" then return Vision.is_valid(value) end
	-- An admitted per-binding language name or retained locale code.
	if spec == "llm_language" then return ports.translation_valid(value) end
	if spec == "app" then return AppParameter.is_valid(value) end
	if spec == "program" then return ProgramParameter.parse(value, "posix") ~= nil end
	-- Checked against the shipped manifest, not only its syntax: a reference to
	-- a row the manifest does not hold is refused where the binding is loaded.
	if spec == "menu_item" then return ports.menu_item(value) end
	-- « None » reads as an id too.
	if spec == "emulated_layout" then return require("layouts.engine.emulation.recents").is_id(value) end
	if UserActionParameter.KINDS[spec] then return UserActionParameter.parse(spec, value) ~= nil end
	if type(value) ~= "string" or not value:match("^https?://%S+$") then return false end
	if spec == "search_url" then
		local _, placeholders = value:gsub("%%s", "")
		return placeholders == 1
	end
	if spec == "url" then return true end
	return ports.unknown(spec)
end

return M
