--- onboarding/ui/asked_windows.lua

--- ==============================================================================
--- MODULE: Windows Asked For In The Setup Wizard (macOS)
--- DESCRIPTION:
--- Opens, after the reload that applied the setup, the windows its last steps asked for
--- (common/onboarding/engine/asked_windows.lua), or says that one could not open.
--- ==============================================================================

local M = {}

local I18n = require("core.i18n.engine.i18n")

--- What says that a window did not open.
--- @param text function text() -> string
local function failed(text)
	return function()
		require("core.ui.engine.notifications").notify(I18n.get("common.error_title"), text(), "error")
	end
end

--- Opens the import dialog of the personal hotstrings when it was asked for.
--- @param storage table The Storage adapter.
function M.open_import(storage)
	require("onboarding.engine.import_request").open_pending(storage,
		function() return require("hotstrings.ui.hotstring_editor").open("import") == true end,
		failed(function() return I18n.get("import.onboarding.open_failed") end))
end

--- Opens the gallery of the widgets when it was asked for.
--- @param storage table The Storage adapter.
function M.open_gallery(storage)
	require("onboarding.engine.widgets_request").open_pending(storage,
		function() return require("widgets.ui.window").open("gallery") == true end,
		failed(function() return I18n.format("notify.window_failed", I18n.get("widgets.title")) end))
end

return M
