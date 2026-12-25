--- core/ui/ui/session_window.lua

--- ==============================================================================
--- MODULE: Session Window (Linux)
--- DESCRIPTION:
--- The window of a shared page that a shared session drives (the hotstring
--- palette, the emulation picker): one session at a time, bound to the WebKit
--- manager's exact page epoch, so a message of a page already replaced never
--- reaches the session of its replacement.
---
--- FEATURES & RATIONALE:
--- 1. A window already open is brought forward with the session it holds.
--- 2. WebKit can deliver the page's first message while show() is still
---    creating the native view: the first epoch that speaks owns the session.
--- 3. A refused close keeps its session, so the page stays usable.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")

local Window = {}
Window.__index = Window

--- The WebKit manager, resolved when a window is used.
--- @return table
local function webview_manager()
	return require("core.ui.ui.webview_manager")
end

--- Declares one session window.
--- @param spec table { app_id, name = its name in the logs, receive = the page's state callback }
--- @return table window { open, on_message, on_window_closed, reset }
function M.new(spec)
	return setmetatable({ app = spec.app_id, name = spec.name, receive = spec.receive, active = nil }, Window)
end

--- Revokes one session without touching a replacement page.
--- @param owner table Session owner.
function Window:retire(owner)
	if self.active ~= owner then return end
	self.active = nil
	owner.session:close()
end

--- Whether the page is open or opening.
--- @return boolean
function Window:is_open()
	return self.active ~= nil
		and (self.active.opening == true or webview_manager().current_epoch(self.app) == self.active.epoch)
end

--- Opens the page, or brings forward the one already open.
--- @param create function Returns the owner of a new session: { session, ... }.
--- @return boolean opened
function Window:open(create)
	local manager = webview_manager()
	if self.active and self.active.opening then return false end
	if self.active and manager.current_epoch(self.app) == self.active.epoch then
		return manager.show(self.app) == true
	end
	if self.active then self:retire(self.active) end
	local owner = create()
	owner.opening = true
	self.active = owner
	Logger.start(self.app, "Opening the %s…", self.name)
	local ok, opened = pcall(manager.show, self.app)
	if not ok or opened ~= true then
		self:retire(owner)
		Logger.error(self.app, "The %s window could not open: %s.", self.name, tostring(opened))
		return false
	end
	if self.active ~= owner then return false end
	owner.opening = false
	owner.epoch = owner.epoch or manager.current_epoch(self.app)
	if owner.epoch == nil then
		self:retire(owner)
		Logger.error(self.app, "The %s has no native page ownership.", self.name)
		return false
	end
	Logger.success(self.app, "The %s window opened.", self.name)
	return true
end

--- Closes the native page a session asked to close; a refusal keeps the session.
--- @param owner table Session owner.
--- @param context table Native manager context.
function Window:close(owner, context)
	if type(context.close_owned_window) == "function" and context.close_owned_window() == true then
		self:retire(owner)
		Logger.info(self.app, "The %s window closed.", self.name)
	else
		Logger.warn(self.app, "The %s close was refused; its session is retained.", self.name)
	end
end

--- Hands a state to the page of a session, in answer to a message or later (an
--- action picked in another window). A page already replaced receives nothing.
--- @param owner table Session owner.
--- @param state table The session's page state.
function Window:send(owner, state)
	if self.active ~= owner then return end
	local encoded = Json.encode(state)
	if type(encoded) ~= "string" then error("the " .. self.name .. " state could not be encoded") end
	webview_manager().eval_js(self.app, "if(window." .. self.receive .. ")window." .. self.receive .. "(" .. encoded .. ")")
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message; ids come from the offered catalogue.
--- @param context table Native manager context with epoch and close capability.
--- @return nil Responses use the page's state callback.
function Window:on_message(payload, context)
	local owner, manager = self.active, webview_manager()
	local epoch = type(context) == "table" and context.epoch or nil
	if not owner or epoch == nil or manager.current_epoch(self.app) ~= epoch then return nil end
	if owner.epoch == nil then owner.epoch = epoch end
	if owner.epoch ~= epoch then return nil end
	local reply, close = owner.session:handle(payload)
	if self.active ~= owner or manager.current_epoch(self.app) ~= epoch then return nil end
	if close then
		self:close(owner, context)
	elseif type(reply) == "table" then
		self:send(owner, reply)
	end
	return nil
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function Window:on_window_closed(epoch)
	if self.active and self.active.epoch == epoch then self:retire(self.active) end
end

--- Test seam: forgets the session.
function Window:reset()
	self.active = nil
end

--- What the WebKit manager calls on the module of a page such a window shows.
--- @param window table M.new's.
--- @param bridge_name string The page's native bridge.
--- @return table module { bridge_name, on_message, on_window_closed, _reset }
function M.page(window, bridge_name)
	return {
		bridge_name = bridge_name,
		-- Only messages from the currently owned native page are handled.
		on_message = function(payload, _state, context) window:on_message(payload, context) end,
		-- Only the session belonging to the closed page is retired.
		on_window_closed = function(epoch) window:on_window_closed(epoch) end,
		_reset = function() window:reset() end,
	}
end

return M
