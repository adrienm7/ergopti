--- tests/unit/layouts/adapters/xkb_source_probe/test_receiving_capture.lua

--- ==============================================================================
--- MODULE: Receiving Source Capture And Retirement
--- DESCRIPTION:
--- The receiving source borrows the probe's display and the writer's kernel node.
--- It exists only while the writer, the connection and the device census are the
--- ones it was captured with, and it gives back everything it borrowed once,
--- whether it was refused, retired, or closed with the probe.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")

local MAP = Receiving.MAP
local WRITER = "platform.input.uinput_writer"
local HELD = "context,display"

--- Captures on a prepared server, expects a refusal, then closes the probe.
--- @return number closes How often the writer's source was closed.
local function refused(prepare, label, options)
	local closes
	Receiving.with(function(probe, x)
		prepare(x, probe)
		helpers.assert_nil(probe.capture_receiving_source(x.kernel), label)
		closes = x.count["writer.close"] or 0
		x.on = {}
		probe.close()
		helpers.assert_eq(x:leaks(), "", label)
		helpers.assert_nil(next(x.awaited), label)
	end, options)
	return closes
end

local function writer_cases()
	helpers.it("needs the writer's own kernel source, whole", function()
		local cases = {
			foreign = function(x) x.kernel = {} x.Writer.kernel_source_ports = function() return nil end end,
			no_accessor = function(x) x.Writer.kernel_source_ports = nil end,
			not_a_table = function(x) x.Writer.kernel_source_ports = function() return "ports" end end,
		}
		for _, name in ipairs({ "owner_current", "acquire_path", "current", "retire", "closed", "close" }) do
			cases[name] = function(x) x.writer[name] = nil end
		end
		for name, prepare in pairs(cases) do
			local opened = false
			helpers.assert_eq(refused(function(x)
				prepare(x)
				x.on.XOpenDisplay = function(default, ...) opened = true return default(...) end
			end, name), 0)
			helpers.assert_eq(opened, false, "no display is opened for " .. name)
		end
	end)

	helpers.it("needs X11 and a declared libXi", function()
		local cases = {
			wayland = function(x) x.wayland = true end,
			no_display = function(x) x.display_name = "" end,
			unset_display = function(x) x.display_name = nil end,
			no_library = function(x) x.on.load = function() error("absent") end end,
			no_connection = function(x) x.on.XOpenDisplay = function() return nil end end,
			no_queue = function(x) x.on.XSync = function() error("connection lost") end end,
		}
		for name, prepare in pairs(cases) do helpers.assert_eq(refused(prepare, name), 0, name) end
		Receiving.with(function(probe, x)
			helpers.assert_nil(probe.capture_receiving_source(x.kernel))
			helpers.assert_eq(#x.opened, 0, "the optional library is not guessed")
		end, {})
	end)

	helpers.it("refuses to run under a replaced entry point", function()
		Receiving.with(function(probe, x)
			local original = probe.capture_receiving_source
			probe.capture_receiving_source = function() end
			helpers.assert_nil(original(x.kernel))
			helpers.assert_eq(#x.opened, 0)
		end)
	end)

	helpers.it("gives its ports to the holder of the capability only", function()
		Receiving.with(function(probe, x)
			local ports = probe.receiving_source_ports(probe.capture_receiving_source(x.kernel))
			for _, name in ipairs({ "current", "drive", "inspect", "retire", "input_allowed" }) do
				helpers.assert_type(ports[name], "function", name)
			end
			helpers.assert_nil(probe.receiving_source_ports({}))
		end)
	end)
end

local function construction_cases()
	helpers.it("watches device, hierarchy and property changes, then lists the devices", function()
		Receiving.captured(function(ports, x)
			helpers.assert_eq(x.xi_selections[2], { root = 469, count = 1, device = 0, bytes = { 2, 24 } })
			helpers.assert_eq(#x.requests, 1)
			helpers.assert_eq(ports.current(), true)
		end)
	end)

	helpers.it("closes the writer's source once when a step refuses", function()
		local function second_selection(answer)
			return function(x)
				x.on.XISelectEvents = function(default, ...)
					if x.count.XISelectEvents == 1 then return default(...) end
					return answer()
				end
			end
		end
		local cases = {
			selection = second_selection(function() return 1 end),
			selection_throws = second_selection(function() error("native failure") end),
			no_atom = function(x) x.atoms = {} end,
			negative_atom = function(x) x.atoms["Device Node"] = -1 end,
			wide_atom = function(x) x.atoms["Device Node"] = 4294967296 end,
			fractional_atom = function(x) x.atoms["Device Node"] = 1.5 end,
			no_atom_number = function(x) x.on.XInternAtom = function() return nil end end,
			request = function(x) x.on.xcb_send_request64 = function() return 0 end end,
			writer_gone = function(x) x.on["writer.owner_current"] = function() return false end end,
			writer_indebted = function(x) x.on["writer.closed"] = function() return false end end,
		}
		for name, prepare in pairs(cases) do helpers.assert_eq(refused(prepare, name), 1, name) end
	end)

	helpers.it("accepts any CARD32 atom", function()
		for _, atom in ipairs({ 1, 4294967295 }) do
			Receiving.with(function(probe, x)
				x.atoms["Device Node"] = atom
				helpers.assert_true(probe.capture_receiving_source(x.kernel) ~= nil, atom)
			end)
		end
	end)

	helpers.it("needs a 64-bit little-endian ABI it knows", function()
		local cases = {
			big_endian = function(x) x.ffi.abi = function(name) return name ~= "le" end end,
			narrow = function(x) x.ffi.abi = function(name) return name ~= "64bit" end end,
			other = function(x) x.ffi.arch = "mips64" end,
		}
		local sizeof, offsetof = require("ffi").sizeof, require("ffi").offsetof
		for _, name in ipairs({ "ErgoptiIovec107", "ErgoptiXcbRequest107" }) do
			cases["size of " .. name] = function(x)
				x.ffi.sizeof = function(kind) return sizeof(kind) + (kind == name and 8 or 0) end
			end
		end
		for _, field in ipairs({ "iov_len", "ext", "opcode" }) do
			cases["offset of " .. field] = function(x)
				x.ffi.offsetof = function(kind, name) return offsetof(kind, name) + (name == field and 8 or 0) end
			end
		end
		for name, prepare in pairs(cases) do helpers.assert_eq(refused(prepare, name), 1, name) end
		Receiving.with(function(probe, x)
			x.ffi.arch = "arm64"
			helpers.assert_true(probe.capture_receiving_source(x.kernel) ~= nil)
		end)
	end)

	helpers.it("retires itself when closed during its construction", function()
		for _, name in ipairs({ "XISelectEvents", "XInternAtom", "xcb_send_request64" }) do
			local closes = refused(function(x, probe)
				probe.read(MAP, 2)
				x.on[name] = function(default, ...)
					local answer = default(...)
					probe.close()
					return answer
				end
			end, name)
			helpers.assert_eq(closes, 1, name)
		end
	end)
end

--- What ends a source, whether at rest or while its devices are associated.
local ENDINGS = {
	writer_port = function(x) x.writer.closed = function() return true end end,
	writer_module = function() package.loaded[WRITER] = {} end,
	writer_accessor = function(x)
		local original = x.Writer.kernel_source_ports
		x.Writer.kernel_source_ports = function(...) return original(...) end
	end,
	writer_answer = function(x)
		local copy = {}
		for name, port in pairs(x.writer) do copy[name] = port end
		x.writer = copy
	end,
	writer_owner = function(x) x.on["writer.owner_current"] = function() return false end end,
	writer_debt = function(x) x.on["writer.closed"] = function() return false end end,
	atom_function = function(x) x.x11.XInternAtom = function() return Receiving.ATOM end end,
	entry_point = function(_, probe) probe.capture_receiving_source = function() end end,
	bound_function = function(x) x.x11.XSync = function() return 1 end end,
	xcb_function = function(x) x.xkb11.xcb_send_request64 = function() return 0 end end,
	closed = function(_, probe) probe.close() end,
	new_map = function(x, probe) x.send({ kind = 1 }) probe.read(MAP, 2) end,
	new_keyboard = function(x, probe) x.send({ kind = 0 }) probe.read(MAP, 2) end,
	group = function(x, probe) x.send({ kind = 2, changed = 0x10 }) probe.read(MAP, 2) end,
	locked = function(x, probe) x.send({ kind = 2, changed = 0x8 }) probe.read(MAP, 2) end,
	device = function(x, probe) x.send({ cookie = true, evtype = 1 }) probe.read(MAP, 2) end,
	hierarchy = function(x, probe) x.send({ cookie = true, evtype = 11 }) probe.read(MAP, 2) end,
	property = function(x, probe) x.send({ cookie = true, evtype = 12 }) probe.read(MAP, 2) end,
}

local function currency_cases()
	helpers.it("ends with anything it was captured with", function()
		for name, change in pairs(ENDINGS) do
			Receiving.settled(function(ports, x, probe)
				helpers.assert_eq(ports.current(), true)
				change(x, probe)
				helpers.assert_eq(ports.current(), false, name)
				helpers.assert_eq(ports.drive(), false, name)
				helpers.assert_eq(ports.input_allowed(Receiving.OTHER_PATH), false, name)
				helpers.assert_nil(ports.inspect(MAP, 2, function() return true end), name)
			end)
		end
	end)

	helpers.it("survives the ordinary typing that leaves the devices alone", function()
		Receiving.settled(function(ports, x, probe)
			for _, event in ipairs({ { kind = 2, changed = 0x7 }, { kind = 3, changed = 0xff }, { type = 86, kind = 1 } }) do
				x.send(event)
				probe.read(MAP, 2)
				helpers.assert_eq(ports.current(), true)
			end
		end)
	end)
end

--- Retires through ports, then checks the probe can close for good.
local function assert_given_back(ports, x, probe, label)
	helpers.assert_eq(ports.retire(), true, label)
	helpers.assert_eq(ports.retire(), true, label)
	helpers.assert_eq(x.count["writer.close"], 1, label)
	helpers.assert_nil(next(x.awaited), label)
	helpers.assert_eq(ports.current(), false, label)
	helpers.assert_eq(x:leaks(), HELD, label)
	probe.close()
	helpers.assert_eq(x:leaks(), "", label)
end

local function retirement_cases()
	helpers.it("gives everything back at any stage of the association", function()
		for drives = 0, 7 do
			Receiving.captured(function(ports, x, probe)
				for _ = 1, drives do ports.drive() end
				assert_given_back(ports, x, probe, drives)
			end)
		end
	end)

	helpers.it("retires when the probe closes, before the display does", function()
		Receiving.settled(function(ports, x, probe)
			x.on["writer.close"] = function(default)
				helpers.assert_eq(x:leaks(), HELD, "the node is back, the display still open")
				return default()
			end
			probe.close()
			helpers.assert_eq(x.count["writer.close"], 1)
			helpers.assert_eq(x:leaks(), "")
			helpers.assert_eq(ports.retire(), true)
			helpers.assert_eq(probe.read(MAP, 2).group, 0, "the probe reopens")
		end)
	end)

	helpers.it("answers a retirement made during its own", function()
		Receiving.settled(function(ports, x)
			local nested
			x.on["writer.close"] = function() nested = ports.retire() return true end
			helpers.assert_eq(ports.retire(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(x.count["writer.close"], 1)
		end)
	end)

	helpers.it("keeps the display when something was not given back", function()
		local throws = function() error("native failure") end
		local no = function() return false end
		local cases = {
			{ "writer.close", throws, 7 }, { "writer.close", no, 7 }, { "writer.retire", throws, 7 }, { "writer.retire", no, 7 },
			{ "xcb_discard_reply64", throws, 0 }, { "xcb_discard_reply64", no, 0 }, { "xcb_discard_reply64", throws, 5 },
			{ "writer.closed", throws, 7 }, { "writer.closed", no, 7 },
		}
		for index, case in ipairs(cases) do
			Receiving.captured(function(ports, x, probe)
				for _ = 1, case[3] do ports.drive() end
				x.on[case[1]] = case[2]
				helpers.assert_eq(ports.retire(), false, index)
				helpers.assert_eq(x.count["writer.close"], 1, "the writer is closed all the same")
				x.on = {}
				probe.close()
				helpers.assert_eq(x.count.XCloseDisplay, nil, index)
				local _, reason = probe.read(MAP, 2)
				helpers.assert_eq(reason, "native-cookie-retirement-pending", index)
			end)
		end
	end)
end

helpers.describe("xkb receiving source: requirements", writer_cases)
helpers.describe("xkb receiving source: construction", construction_cases)
helpers.describe("xkb receiving source: currency", currency_cases)
helpers.describe("xkb receiving source: retirement", retirement_cases)
