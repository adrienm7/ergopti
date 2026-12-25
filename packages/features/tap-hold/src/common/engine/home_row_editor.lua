--- _shared/tap_hold/engine/home_row_editor.lua

--- ==============================================================================
--- MODULE: Home Row Window Session (shared)
--- DESCRIPTION:
--- The session behind the window of the home row modifiers (_shared/ui/home_row):
--- what the `[home_row]` table of tap_hold.toml says, one message per change, and
--- the test area that shows how each letter struck is understood. The driver
--- brings its file, its layout and its keyboard through ports;
--- windows/tap_hold/ui/home_row_window.ahk ports this session.
---
--- FEATURES & RATIONALE:
--- 1. The page sends the whole table, only the values that differ from the
---    defaults in it, and the reader that serves the driver judges it: a table it
---    would refuse a value of is not written.
--- 2. The test area shows the driver's own decisions where the driver can tell
---    them (ports.test). Elsewhere the page sends its keys and the same machine
---    decides them here, the driver's own being set aside meanwhile.
--- ==============================================================================

local M = {}

local EditorSession = require("core.ui.engine.editor_session")
local HomeRow = require("tap_hold.engine.home_row")
local Settings = require("tap_hold.engine.home_row_settings")

--- The page's id in _shared/ui/apps.manifest.json.
M.APP_ID = "home_row"
--- The page's native bridge name.
M.BRIDGE_NAME = "home_row_bridge"
--- The page function that receives the state and the decisions.
M.RECEIVE = "receiveHomeRow"
--- Why the home row does nothing while the tap-holds are off, as a locale key.
M.OFF_REASON = "home_row.off_reason"

local REQUIRED_PORTS = { "read", "write", "board", "layout", "push" }

-- One token per window: a message from a page the host replaced is refused.
local _serial = 0

local Session = {}
Session.__index = Session





-- ============================
-- ============================
-- ======= 1/ The state =======
-- ============================
-- ============================

local function is_table(value)
	return type(value) == "table" and value[1] == nil
end

--- Creates a session.
--- @param ports table {
---   platform = "linux"|"macos",
---   read() -> the decoded tap_hold.toml; write(what, mutate) -> boolean, whether the
---   change is saved and in force; board() -> the decoded _shared home_row.toml;
---   layout() -> the layout's name and what its keys type; push(message);
---   lone_tap_ms() -> number;
---   fingering() -> string|nil, the user's fingering profile as the Studio stored it;
---   reason() -> string|nil, the locale key of why the driver cannot run it now;
---   test(decide) -> boolean|nil, has the driver tell its decisions, ends that with
---   nil; false when it cannot, and then set_aside(on) keeps it from the page's keys }
--- @return table session
function M.new(ports)
	EditorSession.require_ports(ports, "home row window", "platform", REQUIRED_PORTS)
	_serial = _serial + 1
	return setmetatable({ ports = ports, token = "home-row-" .. _serial, closed = false, busy = false, ready = false }, Session)
end

--- What the page draws.
--- @param notice string|nil "saved" or "write_refused".
--- @return table state
function Session:state(notice)
	local ports = self.ports
	local board = ports.board()
	local settings = Settings.read(ports.read(), board, ports.platform, is_table, function() end)
	local layout, levels = ports.layout()
	return { session = self.token, platform = ports.platform, settings = settings, board = board, layout = layout,
		levels = levels, fingering = ports.fingering and ports.fingering() or nil,
		reason = ports.reason and ports.reason() or nil, notice = notice }
end





-- ==============================
-- ==============================
-- ======= 2/ The changes =======
-- ==============================
-- ==============================

local HANDLERS = {}

--- Writes the table the page sends, empty for the defaults.
function HANDLERS.set(self, message)
	local table_sent = message.home_row
	if type(table_sent) ~= "table" then return nil end
	local refused = false
	Settings.read({ [Settings.SECTION] = table_sent }, self.ports.board(), self.ports.platform, is_table,
		function() refused = true end)
	if refused then return self:state("write_refused") end
	local saved = self:run(self.ports.write, "home row", function(document)
		document[Settings.SECTION] = next(table_sent) ~= nil and table_sent or nil
	end)
	return self:state(saved == true and "saved" or "write_refused")
end





-- ================================
-- ================================
-- ======= 3/ The test area =======
-- ================================
-- ================================

--- Sends the page what became of a letter.
local function tell(self, code, became, why, waited_ms)
	local settings = Settings.read(self.ports.read(), self.ports.board(), self.ports.platform, is_table, function() end)
	self.ports.push({ session = self.token, decision = { code = code, became = became, why = why,
		waited = math.floor(waited_ms + 0.5), modifier = settings.keys[code] } })
end

--- A machine of this session's own, for the keys the page sends.
local function own_machine(self)
	local board = self.ports.board()
	local settings = Settings.read(self.ports.read(), board, self.ports.platform, is_table, function() end)
	local spec = Settings.machine(settings, board, function(code) return code end, self.ports.lone_tap_ms())
	if spec == nil then return nil end
	return HomeRow.new(spec, { emit = function() end, layer_active = function() return false end,
		modifier_held = function() return false end,
		trace = function(...) tell(self, ...) end })
end

local function stop_test(self)
	if not self.testing then return end
	self.testing, self.machine = false, nil
	if self.driver_tells then self.ports.test(nil)
	elseif self.ports.set_aside then self.ports.set_aside(false) end
end

--- Starts or ends the test area: the page's field takes or loses the focus.
function HANDLERS.test(self, message)
	stop_test(self)
	if message.on ~= true then return nil end
	self.testing = true
	self.driver_tells = self.ports.test ~= nil
		and self.ports.test(function(...) if not self.closed then tell(self, ...) end end) == true
	if not self.driver_tells then
		self.machine = own_machine(self)
		if self.ports.set_aside then self.ports.set_aside(true) end
	end
	return nil
end

--- The machine's next deadline, for the page's own clock.
local function tell_deadline(self)
	self.ports.push({ session = self.token, deadline = self.machine:deadline() or false })
end

--- A key of the test field, on the page's clock, where the driver does not tell.
function HANDLERS.key(self, message)
	if not self.machine or type(message.code) ~= "string" or type(message.at) ~= "number" then return nil end
	if message.value ~= HomeRow.DOWN and message.value ~= HomeRow.UP then return nil end
	self.machine:event(message.code, message.value, message.at)
	tell_deadline(self)
	return nil
end

--- The page's clock reached the deadline.
function HANDLERS.tick(self, message)
	if not self.machine or type(message.at) ~= "number" then return nil end
	self.machine:tick(message.at)
	tell_deadline(self)
	return nil
end





-- ==========================
-- ==========================
-- ======= 4/ Session =======
-- ==========================
-- ==========================

EditorSession.extend(Session, HANDLERS)

--- Ends the session: later messages are refused.
function Session:close()
	stop_test(self)
	self.closed = true
end

--- Opens the window, or brings forward the one already open.
--- @param window table core/ui/ui/session_window.lua of the driver.
--- @param ports function (owner) -> the ports of the new session.
--- @return boolean opened
function M.open(window, ports) return EditorSession.open(window, M.new, ports) end

--- The home row's own part of the Studio's folder of layout sources.
--- @param folder string The configuration folder.
--- @param layouts table The decoded _shared layouts/data/defaults.json.
--- @return string path The user's fingering profile.
function M.fingering_path(folder, layouts)
	return folder .. "/" .. layouts.source.folder .. "/" .. layouts.studio.profile_file
end

return M
