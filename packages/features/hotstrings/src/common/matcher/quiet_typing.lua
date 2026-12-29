--- _shared/hotstrings/engine/matcher/quiet_typing.lua

--- ==============================================================================
--- MODULE: Quiet Typing (« leave my text alone »)
--- DESCRIPTION:
--- One switch, for a name, a foreign sentence or a line of code: while it is on,
--- nothing changes what was typed unless the magic key asks for it. The hotstrings
--- that end with that key still expand; the other ones, the corrections, the
--- typography, the result of a sum, the reminder and the space added after an
--- expansion stay out. A pause stops every feature and an application list lasts;
--- this one is for the moment.
--- macOS and Linux run this module, Windows its twin in
--- hotstrings/engine/matcher/quiet_typing.ahk; the three replay
--- _shared/tests/corpus/hotstrings/quiet_typing_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. In memory only: a switch forgotten on would look like a broken program after
---    the next start, so each start begins with it off, as on the phones.
--- 2. Asked of each candidate, not of the winner: a silenced entry leaves its place
---    to one that ends with the magic key.
--- 3. What a key accepts (a completion, a suggestion) is asked for, so it stays.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "hotstrings.quiet_typing"

local _on = false
local _magic_key = nil
local _listener = nil

--- Gives the switch the driver's magic key. Each start of the hotstring engine
--- owns it: a new one in the same process begins with the switch off.
--- @param magic_key function () -> string, the magic key in effect.
function M.install(magic_key)
	if type(magic_key) ~= "function" then error("quiet typing needs the magic key", 2) end
	_magic_key, _listener, _on = magic_key, nil, false
end

--- Names the one listener of the switch: the driver's notice and its menu.
--- @param listener function (on: boolean)
function M.follow(listener)
	if type(listener) ~= "function" then error("quiet typing needs its listener", 2) end
	if _magic_key == nil then error("quiet typing is not installed", 2) end
	_listener = listener
end

--- Whether the text is left alone.
--- @return boolean
function M.is_on()
	return _on
end

--- Turns the switch over.
--- @return boolean on The new state.
function M.toggle()
	if _magic_key == nil then error("quiet typing is not installed", 2) end
	_on = not _on
	Logger.info(LOG, "Quiet typing: %s.", _on and "on" or "off")
	if _listener then _listener(_on) end
	return _on
end

--- Whether a hotstring stays out: the switch is on and the magic key does not end
--- its trigger. Without case, as a letter magic key completes an uppercase trigger.
--- @param mapping table A loaded mapping.
--- @return boolean
function M.silences(mapping)
	if not _on then return false end
	local magic = _magic_key()
	return mapping.trigger:sub(-#magic):lower() ~= magic:lower()
end

return M
