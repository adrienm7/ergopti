--- layouts/ui/emulation_picker.lua

--- ==============================================================================
--- MODULE: Emulation Picker Window
--- DESCRIPTION:
--- « Layout to emulate › Others… » on macOS: presents the shared picker page
--- (_shared/ui/emulation_picker) in an owned WebView and binds it to the shared
--- picker session (_shared/layouts/engine/emulation/picker_session.lua). The
--- menu hands it the catalogue and the same write its radio rows run, so a
--- layout chosen here applies live as a menu click does.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local ui_builder = require("core.ui.ui.builder")
local Session = require("layouts.engine.emulation.picker_session")
local SessionWindow = require("core.ui.ui.session_window")
local window = SessionWindow.new({
	app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, receiver = "receiveEmulationPicker",
	name = "emulation picker", builder = ui_builder, logger = Logger,
	geometry = function() return ui_builder.get_app_geometry("emulation_picker") end,
})

--- Opens or focuses the picker window.
--- @param options table { choices = function() -> choices, choose = function(id) -> committed }
--- @return boolean opened
function M.open(options)
	return window:open(function() return Session.new(options) end)
end

return M
