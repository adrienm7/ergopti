--- _shared/core/ui/engine/editor_session.lua

--- ==============================================================================
--- MODULE: Editor Session
--- DESCRIPTION:
--- The life of an editor window's session, whatever it edits: which messages of
--- its page are heard, one at a time, and how it ends. The editor brings its
--- handlers and its state (shortcuts/engine/sequences/editor.lua,
--- tap_hold/engine/keyboards_editor.lua).
---
--- FEATURES & RATIONALE:
--- 1. A message of a page the host replaced carries another token: refused.
--- 2. While a port runs (a write, a picker), every other message waits its turn
---    by being refused: a page answers one state at a time.
--- ==============================================================================

local M = {}

--- Gives a session class its life.
--- @param Session table The class, whose sessions carry { token, closed, busy, ready }
---   and answer state() and close().
--- @param handlers table Page action -> function (session, message) -> state or nil.
function M.extend(Session, handlers)
	--- Runs one port while the session refuses every other message.
	function Session:run(port, ...)
		self.busy = true
		local ok, result = pcall(port, ...)
		self.busy = false
		-- The host reports a failed action; a raised one is a defect it must see.
		if not ok then error(result, 0) end
		return result
	end

	--- Handles one page message.
	--- @param payload any "ready", or { action, session, … }.
	--- @return table|nil reply The state to push to the page.
	--- @return boolean close Whether the host closes the window.
	function Session:handle(payload)
		if self.closed or self.busy then return nil, false end
		if payload == "ready" then
			self.ready = true
			return self:state(), false
		end
		if type(payload) ~= "table" then return nil, false end
		-- The page may close before its state arrived: it has no token yet.
		if payload.action == "cancel" and (payload.session == self.token or payload.session == "") then
			self:close()
			return nil, true
		end
		local handler = handlers[payload.action]
		if payload.session ~= self.token or not self.ready or handler == nil then return nil, false end
		return handler(self, payload), false
	end
end

--- Checks the ports a session needs.
--- @param opts any What the editor's M.new() was given.
--- @param what string The editor, for the error.
--- @param text string The option that names the driver.
--- @param names table Array of port names, each a function.
function M.require_ports(opts, what, text, names)
	if type(opts) ~= "table" or type(opts[text]) ~= "string" then
		error("The " .. what .. " needs its " .. text .. " and its ports.", 3)
	end
	for _, name in ipairs(names) do
		if type(opts[name]) ~= "function" then error("The " .. what .. " needs its " .. name .. " port.", 3) end
	end
end

--- Opens an editor in a driver's session window, or brings forward the one
--- already open.
--- @param window table core/ui/ui/session_window.lua of the driver.
--- @param new function (ports) -> a session.
--- @param ports function (owner) -> the ports of the new session.
--- @return boolean opened
function M.open(window, new, ports)
	return window:open(function()
		local owner = {}
		owner.session = new(ports(owner))
		return owner
	end)
end

return M
