--- tests/unit/hotstrings/engine/engine/test_device_finder_parsing.lua

--- ==============================================================================
--- MODULE: Device Finder Parsing and Admission — Unit Tests (Linux)
--- DESCRIPTION:
--- The exact record one kernel block parses to, which paths and event bitmaps
--- are admitted with which reason, which sysfs paths prove physical hardware
--- and what the pointer pin accepts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.device_finder_world")

local block, event = World.block, World.event

local function parse(text)
	local parsed
	World.run("", function(Finder) parsed = Finder.parse_devices(text) end)
	return parsed
end

helpers.describe("device finder parsing: records", function()
	helpers.it("device finder parsing, gives a bare identity line empty fields", function()
		helpers.assert_eq(parse("I:"), { { name = "", sysfs = "", ev_mask = 0, key_mask_low = 0, key_mask_32 = 0,
			handlers = {} } })
	end)

	helpers.it("device finder parsing, reads identity fields by name and ignores stray lines", function()
		local devices = parse('N: Name="stray"\n\nI: Vendor=046d Product=c31c Bus=0005\nS: Sysfs=/devices/x  \n')
		helpers.assert_eq(#devices, 1)
		helpers.assert_eq(devices[1].bus, 5)
		helpers.assert_eq(devices[1].sysfs, "/devices/x")
		helpers.assert_eq(devices[1].name, "")
	end)

	-- KEY words, then the low mask and the 32-bit mask they stand for.
	local KEYS = {
		{ "fffffffffffffffe", 0xfffffffffffe, 0 },
		{ " ", 0, 0 },
		{ "1 2", 2, 2 ^ 32 + 2 },
		{ "12345678 9abcdef0", 0x9abcdef0, 0x5678 * 2 ^ 32 + 0x9abcdef0 },
		{ "123456789 1", 1, 0 },
		{ "1 123456789", 0x123456789, 0 },
		{ "7", 7, 0 },
		{ "123456789", 0x123456789, 0 },
	}
	for index, case in ipairs(KEYS) do
		helpers.it("device finder parsing, reads the key bitmap of case " .. index, function()
			local device = parse("I:\nB: KEY=" .. case[1] .. "\n")[1]
			helpers.assert_eq(device.key_mask_low, case[2])
			helpers.assert_eq(device.key_mask_32, case[3])
		end)
	end

	helpers.it("device finder parsing, refuses text that is no string and reports the block count", function()
		World.run("", function(Finder)
			local result
			local lines = Seams.logs(function() result = Finder.parse_devices(5) end)
			helpers.assert_eq(result, {})
			helpers.assert_eq(lines, { "error|parse_devices(): expected string, got number." })
			helpers.assert_eq(Seams.logs(function() Finder.parse_devices("I:\n") end),
				{ "done|Parsed 1 device block(s)." })
			helpers.assert_eq(Seams.tags(function() Finder.parse_devices("") end), { "hotstrings.engine.device_finder" })
		end)
	end)
end)

helpers.describe("device finder parsing: admission reasons", function()
	local KEYS = {
		{ number = 1, ev = "0", handlers = "sysrq event1" },
		{ number = 2 },
		{ number = 3, ev = "3", name = "Desk" },
		{ number = 4, ev = "1", name = "Lid" },
		{ number = 5, ev = "17", name = "Mouse" },
	}
	local text = {}
	for _, node in ipairs(KEYS) do text[#text + 1] = block(node) end

	local PATHS = {
		{ nil, "no device path" }, { "", "no device path" }, { 5, "no device path" },
		{ "mutated", "mutated is not an /dev/input/eventN node" },
		{ "/dev/input/mouse0", "/dev/input/mouse0 is not an /dev/input/eventN node" },
		{ "/tmp/event3", "/tmp/event3 is not an /dev/input/eventN node" },
		{ event(4), event(4) .. " (Lid) reports no EV_KEY capability" },
		{ event(9), event(9) .. " is not listed in /proc/bus/input/devices" },
	}
	for index, case in ipairs(PATHS) do
		helpers.it("device finder parsing, says why path " .. index .. " is no key node", function()
			World.run(table.concat(text), function(Finder)
				helpers.assert_eq({ Finder.is_key_device(case[1]) }, { false, case[2] })
			end)
		end)
	end

	helpers.it("device finder parsing, finds the listed node past the others", function()
		World.run(table.concat(text), function(Finder)
			helpers.assert_eq(Finder.is_key_device(event(3)), true)
			helpers.assert_eq({ Finder.is_interceptable_key_device(event(4)) },
				{ false, event(4) .. " (Lid) reports no EV_KEY capability" })
			helpers.assert_eq({ Finder.is_interceptable_key_device(event(5)) },
				{ false, event(5) .. " reports EV_REL/EV_ABS axes that the keyboard output cannot forward" })
		end)
	end)

	local MASKS = {
		{ "text", "invalid event capability bitmap" }, { -1, "invalid event capability bitmap" },
		{ 1.5, "invalid event capability bitmap" }, { 4294967296, "invalid event capability bitmap" },
		{ 0, "reports no EV_KEY capability" },
		{ 0xffffffff, "reports EV_REL/EV_ABS axes that the keyboard output cannot forward" },
	}
	for index, case in ipairs(MASKS) do
		helpers.it("device finder parsing, says why bitmap " .. index .. " cannot be grabbed", function()
			World.run("", function(Finder)
				helpers.assert_eq({ Finder.is_interceptable_event_mask(case[1]) }, { false, case[2] })
			end)
		end)
	end
end)

local UNPROVEN = { "/other/x/input/input1", "/devices/x/input/event1", "/devices//x/input/input1",
	"/devices/x\1/input/input1", "/devices/./input/input1", "/devices/../input/input1", "mutated" }

helpers.describe("device finder parsing: physical origin", function()
	for index, sysfs in ipairs(UNPROVEN) do
		helpers.it("device finder parsing, takes unproven sysfs path " .. index .. " for no hardware", function()
			World.run(block({ number = 1, sysfs = sysfs }), function(Finder)
				helpers.assert_eq(Finder.physical_sources({ event(1) })[1].physical, false)
				helpers.assert_eq((Finder.find_devices()), {})
			end)
		end)
	end

	helpers.it("device finder parsing, judges a node without sysfs by its name", function()
		World.run(block({ number = 1, sysfs = "" }), function(Finder)
			helpers.assert_eq((Finder.find_devices()), { event(1) })
		end)
	end)

	helpers.it("device finder parsing, answers an unlisted path with an empty record", function()
		World.run(block({ number = 1, handlers = "kbd" }), function(Finder)
			helpers.assert_eq(Finder.physical_sources({ event(8) }),
				{ { path = event(8), sysfs = "", name = "", physical = false } })
		end)
	end)
end)

helpers.describe("device finder parsing: the pointer pin", function()
	local function mice()
		return block({ number = 2, ev = "17", name = "Virtual Mouse", sysfs = "/devices/virtual/input/input2" })
			.. block({ number = 3, ev = "17", name = "Real Mouse" }) .. block({ number = 4, ev = "17", handlers = "mouse1" })
	end

	helpers.it("device finder parsing, watches a virtual pointer only when it is pinned", function()
		World.run(mice(), function(Finder)
			helpers.assert_eq(Finder.find_pointers(), { event(3) })
			local lines = Seams.logs(function() Finder.pin_pointer(event(2)) end)
			helpers.assert_eq(lines, { "info|Pinned pointer device: " .. event(2) .. "." })
			helpers.assert_eq(Finder.find_pointers(), { event(2), event(3) })
			helpers.assert_eq(Seams.logs(function() Finder.pin_pointer(nil) end), {})
			helpers.assert_eq(Finder.find_pointers(), { event(3) })
		end)
	end)

	for _, bad in ipairs({ 5, "/dev/input/mouse0", "mutated" }) do
		helpers.it("device finder parsing, blames the caller that pins " .. tostring(bad), function()
			World.run("", function(Finder)
				local ok, problem = pcall(function() Finder.pin_pointer(bad) end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(problem:find("test_device_finder_parsing%.lua:%d+: ") ~= nil, problem)
				helpers.assert_contains(problem, "a pinned pointer is an /dev/input/eventN path, got " .. tostring(bad))
			end)
		end)
	end
end)

return helpers
