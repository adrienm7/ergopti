--- keyboard/engine/runtime/connected_keyboards.lua

--- ==============================================================================
--- MODULE: Connected Keyboards (macOS)
--- DESCRIPTION:
--- The keyboards the I/O Registry lists now, as tap_hold.toml `[keyboards]`
--- names them: by model, or the computer's own.
---
--- FEATURES & RATIONALE:
--- 1. ioreg runs as a child process and answers in a callback: a keystroke
---    never waits for it.
--- 2. Karabiner's own virtual keyboard is no keyboard of the user's.
--- ==============================================================================

local M = {}

local Keyboards = require("tap_hold.engine.keyboards")
local Logger = require("core.logger.engine.logger")

local LOG = "karabiner"
local IOREG = "/usr/sbin/ioreg"
-- Every HID device, its own properties only, as a property list.
local LIST_HID_DEVICES = { "-r", "-c", "IOHIDDevice", "-d", "1", "-a" }
-- The HID usage of a keyboard: Generic Desktop, Keyboard.
local GENERIC_DESKTOP, KEYBOARD = 0x01, 0x06
local VIRTUAL_KEYBOARD_MAKER = "Karabiner"

--- The keyboards among the registry's devices, one entry per model, by name.
--- @param devices any The decoded property list, an array of property tables.
--- @return table Array of { id, name }.
function M.of(devices)
	local seen, listed = {}, {}
	for _, device in ipairs(type(devices) == "table" and devices or {}) do
		local name = type(device.Product) == "string" and device.Product or ""
		if device.PrimaryUsagePage == GENERIC_DESKTOP and device.PrimaryUsage == KEYBOARD
			and not name:find(VIRTUAL_KEYBOARD_MAKER, 1, true) then
			local id = device["Built-In"] == true and Keyboards.BUILT_IN or Keyboards.model_id(device.VendorID, device.ProductID)
			if id and not seen[id] then
				seen[id] = true
				listed[#listed + 1] = { id = id, name = name }
			end
		end
	end
	table.sort(listed, function(left, right) return left.name == right.name and left.id < right.id or left.name < right.name end)
	return listed
end

--- Lists the keyboards connected now.
--- @param on_done function (keyboards) Called once; an empty list when the
---   registry could not be read, which the log says.
function M.list(on_done)
	require("core.process.adapters.shell_runner").run(IOREG, LIST_HID_DEVICES, function(ok, output)
		local decoded, devices = false, nil
		if ok and output ~= "" then decoded, devices = pcall(hs.plist.readString, output) end
		if not decoded or type(devices) ~= "table" then
			Logger.warn(LOG, "The connected keyboards could not be listed: only those of the file are shown.")
		end
		on_done(M.of(decoded and devices or nil))
	end)
end

return M
