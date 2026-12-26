--- tests/unit/hotstrings/engine/engine/test_device_finder_selection.lua

--- ==============================================================================
--- MODULE: Device Finder Selection
--- DESCRIPTION:
--- Which /dev/input/eventN the daemon grabs, driven from a fixture copy of
--- /proc/bus/input/devices.
---
--- WHY THIS IS THE ASSERTION:
--- The finder ranked devices by name, preferring anything containing "keyboard"
--- or "kbd". Our own injection device is called "Ergopti Virtual Keyboard", so it
--- did not merely fail to be excluded — it sat in the PREFERRED tier, above the
--- physical keyboard. Whenever it enumerated first the daemon grabbed its own
--- output: every injected character came back in as user input and was matched
--- again. Nothing could catch that, because the module read /proc directly and
--- exposed no seam, so there was no way to hand it a device list at all.
---
--- A remap daemon's output (kanata's) used to win outright. The tap-holds now run in this daemon on the physical keyboard, so
--- that output is one more uinput device and is excluded like any injector.
---
--- The fixtures are real /proc/bus/input/devices syntax, including the `S: Sysfs=`
--- line the parser used to discard. That line is the kernel's own answer to "is
--- this device real", and it is what makes the exclusion survive an injector this
--- code has never heard of.
--- ==============================================================================

local helpers = require("tests.helpers")


--- Builds one /proc/bus/input/devices block.
--- @param opts table {name, sysfs, ev, handlers}
--- @return string
local function block(opts)
	return table.concat({
		"I: Bus=0003 Vendor=046d Product=c52b Version=0111",
		'N: Name="' .. opts.name .. '"',
		"P: Phys=usb-0000:00:14.0-1/input0",
		"S: Sysfs=" .. opts.sysfs,
		"U: Uniq=",
		"H: Handlers=" .. opts.handlers,
		"B: EV=" .. opts.ev,
	}, "\n") .. "\n\n"
end

local PHYSICAL_KEYBOARD = block({
	name     = "Logitech USB Keyboard",
	sysfs    = "/devices/pci0000:00/0000:00:14.0/usb1/1-1/input/input3",
	ev       = "120013",
	handlers = "sysrq kbd event3 leds",
})

local LAPTOP_KEYBOARD = block({
	name     = "AT Translated Set 2 keyboard",
	sysfs    = "/devices/platform/i8042/serio0/input/input2",
	ev       = "120013",
	handlers = "sysrq kbd event2 leds",
})

local REMAP_OUTPUT = block({
	name     = "kanata",
	sysfs    = "/devices/virtual/input/input20",
	ev       = "120013",
	handlers = "sysrq kbd event20 leds",
})

local OUR_INJECTOR = block({
	name     = "Ergopti Virtual Keyboard",
	sysfs    = "/devices/virtual/input/input21",
	ev       = "100003",
	handlers = "sysrq kbd event21",
})

local THIRD_PARTY_INJECTOR = block({
	name     = "ydotoold virtual device",
	sysfs    = "/devices/virtual/input/input22",
	ev       = "100003",
	handlers = "sysrq kbd event22",
})

local POWER_BUTTON = block({
	name     = "Power Button",
	sysfs    = "/devices/LNXSYSTM:00/LNXPWRBN:00/input/input0",
	ev       = "3",
	handlers = "kbd event0",
})

-- EV=17 is EV_SYN|EV_KEY|EV_REL: a mouse really does report EV_KEY, for its
-- buttons. It is here as a device the ranking must not mistake for a keyboard,
-- not as one the capability filter rejects.
local MOUSE = block({
	name     = "Logitech USB Optical Mouse",
	sysfs    = "/devices/pci0000:00/0000:00:14.0/usb1/1-2/input/input5",
	ev       = "17",
	handlers = "mouse0 event5",
})

-- EV=21 is EV_SYN|EV_SW — a lid or headphone-jack switch. No EV_KEY at all, so
-- it is the shape the capability filter is for.
local LID_SWITCH = block({
	name     = "Lid Switch",
	sysfs    = "/devices/LNXSYSTM:00/PNP0C0D:00/input/input1",
	ev       = "21",
	handlers = "event1",
})

