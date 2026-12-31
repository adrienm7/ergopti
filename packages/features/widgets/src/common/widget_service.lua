--- common/widgets/engine/widget_service.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Service
--- DESCRIPTION:
--- The one desk of widgets of the program on macOS and Linux, and the file it is kept
--- in. Each system gives its ports; Windows does the same in widgets/ui/desk.ahk.
---
--- FEATURES & RATIONALE:
--- 1. A user without a widget pays for one read of a file that is not there: neither
---    the engine nor the painter is loaded until a widget exists or the page opens.
--- 2. The file is not a setting: the places belong to this computer and its screens,
---    so they are neither exported nor copied to another one.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "metrics.widgets"
--- The file of the widgets, in the folder of what belongs to this computer.
M.FILE = "desktop_widgets.txt"
--- What a reset took away, beside it: nothing was asked before.
M.FILE_BEFORE_RESET = "desktop_widgets_before_reset.txt"

local _host = nil
local _desk = nil

--- Completes the ports of a system with what macOS and Linux read alike.
--- @param ports table Those only the system can give.
--- @param system string The system, as the names of the keys tell it.
--- @param I18n table The texts of the program, which reach the menu and its actions.
--- @param owner function owner() -> table { is_on, enable } of the statistics.
--- @return table ports The same table.
function M.with_common_ports(ports, system, I18n, owner)
	ports.language, ports.text = I18n.get_locale, I18n.get
	ports.is_on = function() return owner().is_on() end
	ports.enable = function() return owner().enable() end
	ports.today = function() return os.date("%Y-%m-%d"), tonumber(os.date("%u")) end
	ports.shortcut = function(stored) return require("widgets.engine.widget_desk").shortcut_label(stored, system, I18n.get) end
	ports.application = function(stored) return stored end
	return ports
end

--- @param host table { read() -> text|nil, write(text) -> boolean, keep_copy(text) -> boolean what a reset takes away, ports() -> the other ports of widget_desk.lua,
---   timings the registry of the system, on_change() called when the menu has another tick to draw,
---   follow() or nil, called when the page opened: a system without a turn of its own starts one }
function M.bind(host)
	if _host then error("the desktop widgets are bound already", 2) end
	_host = host
end

--- Whether the system gave its ports.
--- @return boolean
function M.is_bound()
	return _host ~= nil
end

--- The desk, created at its first use.
--- @return table
function M.desk()
	if _desk then return _desk end
	assert(_host, "the desktop widgets are not bound")
	local ports, Timings = _host.ports(), _host.timings
	ports.read, ports.write = _host.read, _host.write
	_desk = require("widgets.engine.widget_desk").new(ports, {
		read_ms = Timings.ms("ui", "widgets_read_ms"), watch_ms = Timings.ms("ui", "widgets_watch_ms"),
		live_ms = Timings.ms("ui", "widgets_live_ms"),
	}, _host.on_change)
	Logger.info(LOG, "The desktop widgets are ready.")
	return _desk
end

--- Puts the widgets back where they were; loads nothing when there is none.
--- @return boolean restored
function M.restore()
	if _desk then return true end
	local text = _host.read()
	-- The first line is the state of the desk; each other one is a widget.
	if not text or not text:find("\n.") then return false end
	M.desk():tick()
	return true
end

--- Whether something has to run.
--- @return boolean
function M.is_needed()
	return _desk ~= nil and _desk:is_needed()
end

--- Tells the system that something may have to run from now on.
function M.follow()
	if _host and _host.follow then _host.follow() end
end

--- One turn. A failure here is said and costs the turn, nothing else.
function M.tick()
	if not _desk then return end
	local turned, failure = pcall(_desk.tick, _desk)
	if not turned then Logger.error(LOG, "A turn of the desktop widgets failed: %s.", tostring(failure)) end
end

--- Whether widgets are shown, for the tick of the menu.
--- @return boolean
function M.is_visible()
	return _desk ~= nil and _desk:is_visible()
end

--- Whether the user added a widget.
--- @return boolean
function M.has_widgets()
	return _desk ~= nil and #_desk.owner.board.widgets > 0
end

--- Whether the widgets are kept where they are, for the tick of the menu.
--- @return boolean
function M.is_locked()
	return _desk ~= nil and _desk:is_locked()
end

--- Shows the widgets or hides them, locks them or lets them go; without any, opens the gallery.
--- @param open function open(target) opens the page.
--- @param field string "hidden" or "locked".
--- @return boolean done
function M.toggle(open, field)
	if not M.has_widgets() then return open("gallery") end
	_desk:toggle(field)
	return true
end

--- Puts other widgets in the place of the present ones, on the desktop and in the file.
--- @param text string
--- @return boolean written
local function replace(text)
	if _desk then return _desk:replace(text) end
	return _host.write(text) == true
end

--- The part of the widgets in a reset of the whole configuration: there is none at the
--- installation, so there is none after it. A reset refused elsewhere brings them back.
--- @return table participant See settings/engine/scope/participant.lua.
function M.scope_participant()
	local before = nil
	local owner = {
		revert = function() return before == nil or replace(before) end,
		release = function() before = nil end,
		pending = function() return false end,
		retry_restore = function() return true end,
	}
	return require("settings.engine.scope.participant").synchronous({
		owner = function() return owner end,
		apply = function()
			local text = _host.read()
			if text == nil or text == "" then return true end
			if _host.keep_copy(text) ~= true then return false, "the widgets could not be copied" end
			if not replace("") then
				replace(text)
				return false, "the widgets could not be written"
			end
			before = text
			Logger.info(LOG, "The desktop widgets were taken away by a reset; their copy is %s.", M.FILE_BEFORE_RESET)
			return true
		end,
	})
end

--- Test seam: forgets the desk and its ports.
function M._reset()
	_host, _desk = nil, nil
end

return M
