--- platform/input/keyboard_identity.lua

--- ==============================================================================
--- MODULE: Keyboard Identity (Linux)
--- DESCRIPTION:
--- Names the keyboard an input device belongs to, as the `[keyboards]` tables of
--- tap_hold.toml do: its model, or the one built into the computer.
--- ==============================================================================

local M = {}

local Keyboards = require("tap_hold.engine.keyboards")

-- linux/input.h bus types a keyboard is wired to inside a computer. i8042 also
-- carries a desktop's PS/2 socket, so it counts only in a portable chassis.
local BUS_I8042 = 0x11
local BUILT_IN_BUSES = { [0x18] = true, [0x19] = true, [0x1C] = true } -- I2C, HOST, SPI

-- A MacBook's own keyboard sits on USB and says so in its name.
local BUILT_IN_NAME = "apple internal keyboard"

-- SMBIOS chassis types of a computer with its own keyboard: portable, laptop,
-- notebook, hand held, sub notebook, tablet, convertible, detachable.
local CHASSIS_TYPE_PATH = "/sys/class/dmi/id/chassis_type"
local PORTABLE_CHASSIS = { [8] = true, [9] = true, [10] = true, [11] = true, [14] = true, [30] = true, [31] = true, [32] = true }

--- Whether this computer has a keyboard of its own.
--- @return boolean
function M.portable_chassis()
	local fh = io.open(CHASSIS_TYPE_PATH, "r")
	if not fh then return false end
	local kind = tonumber(fh:read("*l") or "")
	fh:close()
	return PORTABLE_CHASSIS[kind] == true
end

--- Names the keyboard a device belongs to, as tap_hold.toml `[keyboards]` does.
--- @param dev table Device descriptor.
--- @param portable boolean Whether the computer is a portable one.
--- @return string|nil id Nil for a device that states no identity.
function M.of(dev, portable)
	if BUILT_IN_BUSES[dev.bus] or (dev.bus == BUS_I8042 and portable)
		or dev.name:lower():find(BUILT_IN_NAME, 1, true) then return Keyboards.BUILT_IN end
	return Keyboards.model_id(dev.vendor, dev.product)
end

return M
