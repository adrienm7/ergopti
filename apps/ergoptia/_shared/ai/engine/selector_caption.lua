--- _shared/ai/engine/selector_caption.lua

--- ==============================================================================
--- MODULE: Model Selector Caption
--- DESCRIPTION:
--- The tray's model button: the backend's emoji, then the model it runs, so the
--- selected backend reads at a glance ("🦙 qwen3:4b", "🌐 OpenAI/gpt-4o-mini").
---
--- FEATURES & RATIONALE:
--- 1. One composition on both Lua drivers: each driver resolves the emoji from
---    _shared/ai/data/backends.json through its own brand table, and an
---    unknown backend raises there; the caption is spelled here once.
--- 2. Fail fast: a missing model text raises instead of drawing a bare emoji.
--- ==============================================================================

local M = {}

--- Composes the caption.
--- @param emoji string The backend's emoji.
--- @param model_text string Model name, or the API entry's "<provider>/<model>".
--- @return string caption
function M.compose(emoji, model_text)
	if type(model_text) ~= "string" or model_text == "" then
		error("selector_caption: model text must be a non-empty string", 2)
	end
	return emoji .. " " .. model_text
end

return M
