--- platform/input/apart_nodes.lua

--- ==============================================================================
--- MODULE: Key Nodes Of The Keyboards Set Apart (Linux)
--- DESCRIPTION:
--- Most USB keyboards report their media keys on an input node of their own, which
--- the daemon leaves to the desktop: it has a tilt and a volume axis, or no
--- « keyboard » in its name. A keyboard that tap_hold.toml `[keyboards]` sets apart
--- has every key node read, or a media key set there would do nothing.
--- ==============================================================================

local M = {}

local KeyboardIdentity = require("platform.input.keyboard_identity")

-- The keyboards, by id, and the nodes they brought at the last listing.
local _keyboards, _nodes = {}, {}

--- Names the keyboards set apart, from the next listing on.
--- @param ids table Array of ids (platform/input/keyboard_identity.lua).
function M.set_keyboards(ids)
	_keyboards = {}
	for _, id in ipairs(ids) do _keyboards[id] = true end
end

--- Whether a node is read for a keyboard set apart, its axes with it.
--- @param path string|nil
--- @return boolean
function M.holds(path) return path ~= nil and _nodes[path] == true end

--- Whether a device is a pointer or a game controller, which shares a receiver, and
--- so its identity, with a keyboard.
local function moves_a_pointer(dev)
	for _, handler in ipairs(dev.handlers) do
		if handler:match("^mouse%d+$") or handler:match("^js%d+$") then return true end
	end
	return false
end

--- Adds the other key nodes of those keyboards to the ones chosen, in order.
--- @param chosen table Array of paths, added to in place; none is added to none.
--- @param devices table device_finder's parse_devices().
--- @param key_node function (dev) -> its path when it is a physical key node.
function M.add(chosen, devices, key_node)
	_nodes = {}
	if #chosen == 0 or next(_keyboards) == nil then return end
	local taken, portable = {}, KeyboardIdentity.portable_chassis()
	for _, path in ipairs(chosen) do taken[path] = true end
	for _, dev in ipairs(devices) do
		local path = key_node(dev)
		if path and not taken[path] and not moves_a_pointer(dev) and _keyboards[KeyboardIdentity.of(dev, portable) or ""] then
			_nodes[path], chosen[#chosen + 1] = true, path
		end
	end
	table.sort(chosen)
end

return M
