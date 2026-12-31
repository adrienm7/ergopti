--- tests/unit/gestures/engine/engine/test_touchpad_finder_devices.lua

--- ==============================================================================
--- MODULE: Touchpad Finder, Reading and Choosing Devices
--- DESCRIPTION:
--- Which entries of /proc/bus/input/devices are touchpads, how many fingers each
--- one counts when its printed words are wide, narrow or ambiguous, the order
--- several pads come out in, and the reason and log line given when there is
--- none or the table cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")

local Errors = require("diagnostics._generated.adapter_errors")

local LOG_MODULE = "core.logger.engine.shim"
local DEVICES_PATH = "/proc/bus/input/devices"

--- A finder whose log lines are recorded.
--- @return table finder, table lines
local function load_finder()
	local lines = {}
	local function record(level)
		return function(tag, format, ...)
			lines[#lines + 1] = level .. " " .. tostring(tag) .. " " .. string.format(format or "", ...)
		end
	end
	local finder = helpers.load_module_with_dependency("gestures.adapters.touchpad_finder", LOG_MODULE,
		{ info = record("info"), error = record("error"), warn = record("warn"), debug = record("debug") })
	return finder, lines
end

local Finder = load_finder()

-- A word of more than eight digits, which only a 64-bit kernel prints.
local WIDE_ABS = "661800011000003"

--- A KEY bitmap of a 64-bit kernel with the given finger-count codes set.
--- @param codes table
--- @return string
local function key_bitmap(codes)
	local word = 0
	for _, code in ipairs(codes) do word = word + 2 ^ (code - 320) end
	return string.format("%x 0 0 0 0 0", word)
end

--- A described device built from the given fields over a plain touchpad.
--- @param fields table
--- @param probe function|nil
--- @return table
local function described(fields, probe)
	local device = { name = "Pad", handlers = "mouse1 event7", abs = WIDE_ABS, prop = "1", key = "", ev = "b" }
	for name, value in pairs(fields) do device[name] = value end
	return Finder.describe(device, probe)
end

--- One /proc record of a five-finger touchpad.
--- @param name string
--- @param node string
--- @param codes table|nil
--- @return string
local function record(name, node, codes)
	return table.concat({
		"I: Bus=0018 Vendor=06cb Product=ce2d Version=0100",
		'N: Name="' .. name .. '"',
		"H: Handlers=mouse1 " .. node,
		"B: PROP=5",
		"B: KEY=" .. key_bitmap(codes or { 0x145 }),
		"B: ABS=" .. WIDE_ABS,
		"",
		"",
	}, "\n")
end




-- =================================================================
-- =================================================================
-- ======= 1/ Parsing ==============================================
-- =================================================================
-- =================================================================

helpers.describe("touchpad finder: the device table", function()
	helpers.it("reads every field of a record whose last line has no newline", function()
		local devices = Finder.parse_devices(table.concat({
			"I: Bus=0018", 'N: Name="Pad"', "H: Handlers=event7", "B: PROP=5", "B: EV=b",
			"B: KEY=e520 0", "B: REL=3", "B: ABS=8000 0",
		}, "\n"))
		helpers.assert_eq(devices, { { name = "Pad", handlers = "event7", ev = "b", key = "e520 0",
			abs = "8000 0", prop = "5" } })
	end)

	helpers.it("leaves what a record does not say empty", function()
		helpers.assert_eq(Finder.parse_devices("I: Bus=0018\n"),
			{ { name = "", handlers = "", ev = "", key = "", abs = "", prop = "" } })
	end)

	helpers.it("ignores lines before the first record", function()
		local devices = Finder.parse_devices('N: Name="Orphan"\nH: Handlers=event1\nI: Bus=0018\n')
		helpers.assert_eq(#devices, 1)
		helpers.assert_eq(devices[1].name, "")
	end)

	helpers.it("answers no device for no text", function()
		helpers.assert_eq(Finder.parse_devices(nil), {})
		helpers.assert_eq(Finder.parse_devices(false), {})
	end)

	helpers.it("answers false for a bit beyond the digits a word prints", function()
		helpers.assert_eq(Finder.bit_set("1", 8), false)
		helpers.assert_eq(Finder.bit_set("f", 4), false)
	end)

	helpers.it("lists the finger bits from one finger to five", function()
		local fingers = {}
		for index, entry in ipairs(Finder.FINGER_BITS) do fingers[index] = entry.fingers end
		helpers.assert_eq(fingers, { 1, 2, 3, 4, 5 })
		helpers.assert_eq(Finder.ABS_MT_SLOT, 0x2f)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ What a device is =====================================
-- =================================================================
-- =================================================================

helpers.describe("touchpad finder: what is refused", function()
	helpers.it("refuses an entry with no event node", function()
		local out = described({ handlers = "mouse0" })
		helpers.assert_eq(out.reason, Errors.TOUCHPAD_NO_EVENT_NODE)
		helpers.assert_nil(out.path)
		helpers.assert_eq(out.is_touchpad, false)
		local bare = Finder.describe({})
		helpers.assert_eq(bare.reason, Errors.TOUCHPAD_NO_EVENT_NODE)
		helpers.assert_eq(bare.name, "")
		helpers.assert_eq(bare.semi_mt, false)
		helpers.assert_eq(bare.max_fingers, 0)
	end)

	helpers.it("refuses a device without the multitouch slot axis", function()
		for _, abs in ipairs({ "1000000003", "0", "" }) do
			local out = described({ abs = abs })
			helpers.assert_eq(out.is_touchpad, false, abs)
			helpers.assert_eq(out.reason, Errors.TOUCHPAD_NO_MULTITOUCH_SLOT, abs)
		end
	end)

	helpers.it("takes a pointer or a clickpad and nothing else", function()
		for _, prop in ipairs({ "1", "4" }) do
			helpers.assert_eq(described({ prop = prop }).is_touchpad, true, prop)
		end
		for _, prop in ipairs({ "0", "2", "8", "" }) do
			local out = described({ prop = prop })
			helpers.assert_eq(out.is_touchpad, false, prop)
			helpers.assert_eq(out.reason, Errors.TOUCHPAD_NOT_POINTING_DEVICE, prop)
		end
		local silent = Finder.describe({ handlers = "event7", abs = WIDE_ABS })
		helpers.assert_eq(silent.reason, Errors.TOUCHPAD_NOT_POINTING_DEVICE)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 3/ How many fingers, by word width ======================
-- =================================================================
-- =================================================================

--- A probe counting its calls.
--- @param answer any Returned by each call.
--- @return function probe, table calls
local function probe_of(answer)
	local calls = {}
	return function(path)
		calls[#calls + 1] = path
		return answer
	end, calls
end

-- The bitmaps of a touchpad on a kernel whose word width the text cannot prove.
local NARROW_ABS, NARROW_KEY = "8000 0", "1e520 0 0 0 0 0 0 0 0 0 0"

helpers.describe("touchpad finder: the finger count", function()
	helpers.it("counts each finger bit of a wide bitmap, without asking the device", function()
		for fingers, code in ipairs({ 0x145, 0x14d, 0x14e, 0x14f, 0x148 }) do
			local probe, calls = probe_of({ slot = true, max_fingers = 1 })
			helpers.assert_eq(described({ key = key_bitmap({ code }) }, probe).max_fingers, fingers)
			helpers.assert_eq(#calls, 0)
		end
		helpers.assert_eq(described({ key = key_bitmap({ 0x145, 0x14e }) }).max_fingers, 3)
		helpers.assert_eq(described({ key = "0 0 0 0 0 0" }).max_fingers, 0)
	end)

	helpers.it("treats a word of nine digits, in any bitmap, as proof of 64 bits", function()
		for _, field in ipairs({ "ev", "key", "prop" }) do
			local probe, calls = probe_of({ slot = true, max_fingers = 3 })
			local out = described({ abs = NARROW_ABS, [field] = "100000001" }, probe)
			helpers.assert_eq(out.reason, Errors.TOUCHPAD_NO_MULTITOUCH_SLOT, field)
			helpers.assert_eq(#calls, 0, field)
		end
		local probe, calls = probe_of({ slot = true, max_fingers = 3 })
		helpers.assert_eq(described({ abs = NARROW_ABS, ev = "10000001" }, probe).is_touchpad, true)
		helpers.assert_eq(#calls, 1, "eight digits prove nothing")
	end)

	helpers.it("asks the device once when the text is ambiguous, and believes it", function()
		local probe, calls = probe_of({ slot = true, max_fingers = 2 })
		local out = described({ abs = NARROW_ABS, key = NARROW_KEY }, probe)
		helpers.assert_eq(out.is_touchpad, true)
		helpers.assert_eq(out.max_fingers, 2)
		helpers.assert_eq(calls, { "/dev/input/event7" })
	end)

	helpers.it("asks when only the 32-bit reading finds the five-finger bit", function()
		local probe = probe_of({ slot = true, max_fingers = 5 })
		local out = described({ abs = NARROW_ABS, key = "100 0 0 0 0 0 0 0 0 0 0" }, probe)
		helpers.assert_eq(out.max_fingers, 5)
	end)

	helpers.it("does not let the device overrule a count both widths read alike", function()
		local probe = probe_of({ slot = true, max_fingers = 3 })
		local out = described({ abs = NARROW_ABS, key = "0" }, probe)
		helpers.assert_eq(out.is_touchpad, true)
		helpers.assert_eq(out.max_fingers, 0)
	end)

	helpers.it("leaves the count unknown for an answer that is no finger count", function()
		for _, maximum in ipairs({ -1, 6, 2.5, "3", false }) do
			local probe = probe_of({ slot = true, max_fingers = maximum or nil })
			local out = described({ abs = NARROW_ABS, key = NARROW_KEY }, probe)
			helpers.assert_eq(out.max_fingers, 0, tostring(maximum))
		end
		local probe = probe_of({ slot = true, max_fingers = 5 })
		helpers.assert_eq(described({ abs = NARROW_ABS, key = NARROW_KEY }, probe).max_fingers, 5)
	end)

	helpers.it("refuses an ambiguous device whose probe gives no capabilities", function()
		for _, answer in ipairs({ 5, true, "yes", {} }) do
			local probe = probe_of(answer)
			local out = described({ abs = NARROW_ABS }, probe)
			helpers.assert_eq(out.reason, Errors.TOUCHPAD_NO_MULTITOUCH_SLOT, tostring(answer))
		end
		local out = described({ abs = NARROW_ABS }, function() error("probe failed") end)
		helpers.assert_eq(out.reason, Errors.TOUCHPAD_NO_MULTITOUCH_SLOT)
		helpers.assert_eq(described({ abs = NARROW_ABS }).reason, Errors.TOUCHPAD_NO_MULTITOUCH_SLOT)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 4/ Choosing among several ===============================
-- =================================================================
-- =================================================================

--- The "name@path" of every listed touchpad, in order.
--- @param text string
--- @return table
local function order(text)
	local out = {}
	for _, one in ipairs(Finder.list(text)) do out[#out + 1] = one.name .. "@" .. one.path:match("event%d+") end
	return out
end

helpers.describe("touchpad finder: several touchpads", function()
	helpers.it("puts the pad that counts more fingers first, whatever its path", function()
		local small = record("Small", "event1", { 0x14e })
		local large = record("Large", "event9", { 0x148 })
		helpers.assert_eq(order(small .. large), { "Large@event9", "Small@event1" })
		helpers.assert_eq(order(large .. small), { "Large@event9", "Small@event1" })
	end)

	helpers.it("orders equal pads by path, then by name", function()
		local a, b, c = record("B", "event2"), record("A", "event3"), record("C", "event2")
		for _, text in ipairs({ a .. b .. c, b .. c .. a, c .. b .. a, c .. a .. b }) do
			helpers.assert_eq(order(text), { "B@event2", "C@event2", "A@event3" })
		end
	end)

	helpers.it("chooses the first and says which, semi-MT or not", function()
		local finder, lines = load_finder()
		local chosen, reason = finder.find(record("Pad", "event7", { 0x14e }))
		helpers.assert_eq(chosen.name, "Pad")
		helpers.assert_nil(reason)
		helpers.assert_eq(lines, { "info gestures.touchpad_finder Touchpad selected: /dev/input/event7 (Pad), "
			.. "up to 3 finger(s)." })
		finder.find((record("Box", "event8", { 0x14d }):gsub("PROP=5", "PROP=d")))
		helpers.assert_eq(lines[2], "info gestures.touchpad_finder Touchpad selected: /dev/input/event8 (Box), "
			.. "up to 2 finger(s), semi-MT.")
	end)

	helpers.it("gives its reason when there is no touchpad", function()
		local finder, lines = load_finder()
		local chosen, reason = finder.find("")
		helpers.assert_nil(chosen)
		helpers.assert_eq(reason, "no device reports multitouch slots")
		helpers.assert_eq(lines, {})
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 5/ The table that cannot be read ========================
-- =================================================================
-- =================================================================

--- Lists the touchpads with the kernel's device table replaced.
--- @param handle table|nil What opening the table answers.
--- @return table devices, table lines
local function list_with(handle)
	local finder, lines = load_finder()
	local original = io.open
	io.open = function(path, mode)
		if path ~= DEVICES_PATH then return original(path, mode) end
		helpers.assert_eq(mode, "r")
		return handle
	end
	local ok, devices = pcall(finder.list)
	io.open = original
	if not ok then error(devices, 0) end
	return devices, lines
end

helpers.describe("touchpad finder: the kernel's device table", function()
	helpers.it("reads the whole table", function()
		local devices, lines = list_with({
			read = function(_, format)
				helpers.assert_eq(format, "*a")
				return record("Pad", "event7")
			end,
			close = function() return true end,
		})
		helpers.assert_eq(#devices, 1)
		helpers.assert_eq(lines, {})
	end)

	helpers.it("says the table cannot be opened", function()
		local devices, lines = list_with(nil)
		helpers.assert_eq(devices, {})
		helpers.assert_eq(lines, { "error gestures.touchpad_finder Cannot read " .. DEVICES_PATH
			.. " — no touchpad can be found." })
	end)

	helpers.it("says the table could not be read to the end", function()
		local devices, lines = list_with({
			read = function() return nil end,
			close = function() return true end,
		})
		helpers.assert_eq(devices, {})
		helpers.assert_eq(lines, { "error gestures.touchpad_finder Cannot complete reading " .. DEVICES_PATH
			.. " — no touchpad can be found." })
	end)
end)

return true
