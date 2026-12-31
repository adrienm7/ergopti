--- ai/ui/menu/agent.lua

--- ==============================================================================
--- MODULE: Linux Menu Agent Submenu
--- DESCRIPTION:
--- Builds the tray's AI agent submenu through ai/ui/menu/agent_rows.lua and the
--- shared AI parent, with the dialogs the agent rows open.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local TextPrompt = require("core.ui.ui.text_prompt")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local show_error = require("menu.ui.builder.dialogs").show_error
local plain_markup = require("menu.ui.builder.dialogs").plain_markup

local LOG = "ai.ui.menu.agent"

--- Builds the AI agent submenu (ai/ui/menu/agent_rows.lua).
--- @param ctx table Menu context.
--- @return table Row data { label, submenu }.
local function _build_agent(ctx)
	if not ManifestMenu then
		Logger.error(LOG, "Manifest renderer unavailable — the AI agent submenu cannot be built.")
		return nil
	end
	return require("ai.ui.menu.agent_rows").build(ctx, {
		-- Asynchronous: the daemon keeps reading the keyboard, so the emulation
		-- and the hotstrings type in the dialog like in any window.
		prompt = function(title, text, initial, hidden, choices, on_answer)
			return TextPrompt.ask_async(title, plain_markup(text), initial, hidden, choices, on_answer)
		end,
		error = function(text) show_error(plain_markup(text)) end,
	})
end

M.build = _build_agent

return M
