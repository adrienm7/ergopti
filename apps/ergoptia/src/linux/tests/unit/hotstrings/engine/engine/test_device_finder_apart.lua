--- tests/unit/hotstrings/engine/engine/test_device_finder_apart.lua

--- ==============================================================================
--- MODULE: Key Nodes Of A Keyboard Set Apart (Linux)
--- DESCRIPTION:
--- The media keys of most USB keyboards come from a node of their own, which the
--- finder leaves to the desktop: its name says no « keyboard », or it has a volume
--- and a tilt axis. A keyboard tap_hold.toml sets apart has every key node read,
--- the pointer that shares its receiver left alone.
--- ==============================================================================

local helpers = require("tests.helpers")

local PROC = "/proc/bus/input/devices"
local NODES = {
	{ 3, "Pad K120", "sysrq kbd event3 leds", "120013", "046d", "c31c", "402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe" },
	{ 4, "Pad K120 Consumer Control", "kbd event4", "1f", "046d", "c31c", "3f000303ff 0 0 483ffff17aff32d bfd4444600000000 1 130ff38b17c007 ffff7bfad9415fff ffbeffdfffefffff fffffffffffffffe" },
	{ 5, "Pad K120 Mouse", "mouse0 event5", "17", "046d", "c31c", "ffff0000 0 0 0 0" },
	{ 6, "Desk Keyboard", "sysrq kbd event6 leds", "120013", "05ac", "0250", "402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe" },
	{ 7, "Desk Media", "kbd event7", "1f", "05ac", "0250", "3f000303ff 0 0 0 0" },
}

--- Runs body(Finder) with these nodes in the kernel's list.
local function with_nodes(body)
	local blocks = {}
	for _, node in ipairs(NODES) do
		blocks[#blocks + 1] = table.concat({ "I: Bus=0003 Vendor=" .. node[5] .. " Product=" .. node[6] .. " Version=0111",
			'N: Name="' .. node[2] .. '"', "S: Sysfs=/devices/pci0000:00/usb1/input/input" .. node[1], "H: Handlers=" .. node[3],
			"B: EV=" .. node[4], "B: KEY=" .. node[7] }, "\n")
	end
	local MODULE, NODES_MODULE = "hotstrings.engine.device_finder", "platform.input.apart_nodes"
	local kept, kept_nodes, open = package.loaded[MODULE], package.loaded[NODES_MODULE], io.open
	package.loaded[MODULE], package.loaded[NODES_MODULE] = nil, nil
	local ok, detail = xpcall(function()
		local Finder = require(MODULE)
		io.open = function(path, ...)
			if path ~= PROC then return open(path, ...) end
			local file = io.tmpfile()
			file:write(table.concat(blocks, "\n\n") .. "\n")
			file:seek("set")
			return file
		end
		body(Finder)
	end, debug.traceback)
	io.open, package.loaded[MODULE], package.loaded[NODES_MODULE] = open, kept, kept_nodes
	if not ok then error(detail, 0) end
end

local function event(number) return "/dev/input/event" .. number end

helpers.describe("the key nodes of a keyboard set apart (keyboards-apart-every-node)", function()
	helpers.it("the media keys stay the desktop's while no keyboard is set apart", function()
		with_nodes(function(Finder)
			local keyboards, pointers = Finder.find_devices()
			helpers.assert_eq(keyboards, { event(3), event(6) })
			helpers.assert_eq(pointers, { event(4), event(5), event(7) })
			helpers.assert_eq((Finder.is_interceptable_key_device(event(4))), false)
		end)
	end)

	helpers.it("the pad's media keys are read, its mouse and the other keyboard's are not", function()
		with_nodes(function(Finder)
			Finder.set_keyboards_apart({ "046d_c31c" })
			local keyboards, pointers = Finder.find_devices()
			helpers.assert_eq(keyboards, { event(3), event(4), event(6) })
			helpers.assert_eq(pointers, { event(5), event(7) }, "one node is not read twice")
			helpers.assert_eq((Finder.is_interceptable_key_device(event(4))), true)
			helpers.assert_eq((Finder.is_interceptable_event_mask(0x1f, event(4))), true)
			helpers.assert_eq((Finder.is_interceptable_event_mask(0x1f, event(7))), false)
			helpers.assert_eq(Finder.connected_keyboards(), { { id = "05ac_0250", name = "Desk Keyboard" }, { id = "046d_c31c", name = "Pad K120" } })
		end)
	end)

	helpers.it("the node is given back when the keyboard is no longer set apart", function()
		with_nodes(function(Finder)
			Finder.set_keyboards_apart({ "046d_c31c" })
			Finder.find_devices()
			Finder.set_keyboards_apart({})
			helpers.assert_eq((Finder.find_devices()), { event(3), event(6) })
			helpers.assert_eq((Finder.is_interceptable_key_device(event(4))), false)
		end)
	end)
end)