-- thinkpad_acpi and sparse-keymap register EV_KEY/EV_MSC and EV_SW on the
-- same ThinkPad Extra Buttons input_dev on Tablet ThinkPads (Linux v6.12).
local THINKPAD_BUTTONS = block({
	name     = "ThinkPad Extra Buttons",
	sysfs    = "/devices/platform/thinkpad_acpi/input/input7",
	ev       = "33",
	handlers = "event7",
})

--- Selects from a fixture, returning the path and the rule that chose it.
--- @param text string Fixture file content.
--- @return string|nil, string|nil
local function select_from(text)
	local finder = helpers.load_module("hotstrings.engine.device_finder")
	return finder.select(finder.parse_devices(text))
end





-- =================================================================
-- =================================================================
-- ======= 1/ The remap daemon's output wins outright ==============
-- =================================================================
-- =================================================================

helpers.describe("device_finder: a remap daemon's output is not read", function()

	helpers.it("takes the physical keyboard, not kanata's virtual output", function()
		local path, reason = select_from(PHYSICAL_KEYBOARD .. REMAP_OUTPUT)
		helpers.assert_eq(path, "/dev/input/event3",
			"the tap-holds run on the physical keyboard; the remap output is an injector")
		helpers.assert_eq(reason, "named_keyboard")
	end)

	helpers.it("finds no keyboard in a remap output alone", function()
		local path = select_from(REMAP_OUTPUT)
		helpers.assert_nil(path, "a virtual device is never the keyboard")
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 2/ Our own injections are never read back ===============
-- =================================================================
-- =================================================================

helpers.describe("device_finder: synthetic devices are excluded", function()

	helpers.it("keeps a physical keyboard whose name contains a synthetic-device word", function()
		local Finder = require("hotstrings.engine.device_finder")
		local descriptor = block({ name = "Acme Virtual Keyboard", sysfs = "/devices/pci0000:00/usb1/input/input31",
			ev = "120013", handlers = "sysrq kbd event31" })
		local devices = Finder.parse_devices(descriptor)
		local paths = Finder.select_keyboards(devices)
		helpers.assert_eq(paths, { "/dev/input/event31" }, "physical sysfs must take precedence over name heuristics")
		local origins = Finder.physical_sources(paths, devices)
		helpers.assert_true(origins[1].physical, "the same physical identity must be available to input admission")
	end)

	helpers.it("still excludes virtual sysfs and synthetic names without a kernel path", function()
		local Finder = require("hotstrings.engine.device_finder")
		local virtual = block({ name = "Generic Keyboard", sysfs = "/devices/virtual/input/input32",
			ev = "120013", handlers = "kbd event32" })
		local unknown = block({ name = "Ergopti Virtual Keyboard", sysfs = "",
			ev = "120013", handlers = "kbd event33" })
		local devices = Finder.parse_devices(virtual .. unknown)
		helpers.assert_eq(Finder.select_keyboards(devices), {})
		local origins = Finder.physical_sources({ "/dev/input/event32", "/dev/input/event33" }, devices)
		helpers.assert_eq(origins[1].physical, false)
		helpers.assert_eq(origins[2].physical, false)
	end)

	helpers.it("does not certify malformed sysfs text as physical origin", function()
		local Finder = require("hotstrings.engine.device_finder")
		local descriptor = block({ name = "Keyboard", sysfs = "not-a-kernel-path",
			ev = "120013", handlers = "kbd event34" })
		local devices = Finder.parse_devices(descriptor)
		local origins = Finder.physical_sources({ "/dev/input/event34" }, devices)
		helpers.assert_eq(origins[1].physical, false)
	end)

	helpers.it("does not trust malformed or virtual-root sysfs as a physical keyboard", function()
		local Finder = require("hotstrings.engine.device_finder")
		for _, sysfs in ipairs({ "/devices/virtual", "/devices/pci0000:00", "/devices/pci/input/input42/extra",
			"/devices/../virtual/input/input42",
			"/devices/pci//input/input42", "/devices/pci/./input/input42", "/devices/pci/input/input42/" }) do
			for _, name in ipairs({ "Virtual Keyboard", "Generic Keyboard" }) do
				local devices = Finder.parse_devices(block({ name = name, sysfs = sysfs,
					ev = "120013", handlers = "kbd event42" }))
				helpers.assert_eq(Finder.select_keyboards(devices), {}, sysfs .. ": " .. name)
				helpers.assert_eq(Finder.physical_sources({ "/dev/input/event42" }, devices)[1].physical, false, sysfs)
			end
		end
	end)

	helpers.it("never grabs our own uinput device, even though its name says keyboard", function()
		-- The regression. "Ergopti Virtual Keyboard" contains "keyboard", so the
		-- name heuristic put it in the preferred tier; listing it first is what a
		-- machine that started the daemon before plugging the keyboard in does.
		local path, reason = select_from(OUR_INJECTOR .. PHYSICAL_KEYBOARD)
		helpers.assert_eq(path, "/dev/input/event3",
			"grabbing our own injection device feeds every expansion back into the "
				.. "engine as user input")
		helpers.assert_eq(reason, "named_keyboard", "and the physical keyboard is what is left")
	end)

	helpers.it("never grabs a third-party injector", function()
		local path = select_from(THIRD_PARTY_INJECTOR .. PHYSICAL_KEYBOARD)
		helpers.assert_eq(path, "/dev/input/event3",
			"another daemon's uinput device is somebody else's synthetic stream")
	end)

	helpers.it("returns nothing rather than a synthetic device when that is all there is", function()
		local path, reason = select_from(OUR_INJECTOR .. THIRD_PARTY_INJECTOR)
		helpers.assert_eq(path, nil,
			"a daemon with no real input to read must say so; picking its own output "
				.. "produces an infinite expansion loop instead of a startup error")
		helpers.assert_eq(reason, nil, "and report no rule, since none fired")
	end)

	helpers.it("classifies by sysfs, so an injector with an innocent name is still excluded", function()
		local disguised = block({
			name     = "Generic Keyboard",
			sysfs    = "/devices/virtual/input/input30",
			ev       = "120013",
			handlers = "sysrq kbd event30",
		})
		local path = select_from(disguised .. PHYSICAL_KEYBOARD)
		helpers.assert_eq(path, "/dev/input/event3",
			"the name list only knows the injectors we know; /devices/virtual/ is the "
				.. "kernel's own answer and covers the ones we do not")
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 3/ Ranking among real devices ==========================
-- =================================================================
-- =================================================================

helpers.describe("device_finder: ranking when no remap daemon is running", function()
	helpers.it("keeps a complete final device block without a trailing newline (device-final-block)", function()
		local text = PHYSICAL_KEYBOARD:gsub("\n+$", "")
		local path = select_from(text)
		helpers.assert_eq(path, "/dev/input/event3", "the last complete device must not disappear")
	end)
	helpers.it("includes an unnamed alphanumeric keyboard alongside a named keyboard (keyboard-capability-selection)", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local unnamed = block({ name = "ZSA Moonlander Mark I", sysfs = "/devices/pci0000:00/usb1/input/input4",
			ev = "120013", handlers = "sysrq kbd event4 leds" })
		-- Q, A and Z are keyboard keys; the bitmap is the actual procfs KEY syntax.
		for _, bitmap in ipairs({ "100040010000", "7 100040010000" }) do
			local described = unnamed:gsub("\n\n$", "\nB: KEY=" .. bitmap .. "\n\n")
			local paths = finder.select_keyboards(finder.parse_devices(PHYSICAL_KEYBOARD .. described .. POWER_BUTTON))
			helpers.assert_eq(paths, { "/dev/input/event3", "/dev/input/event4" },
				"a second keyboard must not bypass capture merely because its product name omits keyboard")
		end
	end)

	helpers.it("does not join separate procfs key words into a keyboard (keyboard-capability-selection)", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local other = block({ name = "Auxiliary input", sysfs = "/devices/pci0000:00/usb1/input/input4",
			ev = "120013", handlers = "kbd event4" })
		-- On a 64-bit kernel the high word names key 76, not KEY_Z (44).
		other = other:gsub("\n\n$", "\nB: KEY=1000 40010000\n\n")
		local paths = finder.select_keyboards(finder.parse_devices(PHYSICAL_KEYBOARD .. other))
		helpers.assert_eq(paths, { "/dev/input/event3" }, "a high-word key cannot masquerade as KEY_Z")
	end)

	helpers.it("confirms ambiguous 32-bit key words through the native fd (keyboard-32-bit-probe)", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local unnamed = block({ name = "ZSA Moonlander Mark I", sysfs = "/devices/pci0000:00/usb1/input/input4",
			ev = "120013", handlers = "sysrq kbd event4 leds" })
		unnamed = unnamed:gsub("\n\n$", "\nB: KEY=1000 40010000\n\n")
		local original_open, original_ffi = io.open, package.loaded.ffi
		for _, mode in ipairs({ "keyboard", "other", "short", "exception", "close_failure" }) do
			local queries, closes = {}, 0
			io.open = function(path, ...)
				if path == "/proc/bus/input/devices" then
					return { read = function() return PHYSICAL_KEYBOARD .. unnamed end, close = function() return true end }
				end
				return original_open(path, ...)
			end
			package.loaded.ffi = { os = "Linux", cdef = function() end,
				new = function() return { [2] = 0, [3] = 0, [5] = 0 } end,
				C = { open = function(path, flags) queries.path, queries.flags = path, flags; return 7 end,
					ioctl = function(_, request, bits)
						queries.request = request
						if mode == "exception" then error("controlled ioctl failure") end
						bits[2], bits[3], bits[5] = 1, 64, mode == "other" and 0 or 16
						return mode == "short" and 5 or 6
					end,
					close = function() closes = closes + 1; return mode == "close_failure" and -1 or 0 end } }
			local called, paths = pcall(finder.find_devices)
			io.open, package.loaded.ffi = original_open, original_ffi
			helpers.assert_true(called)
			helpers.assert_eq(queries.path, "/dev/input/event4")
			helpers.assert_eq(queries.flags, 0x80800)
			helpers.assert_eq(queries.request, 0x80064521)
			helpers.assert_eq(closes, 1)
			helpers.assert_eq(paths, mode == "keyboard" and { "/dev/input/event3", "/dev/input/event4" }
				or { "/dev/input/event3" }, mode)
		end
	end)

	helpers.it("returns every physical keyboard when no consolidated remap output exists", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local paths, reason = finder.select_keyboards(
			finder.parse_devices(PHYSICAL_KEYBOARD .. LAPTOP_KEYBOARD .. MOUSE))
		helpers.assert_eq(paths, { "/dev/input/event2", "/dev/input/event3" },
			"a laptop keyboard and a USB keyboard are independent streams; selecting "
				.. "only one lets the other bypass hotstrings and metrics")
		helpers.assert_eq(reason, "named_keyboards")
	end)

	helpers.it("prefers a keyboard-named device over another EV_KEY device", function()
		local path, reason = select_from(POWER_BUTTON .. PHYSICAL_KEYBOARD)
		helpers.assert_eq(path, "/dev/input/event3",
			"the power button reports EV_KEY too; it is not what the user types on")
		helpers.assert_eq(reason, "named_keyboard", "and the rule that chose it is the name")
	end)

	helpers.it("falls back to any EV_KEY device when none is named like a keyboard", function()
		local path, reason = select_from(POWER_BUTTON)
		helpers.assert_eq(path, "/dev/input/event0",
			"a machine whose keyboard is not called one is still worth starting on")
		helpers.assert_eq(reason, "any_key_device", "reported as the fallback it is")
	end)

	helpers.it("ignores devices with no EV_KEY capability", function()
		local path = select_from(LID_SWITCH)
		helpers.assert_eq(path, nil,
			"a switch reports no keys, so there is no character stream to read from it")
	end)

	helpers.it("does not mistake a mouse for the keyboard when a keyboard is present", function()
		local path, reason = select_from(MOUSE .. PHYSICAL_KEYBOARD)
		helpers.assert_eq(path, "/dev/input/event3",
			"a mouse reports EV_KEY for its buttons and enumerates before the keyboard "
				.. "on plenty of machines; the name is what separates them")
		helpers.assert_eq(reason, "named_keyboard", "chosen by name, not by enumeration order")
	end)

	helpers.it("ignores an EV_KEY device with no eventN handler", function()
		local no_event = block({
			name     = "Phantom Keyboard",
			sysfs    = "/devices/pci0000:00/input/input9",
			ev       = "120013",
			handlers = "kbd leds",
		})
		local path = select_from(no_event)
		helpers.assert_eq(path, nil,
			"without an eventN node there is no character device to open")
	end)

end)





-- =================================================================
-- =================================================================
-- ======= 4/ The parser reads what the selection needs ===========
-- =================================================================
-- =================================================================

helpers.describe("device_finder: parse_devices keeps the fields the rules depend on", function()

	helpers.it("captures the sysfs line the old parser discarded", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local devices = finder.parse_devices(REMAP_OUTPUT)
		helpers.assert_eq(#devices, 1, "one block in, one descriptor out")
		helpers.assert_eq(devices[1].sysfs, "/devices/virtual/input/input20",
			"the exclusion is built on this field; dropping it was why the rule could "
				.. "not be written at all")
		helpers.assert_eq(devices[1].name, "kanata")
		helpers.assert_eq(devices[1].ev_mask, 0x120013, "EV= is hexadecimal")
	end)

	helpers.it("flushes the final block when the file does not end with a blank line", function()
		local truncated = PHYSICAL_KEYBOARD:gsub("\n\n$", "\n")
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		helpers.assert_eq(#finder.parse_devices(truncated), 1,
			"/proc does end each block with a blank line, but a reader that depends on "
				.. "it loses the last device on any kernel that stops doing so")
	end)

	helpers.it("returns an empty list for input that is not a string", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		helpers.assert_eq(#finder.parse_devices(nil), 0,
			"an unreadable /proc must produce no devices, not a crash on the input path")
	end)

end)




helpers.describe("device_finder: a path must be able to produce key events", function()

	helpers.it("accepts an evdev node whose EV mask carries EV_KEY", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local devices = finder.parse_devices(PHYSICAL_KEYBOARD)
		local ok = finder.is_key_device("/dev/input/event3", devices)
		helpers.assert_true(ok, "a real keyboard node must be accepted")
	end)

	helpers.it("refuses a node that reports no EV_KEY", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		-- EV=21 is EV_SYN|EV_SW: a lid switch. It is an evdev node, it is readable,
		-- and it can never emit a keystroke.
		local devices = finder.parse_devices(block({
			name     = "Lid Switch",
			sysfs    = "/devices/LNXSYSTM:00/PNP0C0D:00/input/input1",
			ev       = "21",
			handlers = "event1",
		}))
		local ok, why = finder.is_key_device("/dev/input/event1", devices)
		helpers.assert_true(not ok, "a switch is not a keyboard")
		helpers.assert_true(type(why) == "string" and why:find("EV_KEY", 1, true) ~= nil,
			"and the reason must name the missing capability, not just say no")
	end)

	helpers.it("refuses a path that is not an evdev node at all", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		-- The case a real Linux runner found: /dev/null is readable, so the only
		-- check that existed passed, the hook reported itself running, and the
		-- daemon waited forever for events that cannot arrive.
		local ok, why = finder.is_key_device("/dev/null", {})
		helpers.assert_true(not ok, "/dev/null must be refused")
		helpers.assert_true(type(why) == "string" and why:find("eventN", 1, true) ~= nil,
			"and the reason must say what kind of path was expected")
	end)

	helpers.it("refuses a different file with the basename of a listed event node", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local devices = finder.parse_devices(PHYSICAL_KEYBOARD)
		local ok, why = finder.is_key_device("/tmp/event3", devices)
		helpers.assert_true(not ok, "an unrelated readable file must not inherit a keyboard's capabilities")
		helpers.assert_true(type(why) == "string" and why:find("eventN", 1, true) ~= nil)
	end)

	helpers.it("refuses an eventN node the kernel does not list", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local ok, why = finder.is_key_device("/dev/input/event99", {})
		helpers.assert_true(not ok, "a node absent from /proc cannot be verified, so it is refused")
		helpers.assert_true(type(why) == "string" and why:find("not listed", 1, true) ~= nil,
			"and the reason must distinguish 'absent' from 'not a keyboard'")
	end)

	helpers.it("refuses nil and the empty string without crashing", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		helpers.assert_true(not (finder.is_key_device(nil, {})), "nil is not a device")
		helpers.assert_true(not (finder.is_key_device("", {})), "nor is the empty string")
	end)

end)

helpers.describe("device finder: acknowledged physical editor origins", function()
	helpers.it("(magic-editor-origin) keeps capability distinct from actual kernel hardware identity", function()
		local Finder = require("hotstrings.engine.device_finder")
		local devices = {
			{ name = "USB Keyboard", sysfs = "/devices/pci0000:00/usb1/input/input1", ev_mask = 2, handlers = { "event1" } },
			{ name = "Upstream remap", sysfs = "/devices/virtual/input/input2", ev_mask = 2, handlers = { "event2" } },
			{ name = "Unknown keyboard", sysfs = "", ev_mask = 2, handlers = { "event3" } },
		}
		helpers.assert_true(Finder.is_key_device("/dev/input/event2", devices), "explicit virtual devices retain existing input capability behavior")
		local origins = Finder.physical_sources({ "/dev/input/event1", "/dev/input/event2", "/dev/input/event3", "/dev/input/event4" }, devices)
		helpers.assert_true(origins[1].physical)
		helpers.assert_eq(origins[2].physical, false, "an upstream output does not prove its original physical key")
		helpers.assert_eq(origins[3].physical, false, "missing sysfs identity is not positive hardware evidence")
		helpers.assert_eq(origins[4].physical, false, "a retired device cannot qualify an old physical source")
	end)
end)

helpers.describe("device finder: switches cannot share a keyboard-only grab", function()
	helpers.it("keeps mixed ThinkPad keys available to explicit observe mode", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		helpers.assert_true(finder.is_key_device("/dev/input/event7", finder.parse_devices(THINKPAD_BUTTONS)))
	end)

	helpers.it("refuses mixed ThinkPad switches with a capability-specific intercept reason", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local ok, why = finder.is_interceptable_key_device("/dev/input/event7", finder.parse_devices(THINKPAD_BUTTONS))
		helpers.assert_eq(ok, false)
		helpers.assert_true(type(why) == "string" and why:find("EV_SW", 1, true) ~= nil)
	end)

	helpers.it("excludes mixed switches from the unnamed-keyboard fallback roster", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local paths = finder.select_keyboards(finder.parse_devices(THINKPAD_BUTTONS .. POWER_BUTTON))
		helpers.assert_eq(paths, { "/dev/input/event0" })
		helpers.assert_eq(finder.select_keyboards(finder.parse_devices(THINKPAD_BUTTONS)), {})
	end)

	helpers.it("excludes switch-bearing nodes even when their name says keyboard", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local named = THINKPAD_BUTTONS:gsub("ThinkPad Extra Buttons", "Tablet Keyboard")
		helpers.assert_eq(finder.select_keyboards(finder.parse_devices(named .. PHYSICAL_KEYBOARD)), { "/dev/input/event3" })
	end)

	helpers.it("preserves unnamed KEY/MSC/LED/REP macroboards beside mixed switches", function()
		local finder = helpers.load_module("hotstrings.engine.device_finder")
		local macro = block({ name = "Unlabelled foot switch", sysfs = "/devices/pci0000:00/usb1/input/input9",
			ev = "120013", handlers = "event9" })
		local devices = finder.parse_devices(macro .. THINKPAD_BUTTONS)
		helpers.assert_eq(finder.select_keyboards(devices), { "/dev/input/event9" })
		helpers.assert_true(finder.is_interceptable_key_device("/dev/input/event9", devices))
	end)
end)

helpers.describe("device_finder: shared descriptor mask policy", function()
	for _, mask in ipairs({ 0x2, 0x3, 0x120013, 0x80000002 }) do
		helpers.it("accepts a key-only event mask " .. mask, function()
			local finder = helpers.load_module("hotstrings.engine.device_finder")
			helpers.assert_true(finder.is_interceptable_event_mask(mask))
		end)
	end
	for _, mask in ipairs({ 0, 1, 7, 11, 0x33, -1, 0x100000002, 2.5, "2", false }) do
		helpers.it("refuses an unsupported or invalid event mask " .. tostring(mask), function()
			local finder = helpers.load_module("hotstrings.engine.device_finder")
			helpers.assert_eq(finder.is_interceptable_event_mask(mask), false)
		end)
	end
end)

for _, fault in ipairs({ "read_throw", "close_false", "close_throw" }) do
	helpers.it("keyboard finder refuses an incomplete device snapshot " .. fault, function()
		local Finder = require("hotstrings.engine.device_finder")
		local original, closes = io.open, 0
		io.open = function(path, mode)
			if path ~= "/proc/bus/input/devices" then return original(path, mode) end
			return { read = function()
				if fault == "read_throw" then error("injected read failure") end
				return PHYSICAL_KEYBOARD
			end, close = function()
				closes = closes + 1
				if fault == "close_throw" then error("injected close failure") end
				return fault ~= "close_false"
			end }
		end
		local called, keyboards, pointers = pcall(Finder.find_devices)
		io.open = original
		helpers.assert_true(called)
		helpers.assert_eq(keyboards, {}, "an unacknowledged snapshot must not select a keyboard")
		helpers.assert_eq(pointers, {})
		helpers.assert_eq(closes, 1)
	end)
end

helpers.describe("the keyboard a device belongs to (keyboards-apart-identity)", function()
	local finder = helpers.load_module("hotstrings.engine.device_finder")

	--- The id of one device of /proc/bus/input/devices.
	local function id_of(identity, name, portable)
		local dev = finder.parse_devices(identity .. '\nN: Name="' .. name .. '"\nB: EV=120013\n\n')[1]
		return require("platform.input.keyboard_identity").of(dev, portable)
	end

	helpers.it("is its model, whatever the port or the serial number", function()
		helpers.assert_eq(id_of("I: Bus=0003 Vendor=046d Product=c31c Version=0110", "Logitech USB Keyboard", false), "046d_c31c")
		helpers.assert_eq(id_of("I: Bus=0005 Vendor=046D Product=B35B Version=0011", "Keyboard over Bluetooth", true), "046d_b35b")
		helpers.assert_eq(id_of("I: Bus=0000 Vendor=0000 Product=0000 Version=0000", "Nameless", true), nil)
	end)

	helpers.it("is the built-in one on a laptop's own wiring, and not on a desktop's PS/2 socket", function()
		local ps2 = "I: Bus=0011 Vendor=0001 Product=0001 Version=ab41"
		helpers.assert_eq(id_of(ps2, "AT Translated Set 2 keyboard", true), "built_in")
		helpers.assert_eq(id_of(ps2, "AT Translated Set 2 keyboard", false), "0001_0001")
		helpers.assert_eq(id_of("I: Bus=0018 Vendor=04f3 Product=0001 Version=0100", "i2c keyboard", false), "built_in")
		helpers.assert_eq(id_of("I: Bus=0003 Vendor=05ac Product=0259 Version=0111", "Apple Inc. Apple Internal Keyboard / Trackpad", true), "built_in")
	end)

	helpers.it("comes with each source the daemon opens", function()
		local devices = finder.parse_devices(PHYSICAL_KEYBOARD)
		helpers.assert_eq(finder.physical_sources({ "/dev/input/event3" }, devices)[1].keyboard, "046d_c52b")
	end)
end)
