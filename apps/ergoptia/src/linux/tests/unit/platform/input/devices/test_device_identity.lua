--- tests/unit/platform/input/devices/test_device_identity.lua

--- ==============================================================================
--- MODULE: Whose Keyboard An Input Device Is
--- DESCRIPTION:
--- A device is recognised by what the kernel says of it: injected or real, built
--- into the computer or plugged in, a key node of a keyboard set apart or the
--- pointer that shares its receiver.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.input_devices_fixture")

local CHASSIS = "/sys/class/dmi/id/chassis_type"
local USB, I8042, I2C, HOST, SPI = 0x03, 0x11, 0x18, 0x19, 0x1C

helpers.describe("device identity: injected devices", function()
	local Names = helpers.fresh_module("platform.input.device_names")

	helpers.it("recognises our own devices and the usual injectors by name, in any case", function()
		for _, name in ipairs({ Names.VIRTUAL_KEYBOARD, Names.VIRTUAL_POINTER, "ERGOPTI Something",
			"ydotoold virtual device", "ydotool", "Virtual core keyboard", "wlr VIRTUAL" }) do
			helpers.assert_eq(Names.is_synthetic_name(name), true, name)
		end
	end)

	helpers.it("takes no real keyboard for one", function()
		for _, name in ipairs({ "AT Translated Set 2 keyboard", "Logitech USB Receiver", "", "Vortex" }) do
			helpers.assert_eq(Names.is_synthetic_name(name), false, name)
		end
		helpers.assert_eq(Names.is_synthetic_name(nil), false)
		helpers.assert_eq(Names.is_synthetic_name(12), false)
	end)

	helpers.it("keeps the keyboard and the pointer under two names", function()
		helpers.assert_type(Names.VIRTUAL_KEYBOARD, "string")
		helpers.assert_type(Names.VIRTUAL_POINTER, "string")
		helpers.assert_true(Names.VIRTUAL_KEYBOARD ~= Names.VIRTUAL_POINTER)
	end)

	helpers.it("recognises a virtual device by where the kernel registered it", function()
		local paths = {
			{ "/devices/virtual/input/input12", true }, { "/devices/virtual/", true },
			{ "/devices/virtual", false }, { "/devices/virtualbox/input3", false },
			{ "/devices/pci0000:00/devices/virtual/input3", false }, { "devices/virtual/input3", false }, { "", false },
		}
		for _, case in ipairs(paths) do helpers.assert_eq(Names.is_virtual_sysfs(case[1]), case[2], case[1]) end
		helpers.assert_eq(Names.is_virtual_sysfs(nil), false, "no sysfs line says nothing")
		helpers.assert_eq(Names.is_virtual_sysfs(3), false)
	end)
end)

helpers.describe("device identity: the computer", function()
	local Identity = helpers.fresh_module("platform.input.keyboard_identity")

	helpers.it("has a keyboard of its own when its chassis is a portable one", function()
		-- SMBIOS 7.4.1: portable, laptop, notebook, hand held, sub notebook,
		-- tablet, convertible, detachable.
		local portable = { [8] = true, [9] = true, [10] = true, [11] = true, [14] = true, [30] = true, [31] = true, [32] = true }
		for kind = 1, 36 do
			local answer
			local served = Fixture.with_file(CHASSIS, kind .. "\n", function() answer = Identity.portable_chassis() end)
			helpers.assert_eq(answer, portable[kind] == true, "chassis type " .. kind)
			helpers.assert_eq(served, { opened = 1, closed = 1 }, "the file is given back")
		end
	end)

	helpers.it("has none it can name when the chassis is unknown", function()
		for _, content in ipairs({ false, "", "\n", "Laptop\n" }) do
			local answer
			Fixture.with_file(CHASSIS, content or nil, function() answer = Identity.portable_chassis() end)
			helpers.assert_eq(answer, false, "content " .. tostring(content))
		end
	end)
end)

helpers.describe("device identity: the keyboard", function()
	local Identity = helpers.fresh_module("platform.input.keyboard_identity")

	--- Names a device over the defaults of a plugged USB keyboard.
	local function name_of(device, portable)
		return Identity.of({ bus = device.bus or USB, name = device.name or "Some Keyboard",
			vendor = device.vendor or 0x046d, product = device.product or 0xc31c }, portable)
	end

	helpers.it("is built in on a bus only a computer's inside has", function()
		for _, bus in ipairs({ I2C, HOST, SPI }) do
			helpers.assert_eq(name_of({ bus = bus }, false), "built_in", "bus " .. bus)
		end
		for _, bus in ipairs({ USB, 0x05, 0x17, 0x1A, 0x1D }) do
			helpers.assert_eq(name_of({ bus = bus }, true), "046d_c31c", "bus " .. bus)
		end
	end)

	helpers.it("is built in on the PS/2 bus of a portable computer only", function()
		helpers.assert_eq(name_of({ bus = I8042, vendor = 1, product = 1 }, true), "built_in")
		helpers.assert_eq(name_of({ bus = I8042, vendor = 1, product = 1 }, false), "0001_0001", "a desktop's PS/2 socket")
	end)

	helpers.it("is built in when a MacBook says so in its name", function()
		helpers.assert_eq(name_of({ name = "Apple Internal Keyboard / Trackpad" }, false), "built_in")
		helpers.assert_eq(name_of({ name = "Apple Inc. Apple Internal Keyboard" }, true), "built_in")
		helpers.assert_eq(name_of({ name = "Apple Keyboard" }, true), "046d_c31c", "a plugged Apple keyboard is a model")
	end)

	helpers.it("has no name when the device states no identity", function()
		helpers.assert_eq(name_of({ vendor = 0, product = 0 }, true), nil)
	end)
end)

