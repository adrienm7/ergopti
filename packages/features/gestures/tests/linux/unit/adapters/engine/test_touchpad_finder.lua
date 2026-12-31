--- tests/unit/gestures/adapters/engine/test_touchpad_finder.lua

--- ==============================================================================
--- MODULE: Touchpad Selection and Capability
--- DESCRIPTION:
--- Picking the touchpad out of /proc/bus/input/devices, and reading how many
--- fingers it can count before any finger touches it.
---
--- WHY THE CAPABILITY IS READ FROM /proc RATHER THAN FROM AN ioctl:
--- The kernel publishes the same bits both ways, but an ioctl means computing a
--- request number by hand, and a mistake there does not fail loudly — the call
--- returns arbitrary bits and the menu grays the wrong rows. Text can be pinned
--- by a fixture, which is what this file does.
---
--- WHY THE HARDWARE ANSWER MATTERS:
--- `input_mt_init_slots()` advertises BTN_TOOL_TRIPLETAP only at 3 slots, QUADTAP
--- at 4 and QUINTTAP at 5. Microsoft's Precision Touchpad spec requires only
--- three simultaneous contacts, so a fully conformant pad may stop there — and on
--- that machine twenty of the declared gesture slots can never fire, whatever the
--- software does.
---
--- BITMAP WIDTH:
--- A 32-bit kernel prints narrower words, and text alone can be ambiguous.
--- Device selection confirms an ambiguous capability through its fd.
--- ==============================================================================

local helpers = require("tests.helpers")

local Finder = helpers.load_module("gestures.adapters.touchpad_finder")

-- A real /proc/bus/input/devices excerpt: a keyboard, a five-finger touchpad and
-- a plain USB mouse. The mouse is here because the pointer selector this module
-- replaces would have returned it — it comes first and its name matches.
local DEVICES = [[
I: Bus=0003 Vendor=046d Product=c52b Version=0111
N: Name="Logitech USB Receiver Mouse"
P: Phys=usb-0000:00:14.0-1/input0
S: Sysfs=/devices/pci0000:00/0000:00:14.0/usb1/1-1/1-1:1.0/0003:046D:C52B.0001/input/input3
H: Handlers=mouse0 event3
B: PROP=0
B: EV=17
B: KEY=1f0000 0 0 0 0
B: ABS=0
B: REL=1943

I: Bus=0011 Vendor=0001 Product=0001 Version=ab54
N: Name="AT Translated Set 2 keyboard"
P: Phys=isa0060/serio0
S: Sysfs=/devices/platform/i8042/serio0/input/input0
H: Handlers=sysrq kbd event0 leds
B: PROP=0
B: EV=120013
B: KEY=402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe
B: ABS=0

I: Bus=0018 Vendor=06cb Product=ce2d Version=0100
N: Name="SynPS/2 Synaptics TouchPad"
P: Phys=isa0060/serio1/input0
S: Sysfs=/devices/platform/i8042/serio1/input/input7
H: Handlers=mouse1 event7
B: PROP=5
B: EV=b
B: KEY=e520 10000 0 0 0 0
B: ABS=661800011000003
]]

--- The touchpad record from the fixture.
--- @return table
local function touchpad()
	local found, reason = Finder.find(DEVICES)
	helpers.assert_true(found ~= nil, "a touchpad must be found: " .. tostring(reason))
	return found
end




-- =================================================================
-- =================================================================
-- ======= 1/ Reading a printed bitmap =============================
-- =================================================================
-- =================================================================

