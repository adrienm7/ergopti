--- tests/unit/layouts/adapters/xkb_source_probe/test_receiving_guards.lua

--- ==============================================================================
--- MODULE: Bounds And Nested Calls Of The Receiving Source
--- DESCRIPTION:
--- The server chooses its extension opcodes and atoms, and its replies carry
--- 32-bit fields: values past the usual ones must stay exact. A drive started
--- inside a native call must neither ask nor poll a second time.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")
local real = require("ffi")

--- Settles a source on a server prepared before its connection opens.
--- @return boolean verdict False too when the capture itself is refused.
local function settled_on(prepare)
	local verdict
	Receiving.with(function(probe, x)
		prepare(x)
		local ports = probe.receiving_source_ports(probe.capture_receiving_source(x.kernel) or {})
		verdict = ports ~= nil and Receiving.settle(ports)
	end)
	return verdict
end

local function server_cases()
	helpers.it("uses any extension opcode the protocol allows", function()
		local cases = { [127] = false, [128] = true, [255] = true, [256] = false }
		for opcode, expected in pairs(cases) do
			helpers.assert_eq(settled_on(function(x)
				x.on.XQueryExtension = function(default, display, name, major, ...)
					local found = default(display, name, major, ...)
					major[0] = opcode
					return found
				end
			end), expected, "XInput " .. opcode)
			helpers.assert_eq(settled_on(function(x)
				x.on.XkbQueryExtension = function(default, display, major, ...)
					local found = default(display, major, ...)
					major[0] = opcode
					return found
				end
			end), expected, "XKB " .. opcode)
		end
	end)

	helpers.it("holds nothing for an opcode the protocol does not allow", function()
		Receiving.with(function(probe, x)
			x.on.XQueryExtension = function(default, display, name, major, ...)
				local found = default(display, name, major, ...)
				major[0] = 256
				return found
			end
			helpers.assert_nil(probe.capture_receiving_source(x.kernel))
			probe.close()
			helpers.assert_eq(x:leaks(), "")
		end)
	end)

	helpers.it("sends a wide atom in its byte order", function()
		for atom, bytes in pairs({ [0x12345678] = "\120\86\52\18", [0x10000] = "\0\0\1\0", [0xffff0000] = "\0\0\255\255" }) do
			Receiving.with(function(probe, x)
				x.atoms["Device Node"] = atom
				local ports = probe.receiving_source_ports(probe.capture_receiving_source(x.kernel))
				ports.drive()
				helpers.assert_eq(x.requests[2].bytes:sub(9, 12), bytes)
			end)
		end
	end)

	helpers.it("asks a device past 255 for its node under its whole id", function()
		Receiving.with(function(probe, x)
			for _, device in ipairs(x.devices) do if device.id == Receiving.OTHER then device.id = 300 end end
			local ports = probe.receiving_source_ports(probe.capture_receiving_source(x.kernel))
			helpers.assert_eq(Receiving.settle(ports), true)
			helpers.assert_eq(x.requests[2].bytes:sub(5, 6), "\44\1")
		end)
	end)

	helpers.it("declares its C types once a process", function()
		Receiving.with(function(probe, x)
			local declared = { checked = 0, map = 0 }
			x.on.cdef = function(default, text)
				if text:find("xcb_send_request64", 1, true) then declared.checked = declared.checked + 1 end
				if text:find("xkb_state_unref", 1, true) then declared.map = declared.map + 1 end
				return default(text)
			end
			for _ = 1, 2 do helpers.assert_true(probe.capture_receiving_source(x.kernel) ~= nil) end
			helpers.assert_eq(declared, { checked = 1, map = 1 })
		end)
	end)
end

--- Settles a source whose first device list is a changed reply.
local function first_reply(change)
	return settled_on(function(x)
		x.raw_reply = function(request)
			x.raw_reply = nil
			return change(Receiving.reply(request, Receiving.devices(x.devices)), request, x)
		end
	end)
end