helpers.describe("device identity: the nodes of a keyboard set apart", function()
	local PAD, DESK = "046d_c31c", "05ac_0250"

	--- A device the kernel lists.
	local function device(path, product, handlers, bus)
		return { path = path, bus = bus or USB, vendor = product == 0x0250 and 0x05ac or 0x046d, product = product,
			name = "Node", handlers = handlers or { "kbd" } }
	end

	--- The chosen paths after add(), and the module.
	local function added(ids, chosen, devices, chassis)
		local Nodes = helpers.fresh_module("platform.input.apart_nodes")
		Nodes.set_keyboards(ids)
		local served = Fixture.with_file(CHASSIS, chassis or "3\n", function()
			Nodes.add(chosen, devices, function(dev) return dev.path end)
		end)
		return chosen, Nodes, served
	end

	helpers.it("are read, in order, with nothing of another keyboard", function()
		local chosen, Nodes = added({ PAD }, { "/e5" }, {
			device("/e9", 0xc31c), device("/e2", 0xc31c, { "sysrq", "kbd", "event2" }), device("/e3", 0x0250), device("/e5", 0xc31c),
		})
		helpers.assert_eq(chosen, { "/e2", "/e5", "/e9" })
		for path, held in pairs({ ["/e2"] = true, ["/e9"] = true, ["/e3"] = false, ["/e5"] = false }) do
			helpers.assert_eq(Nodes.holds(path), held, path)
		end
		helpers.assert_eq(Nodes.holds(nil), false, "a device without a path is no node")
	end)

	helpers.it("leave out a node that is no key node", function()
		local mute = device(nil, 0xc31c)
		helpers.assert_eq((added({ PAD }, { "/e5" }, { mute })), { "/e5" })
	end)

	helpers.it("leave out the mouse and the controller behind the same receiver", function()
		for _, handler in ipairs({ "mouse0", "mouse12", "js0", "js10" }) do
			helpers.assert_eq((added({ PAD }, { "/e5" }, { device("/e2", 0xc31c, { "kbd", handler }) })), { "/e5" }, handler)
		end
		for _, handler in ipairs({ "mouse", "mousedev0", "xmouse0", "mouse0x", "js", "xjs0", "js0x" }) do
			helpers.assert_eq((added({ PAD }, { "/e5" }, { device("/e2", 0xc31c, { handler }) })), { "/e2", "/e5" }, handler)
		end
	end)

	helpers.it("include the built-in keyboard's of a portable computer", function()
		local devices = { device("/e2", 0xc31c, nil, I8042) }
		helpers.assert_eq((added({ "built_in" }, { "/e5" }, devices, "10\n")), { "/e2", "/e5" }, "a notebook's own")
		helpers.assert_eq((added({ "built_in" }, { "/e5" }, devices, "3\n")), { "/e5" }, "a desktop's socket")
	end)

	helpers.it("belong to every keyboard named, and to none without an identity", function()
		local nameless = device("/e4", 0)
		nameless.vendor = 0
		local chosen = added({ PAD, DESK }, { "/e5" }, { device("/e2", 0xc31c), device("/e3", 0x0250), nameless })
		helpers.assert_eq(chosen, { "/e2", "/e3", "/e5" })
	end)

	helpers.it("add nothing when no keyboard is read or none is set apart", function()
		local devices = { device("/e2", 0xc31c) }
		for _, case in ipairs({ { { PAD }, {} }, { {}, { "/e5" } } }) do
			local before = #case[2]
			local chosen, Nodes, served = added(case[1], case[2], devices)
			helpers.assert_eq(#chosen, before)
			helpers.assert_eq(Nodes.holds("/e2"), false)
			helpers.assert_eq(served.opened, 0, "the computer is not even asked what it is")
		end
	end)

	helpers.it("are forgotten at the next listing without them", function()
		local _, Nodes = added({ PAD }, { "/e5" }, { device("/e2", 0xc31c) })
		helpers.assert_eq(Nodes.holds("/e2"), true)
		Nodes.add({}, {}, function() return nil end)
		helpers.assert_eq(Nodes.holds("/e2"), false)
	end)
end)

helpers.describe("device identity: read admission", function()
	local Access = helpers.fresh_module("platform.input.device_access")

	helpers.it("opens for reading without waiting, and gives the descriptor back", function()
		local seen = {}
		local native = {
			constants = { O_RDONLY = 64, O_NONBLOCK = 2048 },
			fs_open = function(path, flags, mode) seen = { path, flags, mode }; return 7 end,
			fs_close = function(descriptor) seen.closed = descriptor; return true end,
		}
		helpers.assert_eq({ Access.readable("/dev/input/event3", native) }, { true })
		helpers.assert_eq(seen, { "/dev/input/event3", 2112, 0, closed = 7 })
	end)

	helpers.it("refuses a path C would cut short, wherever the cut is", function()
		local native = { constants = { O_RDONLY = 0, O_NONBLOCK = 2048 }, fs_open = function() return 7 end,
			fs_close = function() return true end }
		for _, path in ipairs({ "\0", "\0/dev/null", "/dev/null\0", "" }) do
			helpers.assert_eq({ Access.readable(path, native) }, { false, "EINVAL" })
		end
		helpers.assert_eq({ Access.readable(nil, native) }, { false, "EINVAL" })
	end)
end)
