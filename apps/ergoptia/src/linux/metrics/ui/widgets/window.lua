--- metrics/ui/widgets/window.lua

--- ==============================================================================
--- BRIDGE HANDLER: Desktop Widgets (Linux)
--- DESCRIPTION:
--- Presents the shared page of the widgets (common/ui/widgets) and binds it to the
--- shared session (metrics/engine/view/widgets/widget_session.lua). Works while paused, as
--- every configuration window does (EDD-1).
--- ==============================================================================

local Session = require("metrics.engine.view.widgets.widget_session")
local SessionWindow = require("core.ui.ui.session_window")

local window = SessionWindow.new({ app_id = Session.APP_ID, receive = Session.RECEIVE, name = Session.NAME })
-- The manager opens a page only for the bridge its host names.
local M = SessionWindow.page(window, Session.BRIDGE_NAME)

--- Opens the page on "gallery", "settings" or the number of a widget, or brings forward
--- the one already open.
--- @return boolean opened
M.open = Session.opener(window)

--- Shows every widget of the desktop, or hides them.
--- @return boolean done
M.toggle = Session.toggler(M.open, "hidden")

--- Keeps every widget where it is, or lets them be moved.
--- @return boolean done
M.lock = Session.toggler(M.open, "locked")

return M