local function reply_cases()
	helpers.it("reads no more of a reply than its header before it knows its length", function()
		Receiving.captured(function(ports, x)
			local sizes = {}
			x.on.string = function(default, pointer, size)
				if size then sizes[#sizes + 1] = size end
				return default(pointer, size)
			end
			ports.drive()
			helpers.assert_eq(sizes[1], 32)
			helpers.assert_eq(#sizes, 2)
		end)
	end)

	helpers.it("ends when a reply cannot be read, whichever it is", function()
		for rank = 1, 5 do
			Receiving.captured(function(ports, x)
				local replies = 0
				x.on.string = function(default, pointer, size)
					if size == 32 then replies = replies + 1 end
					if replies == rank then error("unmapped memory") end
					return default(pointer, size)
				end
				helpers.assert_eq(Receiving.settle(ports), false, rank)
				helpers.assert_eq(ports.retire(), true, rank)
			end)
		end
	end)
end

local function reply_bounds()
	helpers.it("reads the whole 32 bits of a length", function()
		for _, high in ipairs({ "\1\0", "\0\1" }) do
			helpers.assert_eq(first_reply(function(reply) return reply:sub(1, 6) .. high .. reply:sub(9) end), false)
		end
	end)

	helpers.it("asks for no byte past the header of a reply longer than the protocol allows", function()
		for _, high in ipairs({ "\1\0", "\0\1" }) do
			Receiving.captured(function(ports, x)
				local sizes = {}
				x.raw_reply = function(request)
					local reply = Receiving.reply(request, Receiving.devices(x.devices))
					return reply:sub(1, 6) .. high .. reply:sub(9)
				end
				x.on.string = function(default, pointer, size)
					if size then sizes[#sizes + 1] = size end
					return default(pointer, size)
				end
				helpers.assert_eq(ports.drive(), false)
				helpers.assert_eq(sizes, { 32 })
			end)
		end
	end)

	helpers.it("reads the whole 32 bits of a key code", function()
		for _, high in ipairs({ 65536, 16777216 }) do
			helpers.assert_eq(settled_on(function(x)
				local codes = Receiving.row_codes()
				for index, code in ipairs(codes) do if code == 10 then codes[index] = 10 + high end end
				x.devices[#x.devices].classes = { Receiving.key_class(Receiving.SLAVE, codes) }
			end), false, high)
		end
	end)

	helpers.it("refuses a class shorter than its own header", function()
		-- Read as a one-word class, the next four bytes would start a valid class.
		local class = Receiving.p16(1) .. Receiving.p16(1) .. Receiving.p16(1) .. Receiving.p16(2) .. Receiving.p32(0)
		helpers.assert_eq(settled_on(function(x)
			table.insert(x.devices, 1, { id = 20, use = 5, attachment = 0, class_count = 2, classes = { class } })
		end), false)
	end)

	helpers.it("refuses a valid reply that comes with an error", function()
		helpers.assert_eq(settled_on(function(x)
			x.on.xcb_poll_for_reply64 = function(default, xcb, sequence, reply, failure)
				local status = default(xcb, sequence, reply, failure)
				failure[0] = real.cast("struct xcb_generic_error_t *", Receiving.own(x, real.new("unsigned char[?]", 32)))
				x.on.xcb_poll_for_reply64 = nil
				return status
			end
		end), false)
	end)

	helpers.it("refuses a valid reply from a connection that just broke", function()
		helpers.assert_eq(settled_on(function(x)
			x.on.xcb_poll_for_reply64 = function(default, ...)
				x.on.xcb_poll_for_reply64 = nil
				x.on.xcb_connection_has_error = function() x.on.xcb_connection_has_error = nil return 1 end
				return default(...)
			end
		end), false)
	end)
end

--- Drives again inside each call of a native function.
local function nested_in(name)
	Receiving.captured(function(ports, x)
		local verdicts = {}
		x.on[name] = function(default, ...)
			verdicts[#verdicts + 1] = tostring(ports.drive())
			return default(...)
		end
		helpers.assert_eq(Receiving.settle(ports), true, name)
		helpers.assert_eq(#x.requests, 7, "nothing is asked twice")
		helpers.assert_true(#verdicts >= 6, name)
		for index, verdict in ipairs(verdicts) do helpers.assert_eq(verdict, "false", name .. " " .. index) end
	end)
end

local function nesting_cases()
	helpers.it("refuses a drive made while a request is sent or polled", function()
		nested_in("xcb_send_request64")
		nested_in("xcb_poll_for_reply64")
	end)

	helpers.it("sends nothing once closed while a request is built", function()
		Receiving.captured(function(ports, x, probe)
			x.on.new = function(default, kind, ...)
				if kind == "ErgoptiXcbRequest107[1]" then probe.close() end
				return default(kind, ...)
			end
			helpers.assert_eq(Receiving.settle(ports), false)
			helpers.assert_eq(#x.requests, 1)
		end)
	end)

	helpers.it("cannot retire past a request that may have been sent", function()
		local throws = function() error("native failure") end
		local cases = { { "xcb_send_request64", throws }, { "xcb_discard_reply64", throws }, { "xcb_discard_reply64", function() return 1 end } }
		for index, case in ipairs(cases) do
			Receiving.captured(function(ports, x)
				if case[1] == "xcb_discard_reply64" then
					x.on.xcb_send_request64 = function(default, ...)
						x.on.xcb_connection_has_error = function() return 1 end
						return default(...)
					end
				end
				x.on[case[1]] = case[2]
				helpers.assert_eq(Receiving.settle(ports), false, index)
				x.on = {}
				helpers.assert_eq(ports.retire(), false, index)
			end)
		end
	end)
end

helpers.describe("xkb receiving guards: server values", server_cases)
helpers.describe("xkb receiving guards: reply values", reply_cases)
helpers.describe("xkb receiving guards: reply values, their bounds", reply_bounds)
helpers.describe("xkb receiving guards: nested calls", nesting_cases)
