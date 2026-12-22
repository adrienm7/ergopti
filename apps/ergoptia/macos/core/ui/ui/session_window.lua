--- core/ui/ui/session_window.lua

--- ==============================================================================
--- MODULE: Session Window
--- DESCRIPTION:
--- One owned WebView window around one page session: opens or focuses it, hands
--- the page's messages to the session and the session's states to the page, and
--- closes both together. The emulation picker, the hotstring search and the
--- shortcut sequence editor are three of them.
---
--- FEATURES & RATIONALE:
--- 1. One owner: every callback names the owner it was armed for, so an answer
---    or a close that arrives late never touches the window that replaced it.
--- 2. A native handle that refuses to close stays owned and is tried again
---    before the next window opens.
--- 3. The builder and the logger come from the caller: this file owns no state
---    of its own and reads no other module's.
--- ==============================================================================

local WebviewResult = require("core.ui.adapters.webview_result")
local WebviewChannel = require("core.ui.adapters.webview_channel")
local Json = require("core.text.engine.json")

local M = {}

--- Settles exact native handles without reviving their page authority.
--- @param owner table Retired window owner.
--- @return boolean released
function M.release(owner)
	if owner.controller then
		local ok, result = pcall(owner.controller.setCallback, owner.controller, nil)
		if not ok or result == false then return false end
		owner.controller = nil
	end
	if owner.view then
		local ok, result = pcall(owner.view.delete, owner.view)
		if not ok or result == false then return false end
		owner.view = nil
	end
	return true
end

local Window = {}
Window.__index = Window

--- Creates the window of one page, closed.
--- @param options table { app_id, bridge, receiver = the page function that takes
---   a state, name = what the log calls it (« emulation picker »), builder,
---   logger, geometry = function() -> { width, height } }.
--- @return table window
function M.new(options)
	for _, field in ipairs({ "app_id", "bridge", "receiver", "name", "builder", "logger", "geometry" }) do
		if options[field] == nil then error("a session window needs its " .. field, 2) end
	end
	return setmetatable({ options = options, active = nil, retiring = nil }, Window)
end

--- Revokes callbacks before any native close operation can reenter the host.
--- @param owner table Current window owner.
--- @param native_closed boolean|nil Whether the native close already happened.
--- @return boolean closed
function Window:close(owner, native_closed)
	local options = self.options
	if self.active ~= owner then return false end
	self.active = nil
	owner.session:close()
	if native_closed then owner.view = nil end
	self.retiring = owner
	if not M.release(owner) then
		options.logger.error(options.app_id, "The %s retained native close ownership.", options.name)
		return false
	end
	self.retiring = nil
	options.logger.info(options.app_id, "Window closed: %s.", options.name)
	return true
end

--- Delivers the session state only to its current native page.
--- @param owner table Window owner.
--- @param state table The session's page state.
--- @return boolean submitted
function Window:send(owner, state)
	local options = self.options
	if self.active ~= owner or not owner.view then return false end
	local view = owner.view
	local encoded_ok, encoded = pcall(Json.encode, state)
	if not encoded_ok or type(encoded) ~= "string" then
		options.logger.error(options.app_id, "The state of the %s could not be encoded.", options.name)
		return false
	end
	local receiver = "window." .. options.receiver
	local accepted, receipt = pcall(function()
		return view:evaluateJavaScript("if(" .. receiver .. ")" .. receiver .. "(" .. encoded .. ")",
			function(_, script_error)
				if WebviewResult.is_error(script_error) then
					options.logger.error(options.app_id, "The page of the %s refused its state.", options.name)
				end
			end)
	end)
	if not accepted or receipt ~= view then
		options.logger.error(options.app_id, "The state of the %s could not reach its page.", options.name)
		return false
	end
	return self.active == owner and owner.view == view
end

--- Handles one page message for the owner it was armed for.
--- @param window table
--- @param owner table
--- @param message any
local function on_message(window, owner, message)
	local options = window.options
	if window.active ~= owner then return end
	local payload = type(message) == "table" and message.body or nil
	local handled, reply, close_window = xpcall(function() return owner.session:handle(payload) end, debug.traceback)
	if not handled then
		options.logger.error(options.app_id, "A request to the %s failed: %s.", options.name, tostring(reply))
		return
	end
	if close_window then window:close(owner) return end
	if type(reply) == "table" then window:send(owner, reply) end
end

--- Creates the native window of an owner.
--- @param window table
--- @param owner table
--- @return any view
local function build(window, owner)
	local options = window.options
	local geometry = assert(options.geometry(), "the geometry is missing")
	local channel, refusal = WebviewChannel.new(options.bridge)
	owner.controller = assert(channel, "the bridge could not be created: " .. tostring(refusal))
	local accepted = owner.controller:setCallback(function(message) on_message(window, owner, message) end)
	if accepted == false then error("the bridge callback was refused") end
	return options.builder.show_webview({
		delete_on_close = true,
		-- The factory names the window from the shared manifest and brands it once.
		frame = options.builder.get_centered_frame(geometry.width, geometry.height), app_id = options.app_id,
		style_masks = WebviewChannel.resizable_style(),
		assets_dir = require("core.fs.engine.paths").shared("ui/" .. options.app_id) .. "/",
		usercontent = owner.controller, allow_new_windows = false,
		is_current = function() return window.active == owner end,
		on_webview_created = function(view)
			owner.view = view
			return window.active == owner
		end,
		on_close = function() if window.active == owner then window:close(owner, true) end end,
	})
end

--- Opens the window, or focuses the one already open.
--- @param make_session function (owner) -> the page session; `owner` is a table
---   the caller may keep its own facts in.
--- @return boolean opened
function Window:open(make_session)
	local options = self.options
	if self.retiring then
		if not M.release(self.retiring) then return false end
		self.retiring = nil
	end
	local current = self.active
	if current then
		if not current.view then return false end
		return options.builder.force_focus(current.view, false,
			{ is_current = function() return self.active == current end }) == true
	end
	options.logger.start(options.app_id, "Opening the %s…", options.name)
	local owner = {}
	owner.session = make_session(owner)
	self.active = owner
	local ok, result = xpcall(function() return build(self, owner) end, debug.traceback)
	if not ok or not result or self.active ~= owner then
		if self.active == owner then self:close(owner) end
		options.logger.error(options.app_id, "The %s could not open: %s.", options.name, tostring(result))
		return false
	end
	options.logger.success(options.app_id, "Window opened: %s.", options.name)
	return true
end

return M