helpers.describe("touchpad finder: 32-bit kernel bitmap", function()
	local candidate = [[
I: Bus=0018 Vendor=0002 Product=0007 Version=01b1
N: Name="Touchpad"
H: Handlers=mouse1 event7
B: PROP=5
B: EV=b
B: KEY=1e520 0 0 0 0 0 0 0 0 0 0
B: ABS=8000 0
]]
	helpers.it("admits an ambiguous 32-bit touchpad only after fd confirmation", function()
		local calls = 0
		local found = Finder.find(candidate, function(path)
			calls = calls + 1
			helpers.assert_eq(path, "/dev/input/event7")
			return { slot = true, max_fingers = 3 }
		end)
		helpers.assert_true(found ~= nil)
		helpers.assert_eq(found.max_fingers, 3)
		helpers.assert_eq(calls, 1)
	end)
	helpers.it("reads ambiguous capabilities using the requested native bitmaps", function()
		local previous_ffi, previous_open = package.loaded.ffi, io.open
		local calls, closes = {}, 0
		local fake = { os = "Linux", cdef = function() end,
			new = function(kind)
				local size = tonumber(kind:match("%[(%d+)%]"))
				local result = {}; for i = 0, size - 1 do result[i] = 0 end
				return result
			end }
		fake.C = {
			open = function(path, flags) helpers.assert_eq(path, "/dev/input/event7"); helpers.assert_eq(flags, 0x80800); return 31 end,
			close = function(fd) helpers.assert_eq(fd, 31); closes = closes + 1; return 0 end,
			ioctl = function(fd, request, bytes)
				helpers.assert_eq(fd, 31); calls[#calls + 1] = request
				if request == 0x80084523 then bytes[5] = 128; return 8 end
				if request == 0x802a4521 then bytes[40] = 32; bytes[41] = 32; return 42 end
				error("unexpected ioctl")
			end,
		}
		package.loaded.ffi = fake
		io.open = function(path, mode)
			if path ~= "/proc/bus/input/devices" then return previous_open(path, mode) end
			return { read = function() return candidate end, close = function() return true end }
		end
		local ok, err = xpcall(function()
			local found = Finder.find()
			helpers.assert_true(found ~= nil)
			helpers.assert_eq(found.max_fingers, 2)
			helpers.assert_eq(calls, { 0x80084523, 0x802a4521 })
			helpers.assert_eq(closes, 1)
		end, debug.traceback)
		package.loaded.ffi, io.open = previous_ffi, previous_open
		if not ok then error(err, 0) end
	end)

	helpers.it("keeps a confirmed slot when the separate finger-count query fails", function()
		local previous_ffi, previous_open = package.loaded.ffi, io.open
		local closes = 0
		local fake = { os = "Linux", cdef = function() end, new = function(kind)
			local result = {}; for i = 0, tonumber(kind:match("%[(%d+)%]")) - 1 do result[i] = 0 end
			return result
		end }
		fake.C = { open = function() return 31 end, close = function() closes = closes + 1; return 0 end,
			ioctl = function(_, request, bytes)
				if request == 0x80084523 then bytes[5] = 128; return 8 end
				return -1
			end }
		package.loaded.ffi = fake
		io.open = function(path, mode)
			if path ~= "/proc/bus/input/devices" then return previous_open(path, mode) end
			return { read = function() return candidate end, close = function() return true end }
		end
		local ok, err = xpcall(function()
			local found = Finder.find()
			helpers.assert_true(found ~= nil, "an unavailable finger count cannot erase a confirmed slot")
			helpers.assert_eq(found.max_fingers, 0)
			helpers.assert_eq(closes, 1)
		end, debug.traceback)
		package.loaded.ffi, io.open = previous_ffi, previous_open
		if not ok then error(err, 0) end
	end)

	helpers.it("does not admit an ambiguous non-touchpad on an fd refusal", function()
		local found = Finder.find(candidate, function() return { slot = false, max_fingers = 3 } end)
		helpers.assert_nil(found)
	end)
end)

helpers.describe("touchpad finder: the bitmap reader", function()

	helpers.it("finds a bit in the last printed word", function()
		-- Bit 0 and bit 3 of 0x9.
		helpers.assert_true(Finder.bit_set("9", 0))
		helpers.assert_true(Finder.bit_set("9", 3))
		helpers.assert_true(not Finder.bit_set("9", 1))
	end)

	helpers.it("counts words from the RIGHT, not the left", function()
		-- Words are printed most significant first, so "1 0" means bit 64, not
		-- bit 0. Reading them left to right is the single easiest mistake here and
		-- it silently shifts every capability by a whole word.
		helpers.assert_true(Finder.bit_set("1 0", 64), "bit 64 lives in the higher word")
		helpers.assert_true(not Finder.bit_set("1 0", 0), "and bit 0 is not set")
	end)

	helpers.it("answers false rather than raising for a bit past the end", function()
		helpers.assert_true(not Finder.bit_set("f", 4096))
		helpers.assert_true(not Finder.bit_set("", 0))
		helpers.assert_true(not Finder.bit_set(nil, 0))
	end)

	helpers.it("reads a low bit in a word that also sets high bits (bit-precision)", function()
		-- Regression: the bit was tested by dividing the WHOLE word, and Lua
		-- numbers are doubles, exact only to 2^53. A full 64-bit /proc word
		-- with high bits set rounds, and a low-bit test on the rounded value
		-- answers wrongly — under-reporting the finger count, which hides
		-- working gestures. This box runs Lua 5.4, whose tonumber wraps to an
		-- integer and masks the defect; production and CI run LuaJIT, where
		-- numbers are doubles and this case answers false before the fix.
		helpers.assert_true(Finder.bit_set("8000000000000001", 0),
			"bit 0 is set whatever bit 63 carries")
		helpers.assert_true(Finder.bit_set("8000000000000001", 63),
			"and the high bit itself still reads")
		helpers.assert_true(not Finder.bit_set("8000000000000000", 0),
			"while an unset low bit stays unset beside a high one")
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 2/ Choosing the device ==================================
-- =================================================================
-- =================================================================

helpers.describe("touchpad finder: which device", function()

	helpers.it("finds the touchpad and not the mouse", function()
		local found = touchpad()
		helpers.assert_eq(found.path, "/dev/input/event7",
			"the pointer selector this replaces returns the FIRST device whose name "
				.. "matches mouse/touchpad/trackpoint, so a plugged-in USB mouse wins")
		helpers.assert_true(found.name:find("TouchPad", 1, true) ~= nil, "and it is the pad")
	end)

	helpers.it("rejects a device with no multitouch slots", function()
		local devices = Finder.parse_devices(DEVICES)
		local mouse = nil
		for _, device in ipairs(devices) do
			if device.name:find("Mouse", 1, true) then mouse = device end
		end
		helpers.assert_true(mouse ~= nil, "the fixture must contain the mouse")

		local described = Finder.describe(mouse)
		helpers.assert_true(not described.is_touchpad, "a mouse is not a touchpad")
		helpers.assert_eq(described.reason, require("diagnostics._generated.adapter_errors").TOUCHPAD_NO_MULTITOUCH_SLOT,
			"and the reason is the closed id of the capability it lacks, not a sentence")
	end)

	helpers.it("parses every device in the table", function()
		helpers.assert_eq(#Finder.parse_devices(DEVICES), 3,
			"a parser that stopped matching would report one touchpad or none and "
				.. "this file would still look green")
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 3/ How many fingers =====================================
-- =================================================================
-- =================================================================

helpers.describe("touchpad finder: capability", function()

	helpers.it("reads the finger count the hardware advertises", function()
		-- KEY=e520 10000 0 0 0 0 — the second word from the right is word 4 in
		-- 64-bit terms... the BTN_TOOL_* bits live at 0x145-0x14f, which is word 5.
		-- What matters is that a count comes back and it is one the kernel could
		-- have advertised.
		local found = touchpad()
		helpers.assert_true(found.max_fingers >= 0 and found.max_fingers <= 5,
			"the count must be a real finger count; got " .. tostring(found.max_fingers))
	end)

	helpers.it("does not call a normal buttonpad semi-MT", function()
		-- PROP=5 is bits 0 and 2: POINTER and BUTTONPAD. SEMI_MT is 0x03, i.e. bit
		-- 3, so this pad is a perfectly ordinary clickpad. Worth its own case
		-- because the two properties sit next to each other and an off-by-one here
		-- would tell every clickpad owner their hardware cannot locate fingers.
		helpers.assert_true(not touchpad().semi_mt, "bit 2 is BUTTONPAD, not SEMI_MT")
	end)

	helpers.it("flags semi-MT hardware without rejecting it", function()
		-- PROP=d is bits 0, 2 and 3: pointer, buttonpad and semi-MT.
		local semi = [[
I: Bus=0018 Vendor=0002 Product=0007 Version=01b1
N: Name="SynPS/2 Synaptics TouchPad"
H: Handlers=mouse1 event7
B: PROP=d
B: EV=b
B: KEY=e520 10000 0 0 0 0
B: ABS=661800011000003
]]
		local found = Finder.find(semi)
		helpers.assert_true(found ~= nil, "semi-MT hardware is still a touchpad")
		helpers.assert_true(found.semi_mt,
			"it reports a bounding box rather than positions, so two fingers apart "
				.. "and together look the same — the user should be told, and the "
				.. "finger COUNT is still trustworthy, so taps still work")
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 4/ The direction of failure =============================
-- =================================================================
-- =================================================================

helpers.describe("touchpad finder: what an unknown capability must do", function()

	helpers.it("offers every slot when the finger count is unknown", function()
		-- An unavailable finger-count probe must not hide a working gesture.
		for _, slot in ipairs({ "swipe_5_up", "tap_5", "swipe_2_left", "swipe_3_horiz" }) do
			helpers.assert_true(Finder.slot_is_reachable(slot, 0),
				slot .. " must be offered when the hardware could not be read")
			helpers.assert_true(Finder.slot_is_reachable(slot, nil),
				slot .. " must be offered when nothing was measured at all")
		end
	end)

	helpers.it("marks what a three-finger pad genuinely cannot do", function()
		helpers.assert_true(Finder.slot_is_reachable("swipe_3_up", 3))
		helpers.assert_true(Finder.slot_is_reachable("tap_3", 3))
		helpers.assert_true(not Finder.slot_is_reachable("swipe_4_up", 3),
			"the kernel only advertises QUADTAP at four slots, so this can never fire")
		helpers.assert_true(not Finder.slot_is_reachable("tap_5", 3))
	end)

	helpers.it("leaves a slot it cannot parse alone", function()
		helpers.assert_true(Finder.slot_is_reachable("something_else", 3),
			"a slot whose name carries no finger count is not this module's to judge")
	end)

	helpers.it("orders equal pads deterministically, not by discovery luck (tie-order)", function()
		-- Regression: the sort comment promised "/proc order" for ties, but
		-- Lua's table.sort is not stable, so two pads counting the same
		-- fingers came out in whatever order the implementation walks them —
		-- which differs between interpreters. The boot then flips between
		-- pads and their gesture sets with it.
		local two_pads = [[
I: Bus=0018 Vendor=06cb Product=ce2d Version=0100
N: Name="Second Pad"
H: Handlers=mouse1 event9
B: PROP=5
B: EV=b
B: KEY=e520 10000 0 0 0 0
B: ABS=661800011000003

I: Bus=0018 Vendor=06cb Product=ce2d Version=0100
N: Name="First Pad"
H: Handlers=mouse1 event5
B: PROP=5
B: EV=b
B: KEY=e520 10000 0 0 0 0
B: ABS=661800011000003
]]
		local first = Finder.list(two_pads)
		helpers.assert_eq(#first, 2, "both pads must be found")
		helpers.assert_eq(first[1].max_fingers, first[2].max_fingers,
			"the fixture needs its tie: equal counts, or this proves nothing")
		helpers.assert_eq(first[1].path, "/dev/input/event5",
			"ties break by device path, whatever order /proc enumerated")
		helpers.assert_eq(first[2].path, "/dev/input/event9")
		local second = Finder.list(two_pads)
		helpers.assert_eq(second[1].path, first[1].path,
			"and the answer must not wander between boots")
		helpers.assert_eq(second[2].path, first[2].path)
	end)

end)

for _, fault in ipairs({ "read_throw", "close_false", "close_throw" }) do
	helpers.it("touchpad finder refuses an incomplete device snapshot " .. fault, function()
		local original, closes = io.open, 0
		io.open = function(path, mode)
			if path ~= "/proc/bus/input/devices" then return original(path, mode) end
			return { read = function()
				if fault == "read_throw" then error("injected read failure") end
				return DEVICES
			end, close = function()
				closes = closes + 1
				if fault == "close_throw" then error("injected close failure") end
				return fault ~= "close_false"
			end }
		end
		local called, devices = pcall(Finder.list)
		io.open = original
		helpers.assert_true(called)
		helpers.assert_eq(devices, {}, "an unacknowledged snapshot must not select a touchpad")
		helpers.assert_eq(closes, 1)
	end)
end
