--- layouts/ui/emulation_picker.lua

--- ==============================================================================
--- BRIDGE HANDLER: Emulation Picker
--- DESCRIPTION:
--- « Layout to emulate › Others… » on Linux: binds the shared picker session
--- (_shared/layouts/engine/emulation/picker_session.lua) to the WebKit manager's
--- exact page epoch. The menu hands it the catalogue and the same write its
--- radio rows run, so a layout chosen here applies live as a tray click does.
--- Bridge name: "emulation_picker_bridge"
--- ==============================================================================

local Session = require("layouts.engine.emulation.picker_session")
local SessionWindow = require("core.ui.ui.session_window")
local M = { bridge_name = Session.BRIDGE_NAME }
local window = SessionWindow.new({ app_id = Session.APP_ID, name = "emulation picker", receive = "receiveEmulationPicker" })

--- Opens the shared page; the catalogue waits for its ready message.
--- @param options table { choices = function() -> choices, choose = function(id) -> committed }
--- @return boolean opened
function M.open(options)
	return window:open(function() return { session = Session.new(options) } end)
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message; the layout ids come from the offered catalogue.
--- @param _state table|nil Unused daemon state.
--- @param context table Native manager context with epoch and close capability.
--- @return nil Responses use the page's receiveEmulationPicker callback.
function M.on_message(payload, _state, context)
	return window:on_message(payload, context)
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch)
	window:on_window_closed(epoch)
end

--- Test seam: forgets the session.
function M._reset()
	window:reset()
end

return M
