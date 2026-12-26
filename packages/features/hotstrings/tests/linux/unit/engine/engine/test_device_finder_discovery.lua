--- tests/unit/hotstrings/engine/engine/test_device_finder_discovery.lua

--- ==============================================================================
--- MODULE: Device Finder Discovery — Unit Tests (Linux)
--- DESCRIPTION:
--- What a discovery pass answers and logs: an unreadable kernel list, the
--- keyboards and pointers chosen, the keyboards offered to set apart and the
--- confirmation of an ambiguous keyboard against its node.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.device_finder_world")

local block, event = World.block, World.event
local PROC = "/proc/bus/input/devices"

local function handle(read, close)
	return { read = read or function() return "" end, close = close or function() return true end }
end

local BROKEN_HANDLES = {
	["the read raises"] = handle(function() error("io", 0) end),
	["the read answers nothing"] = handle(function() return nil end),
	["the close raises"] = handle(function() return block({ number = 1 }) end, function() error("io", 0) end),
	["the close is refused"] = handle(function() return block({ number = 1 }) end, function() return nil end),
}

helpers.describe("device finder discovery: an unreadable list", function()
	helpers.it("device finder discovery, says it cannot open the list and lists nothing", function()
		World.run(false, function(Finder)
			local answer
			local lines = Seams.logs(function() answer = { Finder.is_key_device(event(1)) } end)
			helpers.assert_eq(answer, { false, event(1) .. " is not listed in " .. PROC })
			helpers.assert_eq(lines, { "trace|Parsing '" .. PROC .. "'…",
				"warn|read_proc_devices(): cannot open '" .. PROC .. "' — permission denied." })
		end)
	end)

	for name, broken in pairs(BROKEN_HANDLES) do
		helpers.it("device finder discovery, discards the list when " .. name, function()
			World.run(broken, function(Finder)
				local paths
				local lines = Seams.logs(function() paths = Finder.find_pointers() end)
				helpers.assert_eq(paths, {})
				helpers.assert_eq(Seams.level(lines, "warn"),
					{ "read_proc_devices(): cannot complete reading '" .. PROC .. "'." })
			end)
		end)
	end

	helpers.it("device finder discovery, answers empty lists when the read itself fails", function()
		World.run(function() error("kernel gone", 0) end, function(Finder)
			local answer, pointers
			local lines = Seams.logs(function()
				answer = { Finder.find_devices() }
				pointers = Finder.find_pointers()
			end)
			helpers.assert_eq(answer, { {}, {} })
			helpers.assert_eq(pointers, {})
			helpers.assert_eq(Seams.level(lines, "error"), { "find_devices(): parse failed — kernel gone." })
		end)
	end)
end)

local MACHINE = block({ number = 2, name = "Alpha Keyboard" })
	.. block({ number = 3, name = "Beta Keyboard" })
	.. block({ number = 5, name = "Mouse A", ev = "17", handlers = "mouse0 event5" })
	.. block({ number = 6, name = "Mouse B", ev = "17", handlers = "mouse1 event6" })

helpers.describe("device finder discovery: what is chosen", function()
	helpers.it("device finder discovery, takes the first keyboard and says which", function()
		World.run(MACHINE, function(Finder)
			local path
			local lines = Seams.logs(function() path = Finder.find_keyboard() end)
			helpers.assert_eq(path, event(2))
			helpers.assert_eq(lines[1], "start|Searching for keyboard device…")
			helpers.assert_eq(Seams.level(lines, "success"),
				{ "Keyboard device selected: " .. event(2) .. " (named_keyboards)." })
			helpers.assert_eq(Seams.level(lines, "info"),
				{ "Input snapshot: 2 keyboard source(s), 2 pointer source(s)." })
			helpers.assert_eq(Seams.level(lines, "warn"), {})
		end)
	end)

	helpers.it("device finder discovery, warns when there is no keyboard", function()
		World.run("", function(Finder)
			local lines = Seams.logs(function() helpers.assert_nil(Finder.find_keyboard()) end)
			helpers.assert_eq(Seams.level(lines, "warn"), { "find_keyboard(): no suitable keyboard device found." })
			helpers.assert_eq(Seams.level(lines, "success"), {})
		end)
	end)

	helpers.it("device finder discovery, takes the first pointer and says so, or says none", function()
		World.run(MACHINE, function(Finder)
			helpers.assert_eq(Finder.select_pointer(Finder.parse_devices(MACHINE)), event(5))
			local lines = Seams.logs(function() helpers.assert_eq(Finder.find_pointer(), event(5)) end)
			helpers.assert_eq(Seams.level(lines, "info"), { "Watching pointer device: " .. event(5) .. "." })
		end)
		World.run("", function(Finder)
			local lines = Seams.logs(function() helpers.assert_nil(Finder.find_pointer()) end)
			helpers.assert_eq(Seams.level(lines, "info"),
				{ "No pointer device found — a click will not reset the buffer." })
		end)
	end)

	helpers.it("device finder discovery, logs only the nodes that can be keyboards", function()
		local text = block({ number = 1, ev = "21", sysfs = "/devices/virtual/input/input1" })
			.. block({ number = 2, handlers = "kbd" })
			.. block({ number = 3, name = "injector", sysfs = "/devices/virtual/input/input3" })
			.. block({ number = 4, name = "Desk" })
		World.run(text, function(Finder)
			local devices = Finder.parse_devices(text)
			local lines = Seams.logs(function() Finder.select_keyboards(devices) end)
			helpers.assert_eq(lines, {
				"debug|Skipping synthetic device: 'injector' (sysfs=/devices/virtual/input/input3)",
				"debug|Physical EV_KEY device: 'Desk' → " .. event(4) })
		end)
	end)

end)

