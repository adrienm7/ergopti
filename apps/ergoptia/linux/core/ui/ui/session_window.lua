--- core/ui/ui/session_window.lua

--- ==============================================================================
--- MODULE: Session Window
--- DESCRIPTION:
--- Binds one page session to one window of the WebKit manager: opens or focuses
--- it, hands the page's messages to the session and the session's states to the
--- page, and closes both together. The emulation picker, the hotstring search
--- and the shortcut sequence editor are three of them.
---
--- FEATURES & RATIONALE:
--- 1. One owner, bound to the native page's epoch: a message or a close of a
---    page that was replaced never touches the session that followed it.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")

local M = {}

local Window = {}
Window.__index = Window

--- Creates the window of one page, closed.
--- @param options table { app_id, receiver = the page function that takes a
---   state, name = what the log calls it (« emulation picker »), manager =
---   function() -> the WebKit manager, asked at each use: it opens GTK, which a
---   boot must not }.
--- @return table window
function M.new(options)
	for _, field in ipairs({ "app_id", "receiver", "name", "manager" }) do
		if options[field] == nil then error("a session window needs its " .. field, 2) end
	end
	return setmetatable({ options = options, active = nil }, Window)
end

--- Revokes one session without touching a replacement page.
--- @param owner table Session owner.
function Window:retire(owner)
	if self.active ~= owner then return end
	self.active = nil
	owner.session:close()
end

--- Hands a state to the owned page.
--- @param owner table Session owner.
--- @param state table The session's page state.
function Window:send(owner, state)
	if self.active ~= owner then return end
	local encoded = Json.encode(state)
	if type(encoded) ~= "string" then error("the state of the " .. self.options.name .. " could not be encoded") end
	local receiver = "window." .. self.options.receiver
	self.options.manager().eval_js(self.options.app_id, "if(" .. receiver .. ")" .. receiver .. "(" .. encoded .. ")")
end

--- Opens the page, or brings forward the one already open with its session; the
--- session waits for the page's ready message.
--- @param make_session function (owner) -> the page session; `owner` is a table
---   the caller may keep its own facts in.
--- @return boolean opened
function Window:open(make_session)
	local app_id, name = self.options.app_id, self.options.name
	local current = self.active
	if current and current.opening then return false end
	if current and self.options.manager().current_epoch(app_id) == current.epoch then return self.options.manager().show(app_id) == true end
	if current then self:retire(current) end
	local owner = { opening = true }
	owner.session = make_session(owner)
	self.active = owner
	Logger.start(app_id, "Opening the %s…", name)
	local ok, opened = pcall(self.options.manager().show, app_id)
	if not ok or opened ~= true then
		self:retire(owner)
		Logger.error(app_id, "The %s could not open: %s.", name, tostring(opened))
		return false
	end
	if self.active ~= owner then return false end
	owner.opening = false
	owner.epoch = owner.epoch or self.options.manager().current_epoch(app_id)
	if owner.epoch == nil then
		self:retire(owner)
		Logger.error(app_id, "The %s has no native page ownership.", name)
		return false
	end
	Logger.success(app_id, "Window opened: %s.", name)
	return true
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message; ids come from what the session offered.
--- @param context table Native manager context with epoch and close capability.
function Window:on_message(payload, context)
	local app_id, name, owner = self.options.app_id, self.options.name, self.active
	local epoch = type(context) == "table" and context.epoch or nil
	if not owner or epoch == nil or self.options.manager().current_epoch(app_id) ~= epoch then return end
	-- WebKit can deliver ready while show() is still creating the native view.
	if owner.epoch == nil then owner.epoch = epoch end
	if owner.epoch ~= epoch then return end
	local reply, close = owner.session:handle(payload)
	if self.active ~= owner or self.options.manager().current_epoch(app_id) ~= epoch then return end
	if close then
		if type(context.close_owned_window) == "function" and context.close_owned_window() == true then
			self:retire(owner)
			Logger.info(app_id, "Window closed: %s.", name)
		else
			Logger.warn(app_id, "The close of the %s was refused; its session is retained.", name)
		end
	elseif type(reply) == "table" then
		self:send(owner, reply)
	end
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function Window:on_closed(epoch)
	if self.active and self.active.epoch == epoch then self:retire(self.active) end
end

--- Test seam: forgets the session.
function Window:reset() self.active = nil end

return M
