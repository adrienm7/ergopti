--- tests/unit/platform/input/evdev_reader/test_held_when_grabbed.lua

--- ==============================================================================
--- MODULE: evdev Reader, keys held when the keyboard is taken
--- DESCRIPTION:
--- The desktop saw these keys go down on the real keyboard. Once the keyboard is
--- grabbed their release reaches the daemon alone, so the desktop would keep them
--- down, and repeat them, for ever: they go up for it before the grab.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local KEYBOARD = "/dev/input/event3"
local ENTER, LEFT_SHIFT = 28, 42

--- Runs a case over one keyboard, opened, with some keys held.
--- @param held table Held key codes.
--- @param body function Called with (reader, kernel, device).
local function with_held(held, body)
	local device = { keys = held }
	Kernel.with_reader({ [KEYBOARD] = device }, function(reader, kernel)
		helpers.assert_eq(reader.open(KEYBOARD), true)
		Kernel.take_levels(kernel)
		body(reader, kernel, device)
	end)
end

--- How many calls of one symbol the reader made.
local function count_calls(kernel, name)
	local count = 0
	for _, call in ipairs(kernel.calls) do
		if call.name == name then count = count + 1 end
	end
	return count
end

--- How many descriptors are open.
local function count_files(kernel)
	local count = 0
	for _ in pairs(kernel.files) do count = count + 1 end
	return count
end

helpers.describe("evdev_reader: keys held when the keyboard is grabbed", function()

	helpers.it("the desktop sees them go up before the keyboard is taken", function()
		with_held({ LEFT_SHIFT, ENTER }, function(reader, kernel, device)
			helpers.assert_eq(reader.grab(), true)
			helpers.assert_eq(device.desktop, { ENTER, LEFT_SHIFT }, "each held key is released once for the desktop")
			helpers.assert_eq(reader.is_grabbed(), true)
			helpers.assert_eq(count_files(kernel), 1, "the descriptor that wrote is closed, the reader's stays")
		end)
	end)

	helpers.it("does so each time it takes the keyboard back, as after a dialog", function()
		with_held({}, function(reader, _, device)
			helpers.assert_eq(reader.grab(), true)
			helpers.assert_eq(reader.ungrab(), true)
			device.keys = { ENTER }
			helpers.assert_eq(reader.grab(), true)
			helpers.assert_eq(device.desktop, { ENTER }, "the Enter that closed the dialog does not stay down")
		end)
	end)

	helpers.it("writes nothing when no key is held, or when it already holds the keyboard", function()
		with_held({}, function(reader, kernel, device)
			helpers.assert_eq(reader.grab(), true)
			device.keys = { ENTER }
			helpers.assert_eq(reader.grab(), true)
			helpers.assert_eq(count_calls(kernel, "write"), 0)
			helpers.assert_eq(count_calls(kernel, "open"), 1)
		end)
	end)

	helpers.it("still takes the keyboard, and says so, when the release is refused", function()
		for _, refused in ipairs({ "open", "write" }) do
			with_held({ ENTER }, function(reader, kernel, device)
				kernel.faults[refused] = function() return -1, Kernel.ERRNO.EINVAL end
				helpers.assert_eq(reader.grab(), true, "a key left down is better than no driver")
				helpers.assert_nil(device.desktop and device.desktop[1])
				helpers.assert_eq(Kernel.take_levels(kernel), { "warn", "success" }, refused)
				helpers.assert_eq(count_files(kernel), 1, "no descriptor is left open")
			end)
		end
	end)

	helpers.it("still takes the keyboard when its held keys cannot be read", function()
		with_held({ ENTER }, function(reader, kernel)
			kernel.faults.ioctl = function(_, request)
				if request % 0x100 == 0x18 then return -1, Kernel.ERRNO.EINVAL end
			end
			helpers.assert_eq(reader.grab(), true)
			helpers.assert_eq(Kernel.take_levels(kernel), { "warn", "success" })
			helpers.assert_eq(count_calls(kernel, "write"), 0)
		end)
	end)
end)
