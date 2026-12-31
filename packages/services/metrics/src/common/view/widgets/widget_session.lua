--- common/metrics/engine/view/widgets/widget_session.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, The Session Of Their Page
--- DESCRIPTION:
--- The contract of the page of the widgets (common/ui/widgets) for macOS and Linux: it
--- sends one message for each change and draws the state that comes back. Windows keeps
--- the same contract in metrics/ui/widgets/window.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Every answer is the whole state, so the page never shows a widget that is gone.
--- 2. The state is told again when the desktop changes: a widget the mouse moved, a
---    read that ended.
--- ==============================================================================

local M = {}

local Service = require("metrics.engine.view.widgets.widget_service")

M.APP_ID = "widgets"
M.BRIDGE_NAME = "widgets_bridge"
M.RECEIVE = "receiveWidgets"
M.NAME = "desktop widgets"

local _sequence = 0

local Session = {}
Session.__index = Session

--- @param push function Hands the page a state later.
--- @return table session { handle(payload) -> reply|nil, close, close() }
function M.new(push)
	_sequence = _sequence + 1
	local self = setmetatable({ desk = Service.desk(), token = M.APP_ID .. "-" .. _sequence, is_closed = false }, Session)
	self.desk:follow(function() push(self:state("")) end)
	return self
end

--- @param notice string What just happened, "" for nothing.
--- @return table The state, and where the page goes when « aim » is not the last one it followed.
function Session:state(notice)
	return { state = self.desk:state(self.token, notice), aim = self.desk.aims, target = self.desk.target }
end

local function text_of(value)
	return type(value) == "string" and value or ""
end

--- Handles one page message.
--- @param payload any "ready", or { action, session, id?, field?, value? }.
--- @return table|nil reply
--- @return boolean close Whether the window closes.
function Session:handle(payload)
	if self.is_closed then return nil, false end
	if payload == "ready" then return self:state(""), false end
	if type(payload) ~= "table" then return nil, false end
	-- A page that never received its token may still close.
	if payload.action == "cancel" and (payload.session == self.token or payload.session == "") then return nil, true end
	if payload.session ~= self.token or type(payload.action) ~= "string" then return nil, false end
	local id = type(payload.id) == "number" and math.floor(payload.id) or 0
	return self:state(self.desk:act(payload.action, id, text_of(payload.field), text_of(payload.value))), false
end

--- Ends the session: the statistics of the gallery are no longer read.
function Session:close()
	if self.is_closed then return end
	self.is_closed = true
	self.desk:follow(nil)
end

--- What opens the page in a window of a system.
--- @param window table core/ui/ui/session_window.
--- @return function open(target) -> boolean opened, or the open window brought forward; a
---   named action gives no target, and the page stays where it is
function M.opener(window)
	return function(target)
		local desk = Service.desk()
		if target then desk:aim(target) else desk.target = "" end
		return window:open(function()
			local owner = {}
			owner.session = M.new(function(state) window:send(owner, state) end)
			return owner
		end)
	end
end

--- What the row and the action « show the widgets » do, and the row that locks them.
--- @param open function open(target) opens the page: without a widget, there is only that to show.
--- @param field string "hidden" or "locked".
--- @return function toggle() -> boolean done
function M.toggler(open, field)
	return function() return Service.toggle(open, field) end
end

return M