helpers.describe("device finder discovery: which nodes are keyboards", function()
	helpers.it("device finder discovery, probes only an unnamed node that is ambiguous", function()
		local text = block({ number = 1, name = "Desk Keyboard", key = "1000 40010000" })
			.. block({ number = 2, key = "100040010000" })
			.. block({ number = 3, key = "1000 40010000" })
			.. block({ number = 4, key = "40010000" })
		World.run(text, function(Finder)
			local probed = {}
			local devices = Finder.parse_devices(text)
			Finder.select_keyboards(devices, function(path) probed[#probed + 1] = path; return false end)
			helpers.assert_eq(probed, { event(3) })
			helpers.assert_eq((Finder.select_keyboards(devices)), { event(1), event(2) })
		end)
	end)

	for bit, words in pairs({ [16] = "100040000000", [30] = "100000010000", [44] = "40010000" }) do
		helpers.it("device finder discovery, does not call a node without key bit " .. bit .. " a keyboard", function()
			local text = block({ number = 1, key = words }) .. block({ number = 2, name = "Desk Keyboard" })
			World.run(text, function(Finder)
				helpers.assert_eq((Finder.find_devices()), { event(2) })
			end)
		end)
	end

	local function keyboard(number, name, product, sysfs)
		return block({ number = number, name = name, sysfs = sysfs,
			ids = "Bus=0003 Vendor=046d Product=" .. product .. " Version=1" })
	end

	--- The identities connected_keyboards() lists for this kernel list, in order.
	local function connected(text)
		local ids = {}
		World.run(text, function(Finder)
			for _, row in ipairs(Finder.connected_keyboards()) do ids[#ids + 1] = row.id end
		end)
		return ids
	end

	helpers.it("device finder discovery, orders keyboards of one name by identity", function()
		local text = keyboard(1, "Same keyboard", "0007") .. keyboard(2, "Same keyboard", "0009")
			.. keyboard(3, "Same keyboard", "0003") .. keyboard(4, "Same keyboard", "0005")
		helpers.assert_eq(connected(text), { "046d_0003", "046d_0005", "046d_0007", "046d_0009" })
	end)

	helpers.it("device finder discovery, lists each hardware keyboard once, by name then identity", function()
		local text = keyboard(1, "Zed keyboard", "0001") .. keyboard(2, "Same keyboard", "0009")
			.. keyboard(3, "Same keyboard", "0003") .. keyboard(4, "Same keyboard", "0007")
			.. keyboard(5, "Same keyboard", "0005") .. keyboard(6, "Same keyboard", "0003")
			.. keyboard(7, "Acme keyboard", "000a") .. keyboard(8, "Remote keyboard", "0008", "mutated/x")
		helpers.assert_eq(connected(text),
			{ "046d_000a", "046d_0003", "046d_0005", "046d_0007", "046d_0009", "046d_0001" })
	end)
end)

-- Unnamed, and typing keys only in the 32-bit reading of its bitmap.
local AMBIGUOUS = block({ number = 1, name = "Odd", key = "1000 40010000" }) .. block({ number = 2, name = "Other" })

--- The rule find_devices() chose with this libc.
local function reason_with(script)
	local ffi, calls = World.libc(script)
	if script.ffi ~= nil then ffi = script.ffi(ffi) end
	local reason
	World.with_ffi(ffi, function()
		World.run(AMBIGUOUS, function(Finder) reason = select(3, Finder.find_devices()) end)
	end)
	return reason, calls
end

local CONFIRMED = {
	["the node answers its key bits"] = {},
	["the descriptor is zero"] = { fd = 0 },
	["libc was already declared"] = { cdef_error = "attempt to redefine 'open'" },
	["the redeclaration leads the message"] = { cdef_error = "redefinition of 'open'" },
}

local REFUSED = {
	["the platform is not Linux"] = { os = "Windows" },
	["ffi is unavailable"] = { ffi = function() return false end },
	["ffi is no table"] = { ffi = function(real)
		local proxy = newproxy(true)
		getmetatable(proxy).__index = real
		return proxy
	end },
	["the declarations are refused"] = { cdef_error = "syntax error" },
	["opening raises"] = { open_raises = true },
	["the query raises"] = { ioctl_raises = true },
	["the query is short"] = { ioctl_result = 4 },
	["closing raises"] = { close_raises = true },
	["closing is refused"] = { close_result = -1 },
	["Q is absent"] = { bytes = { 255, 255, 254 } },
	["A is absent"] = { bytes = { 255, 255, 255, 191 } },
	["Z is absent"] = { bytes = { 255, 255, 255, 255, 255, 239 } },
}

helpers.describe("device finder discovery: confirming an ambiguous keyboard", function()
	for name, script in pairs(CONFIRMED) do
		helpers.it("device finder discovery, takes it for a keyboard when " .. name, function()
			local reason, calls = reason_with(script)
			helpers.assert_eq(reason, "named_keyboards")
			helpers.assert_eq(calls, { "open", "ioctl", "close" })
		end)
	end

	for name, script in pairs(REFUSED) do
		helpers.it("device finder discovery, leaves it unconfirmed when " .. name, function()
			helpers.assert_eq((reason_with(script)), "any_key_devices")
		end)
	end

	helpers.it("device finder discovery, queries no node it could not open", function()
		local reason, calls = reason_with({ fd = -1 })
		helpers.assert_eq(reason, "any_key_devices")
		helpers.assert_eq(calls, { "open" })
	end)
end)

return helpers
