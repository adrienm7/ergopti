--- core/ui/ui/session_window.lua

--- ==============================================================================
--- MODULE: Session Window (macOS)
--- DESCRIPTION:
--- The window of a shared page that a shared session drives (the hotstring
--- palette, the emulation picker): presents the page in an owned WebView and
--- hands its messages to the session, one window at a time.
---
--- FEATURES & RATIONALE:
--- 1. A window already open takes the focus with the session it holds.
--- 2. The page's authority is revoked before any native close, which can
---    reenter the host; a native handle that refuses to go is retained and
---    settled before another window opens.
--- 3. The state goes to the current page only, and a page that refuses it is
---    reported.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local ui_builder = require("core.ui.ui.builder")
local WebviewResult = require("core.ui.adapters.webview_result")
local WebviewChannel = require("core.ui.adapters.webview_channel")
local Json = require("core.text.engine.json")

local Window = {}
Window.__index = Window

--- Declares one session window.
--- @param spec table { app_id, bridge, name = its name in the logs, receive = the page's state callback }
--- @return table window { open(create) }
function M.new(spec)
	return setmetatable({ app_id = spec.app_id, bridge = spec.bridge, name = spec.name, receive = spec.receive,
		active = nil, retiring = nil }, Window)
end

--- Revokes callbacks before any native close operation can reenter the host.
--- @param owner table Current window owner.
--- @param native_closed boolean|nil Whether the native close already happened.
--- @return boolean closed
function Window:close(owner, native_closed)
	if self.active ~= owner then return false end
	self.active = nil
	owner.session:close()
	-- A window that never opened settles nothing: its opener hears false.
	if owner.on_closed and not owner.refused then owner.on_closed() end
	if native_closed then owner.view = nil end
	self.retiring = owner
	if not WebviewChannel.release(owner) then
		Logger.error(self.app_id, "The %s retained native close ownership.", self.name)
		return false
	end
	self.retiring = nil
	Logger.info(self.app_id, "The %s window closed.", self.name)
	return true
end

--- Delivers the session state only to its current native page.
--- @param owner table Window owner.
--- @param state table The session's page state.
--- @return boolean submitted
function Window:send(owner, state)
	if self.active ~= owner or not owner.view then return false end
	local view = owner.view
	local encoded_ok, encoded = pcall(Json.encode, state)
	if not encoded_ok or type(encoded) ~= "string" then
		Logger.error(self.app_id, "The %s state could not be encoded.", self.name)
		return false
	end
	local script = "if(window." .. self.receive .. ")window." .. self.receive .. "(" .. encoded .. ")"
	local accepted, receipt = pcall(function()
		return view:evaluateJavaScript(script, function(_, script_error)
			if WebviewResult.is_error(script_error) then
				Logger.error(self.app_id, "The %s page refused its state.", self.name)
			end
		end)
	end)
	if not accepted or receipt ~= view then
		Logger.error(self.app_id, "The %s state could not reach its page.", self.name)
		return false
	end
	return self.active == owner and owner.view == view
end

--- Hands one page message to its session and carries out the answer.
--- @param owner table Window owner.
--- @param message any
function Window:receive_message(owner, message)
	if self.active ~= owner then return end
	local payload = type(message) == "table" and message.body or nil
	local handled, reply, close_window = xpcall(function() return owner.session:handle(payload) end, debug.traceback)
	if not handled then
		Logger.error(self.app_id, "A %s request failed: %s.", self.name, tostring(reply))
	elseif close_window then
		self:close(owner)
	elseif type(reply) == "table" then
		self:send(owner, reply)
	end
end

--- Creates the native window of an owner.
--- @param owner table Window owner.
--- @return any shown The factory's answer.
function Window:present(owner)
	local geometry = assert(ui_builder.get_app_geometry(self.app_id), self.name .. " geometry is missing")
	local frame = owner.frame and owner.frame(geometry)
		or ui_builder.get_centered_frame(geometry.width, geometry.height)
	local channel, refusal = WebviewChannel.new(self.bridge)
	owner.controller = assert(channel, self.name .. " bridge creation failed: " .. tostring(refusal))
	if owner.controller:setCallback(function(message) self:receive_message(owner, message) end) == false then
		error(self.name .. " bridge callback was refused")
	end
	return ui_builder.show_webview({
		delete_on_close = true,
		-- The factory names the window from the shared manifest and brands it once.
		frame = frame, app_id = self.app_id,
		style_masks = WebviewChannel.resizable_style(),
		assets_dir = require("core.fs.engine.paths").shared("ui/" .. self.app_id) .. "/",
		usercontent = owner.controller, allow_new_windows = false,
		is_current = function() return self.active == owner end,
		on_webview_created = function(view)
			owner.view = view
			return self.active == owner
		end,
		on_close = function() if self.active == owner then self:close(owner, true) end end,
	})
end

--- Whether the window is open, opening or still closing.
--- @return boolean
function Window:is_open()
	return self.active ~= nil or (self.retiring ~= nil and not WebviewChannel.release(self.retiring))
end

--- The open native window, for core.ui.ui.window_toggle (nil when closed).
--- @return userdata|nil view
function Window:view()
	return self.active and self.active.view or nil
end

--- Closes the open window.
--- @return boolean closed
function Window:dismiss()
	return self.active ~= nil and self:close(self.active)
end

--- Opens or focuses the window.
--- @param create function Returns the owner of a new session: { session, frame? =
---   function(geometry) -> { x, y, w, h } instead of the centred one, on_closed? =
---   function called once an opened window ended, ... }.
--- @return boolean opened
function Window:open(create)
	if self.retiring then
		if not WebviewChannel.release(self.retiring) then return false end
		self.retiring = nil
	end
	if self.active then
		local owner = self.active
		if not owner.view then return false end
		return ui_builder.force_focus(owner.view, false,
			{ is_current = function() return self.active == owner end }) == true
	end
	Logger.start(self.app_id, "Opening the %s…", self.name)
	local owner = create()
	self.active = owner
	local ok, result = xpcall(function() return self:present(owner) end, debug.traceback)
	if not ok or not result or self.active ~= owner then
		owner.refused = true
		if self.active == owner then self:close(owner) end
		Logger.error(self.app_id, "The %s window could not open: %s.", self.name, tostring(result))
		return false
	end
	Logger.success(self.app_id, "The %s window opened.", self.name)
	return true
end

return M
