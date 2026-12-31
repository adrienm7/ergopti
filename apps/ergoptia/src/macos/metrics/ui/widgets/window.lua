--- metrics/ui/widgets/window.lua

--- ==============================================================================
--- MODULE: Desktop Widgets Window (macOS)
--- DESCRIPTION:
--- Presents the shared page of the widgets (common/ui/widgets) and binds it to the
--- shared session (metrics/engine/view/widgets/widget_session.lua). Works while paused, as
--- every configuration window does (EDD-1).
--- ==============================================================================

local M = {}

local Session = require("metrics.engine.view.widgets.widget_session")
local SessionWindow = require("core.ui.ui.session_window")

local window = SessionWindow.new({ app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, receive = Session.RECEIVE,
	name = Session.NAME })
local open = Session.opener(window)

--- Opens the page, or brings forward the one already open.
--- @param target string|nil What it shows first: "gallery", "settings", or the number of a widget.
--- @return boolean opened
function M.open(target)
	local opened = open(target)
	-- The statistics of the gallery are read while the page is open.
	require("metrics.ui.widgets.desk").follow()
	return opened
end

--- Shows every widget of the desktop, or hides them.
--- @return boolean done
M.toggle = Session.toggler(M.open, "hidden")

--- Keeps every widget where it is, or lets them be moved.
--- @return boolean done
M.lock = Session.toggler(M.open, "locked")

return M
