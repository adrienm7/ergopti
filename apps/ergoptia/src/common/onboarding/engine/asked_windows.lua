--- common/onboarding/engine/asked_windows.lua

--- ==============================================================================
--- MODULE: Windows Asked For In The Setup Wizard (Shared)
--- DESCRIPTION:
--- The two answers of the wizard that open a window once the setup is applied, the
--- import of hotstrings and the gallery of the widgets, read and stored together.
--- Windows does the same in onboarding/ui/webview.ahk.
--- ==============================================================================

local M = {}

local REQUESTS = {
	function() return require("onboarding.engine.import_request") end,
	function() return require("onboarding.engine.widgets_request") end,
}

--- The answers of a finish payload.
--- @param answers table The page's answers.
--- @return table|nil wanted What record() stores; nil when an answer is not usable.
--- @return string|nil refusal Why the payload is refused.
function M.wanted(answers)
	local wanted = {}
	for i, request in ipairs(REQUESTS) do
		local refusal
		wanted[i], refusal = request().wanted(answers)
		if wanted[i] == nil then return nil, refusal end
	end
	return wanted
end

--- Stores the answers for the driver that starts next. One that cannot be stored is
--- logged and holds nothing back.
--- @param storage table The driver's Storage adapter.
--- @param wanted table The answer of wanted().
function M.record(storage, wanted)
	for i, request in ipairs(REQUESTS) do request().record(storage, wanted[i]) end
end

return M
