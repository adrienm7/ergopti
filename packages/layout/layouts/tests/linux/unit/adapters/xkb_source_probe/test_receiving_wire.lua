--- tests/unit/layouts/adapters/xkb_source_probe/test_receiving_wire.lua

--- ==============================================================================
--- MODULE: Checked XInput Requests Of The Receiving Source
--- DESCRIPTION:
--- The receiving source writes its own XInput requests and parses the raw
--- replies. A reply outside the protocol ends the source instead of naming a
--- device, and every reply, error and unanswered request is given back once.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")
local real = require("ffi")

local p16, p32 = Receiving.p16, Receiving.p32
local HELD = "context,display"

local function hex(text)
	return (text:gsub(".", function(char) return string.format("%02x", char:byte()) end))
end

--- Drives a source whose server was prepared, then gives everything back.
--- @return boolean verdict
local function verdict(prepare, label)
	local result
	Receiving.captured(function(ports, x, probe)
		prepare(x)
		result = Receiving.settle(ports)
		x.on = {}
		helpers.assert_eq(ports.retire(), true, label)
		helpers.assert_eq(x:leaks(), HELD, label)
		helpers.assert_nil(next(x.awaited), label)
		probe.close()
		helpers.assert_eq(x:leaks(), "", label)
	end)
	return result
end

--- Answers the first request of an opcode with a raw reply.
local function answering(opcode, build)
	return function(x)
		local original = x.raw_reply
		x.raw_reply = function(request)
			if request.opcode ~= opcode then return original and original(request) or nil end
			x.raw_reply = nil
			return build(request, x)
		end
	end
end

local function request_cases()
	helpers.it("sends the exact protocol requests, in order", function()
		Receiving.settled(function(_, x)
			local sent = {}
			for index, request in ipairs(x.requests) do sent[index] = hex(request.bytes) end
			helpers.assert_eq(sent, {
				"8330020000000000", "833b06000d000000220100001f0000000000000000010000",
				"833b06000c000000220100001f0000000000000000010000", "833002000c000000",
				"833b06000c000000220100001f0000000000000000010000",
				"870104000c00070000000700ff00ff00", "870104000300070000000700ff00ff00",
			})
			for index, request in ipairs(x.requests) do helpers.assert_eq(request.void, index > 5, index) end
		end)
	end)

	helpers.it("gives each request text room for the terminator LuaJIT writes", function()
		-- LuaJIT copies a string into a variable-length array with its NUL: an array
		-- of exactly its length let that byte corrupt the next heap block.
		Receiving.with(function(probe, x)
			local copies = 0
			x.on.new = function(default, kind, size, text)
				if type(text) == "string" then
					copies = copies + 1
					helpers.assert_eq(size, #text + 1)
					size = #text + 1
				end
				if text ~= nil then return default(kind, size, text) end
				if size ~= nil then return default(kind, size) end
				return default(kind)
			end
			local ports = probe.receiving_source_ports(probe.capture_receiving_source(x.kernel))
			helpers.assert_true(ports ~= nil, "the first request was built")
			helpers.assert_eq(Receiving.settle(ports), true)
			helpers.assert_eq(copies, 7, "one text a request")
		end)
	end)
end

--- The default device list, changed.
local function devices_with(change)
	return answering(48, function(request, x)
		local devices = {}
		for index, device in ipairs(x.devices) do
			devices[index] = {}
			for name, value in pairs(device) do devices[index][name] = value end
		end
		local body = change(devices) or Receiving.devices(devices)
		return Receiving.reply(request, body)
	end)
end

--- A floating device, which the source reads past.
local function extra(fields)
	return devices_with(function(devices)
		local device = { id = 20, use = 5, attachment = 0, name = "extra" }
		for name, value in pairs(fields) do device[name] = value end
		devices[#devices + 1] = device
	end)
end

local function raw_class(kind, words, source, rest)
	return p16(kind) .. p16(words) .. p16(source) .. (rest or p16(0))
end

local function range(count)
	local codes = {}
	for index = 1, count do codes[index] = index end
	return codes
end

local function device_cases()
	helpers.it("reads device lists up to their bounds", function()
		local cases = {
			longest_name = extra({ name = ("n"):rep(1024) }), no_name = extra({ name = "" }),
			odd_name = extra({ name = "abcde" }), disabled = extra({ enabled = 0 }), widest_id = extra({ id = 65535 }),
			most_keys = extra({ classes = { Receiving.key_class(20, range(768)) } }),
			no_keys = extra({ classes = { Receiving.key_class(20, {}) } }),
			smallest_class = extra({ classes = { raw_class(1, 2, 20) } }),
			two_sources = extra({ classes = { Receiving.key_class(20, { 9 }), Receiving.key_class(21, { 9 }) } }),
			most_classes = extra({ classes = (function()
				local classes = {}
				for index = 1, 128 do classes[index] = raw_class(1, 2, 20) end
				return classes
			end)() }),
			most_devices = devices_with(function(devices)
				for id = 100, 100 + 127 - #devices do devices[#devices + 1] = { id = id, use = 3, attachment = 2 } end
				helpers.assert_eq(#devices, 128)
			end),
		}
		for name, prepare in pairs(cases) do helpers.assert_eq(verdict(prepare, name), true, name) end
	end)

	helpers.it("refuses a device outside the protocol", function()
		local cases = {
			zero_id = extra({ id = 0 }), repeated_id = extra({ id = 9 }), no_use = extra({ use = 0 }),
			unknown_use = extra({ use = 6 }), unknown_state = extra({ enabled = 2 }),
			long_name = extra({ name = ("n"):rep(1025) }), name_past_end = extra({ name_length = 40 }),
			missing_class = extra({ class_count = 1 }), short_class = extra({ classes = { raw_class(1, 1, 20) } }),
			class_past_end = extra({ classes = { raw_class(1, 3, 20) } }),
			too_many_keys = extra({ classes = { Receiving.key_class(20, range(769)) } }),
			miscounted_keys = extra({ classes = { raw_class(0, 3, 20, p16(2)) .. p32(9) } }),
			repeated_key = extra({ classes = { Receiving.key_class(20, { 9, 9 }) } }),
			repeated_source = extra({ classes = { Receiving.key_class(20, { 9 }), Receiving.key_class(20, { 8 }) } }),
			too_many_classes = extra({ classes = (function()
				local classes = {}
				for index = 1, 129 do classes[index] = raw_class(1, 2, 20) end
				return classes
			end)() }),
			too_many_devices = devices_with(function(devices)
				for id = 100, 100 + 128 - #devices do devices[#devices + 1] = { id = id, use = 3, attachment = 2 } end
				helpers.assert_eq(#devices, 129)
			end),
			missing_device = devices_with(function(devices) return p16(#devices + 1) .. Receiving.devices(devices):sub(3) end),
			trailing = devices_with(function(devices) return Receiving.devices(devices) .. p32(0) end),
		}
		for name, prepare in pairs(cases) do helpers.assert_eq(verdict(prepare, name), false, name) end
	end)
end

local function property_with(path, fields)
	return answering(59, function(request) return Receiving.reply(request, Receiving.property(path, fields)) end)
end

local function property_cases()
	helpers.it("reads past a device without a node, or with any other kernel node", function()
		local cases = { absent = property_with(nil), other = property_with("/dev/input/event0"),
			longest = property_with("/dev/input/event" .. ("0"):rep(1008)) }
		for name, prepare in pairs(cases) do helpers.assert_eq(verdict(prepare, name), true, name) end
	end)

	helpers.it("refuses a property that is not one whole kernel event node", function()
		local path = Receiving.OTHER_PATH
		local cases = {
			kind = property_with(path, { kind = 4 }), partial = property_with(path, { remaining = 1 }),
			wide = property_with(path, { format = 16 }), empty = property_with(""),
			short_count = property_with(path, { count = 12 }), long_count = property_with(path, { count = 21 }),
			too_long = property_with("/dev/input/event" .. ("0"):rep(1009)),
			mouse = property_with("/dev/input/mouse0"), suffixed = property_with(path .. "x"),
			prefixed = property_with("x" .. path), unnumbered = property_with("/dev/input/event"),
			absent_partial = property_with(nil, { remaining = 1 }), absent_counted = property_with(nil, { count = 1 }),
			absent_formatted = property_with(nil, { format = 8 }), absent_kind = property_with(nil, { kind = 31 }),
			absent_with_bytes = answering(59, function(request)
				return Receiving.reply(request, Receiving.property(nil) .. p32(0))
			end),
		}
		for name, prepare in pairs(cases) do helpers.assert_eq(verdict(prepare, name), false, name) end
	end)
end

local function header_cases()
	--- Pads the device list with one unread class to a reply of the given words.
	local function sized(words)
		return devices_with(function(devices)
			local used = (#Receiving.devices(devices) - 24) / 4
			local class = words - used - 3
			devices[#devices + 1] = { id = 20, use = 5, attachment = 0, name = "",
				classes = { raw_class(1, class, 20) .. ("\0"):rep(class * 4 - 8) } }
		end)
	end

	helpers.it("reads a reply of 4096 words and no longer one", function()
		helpers.assert_eq(verdict(sized(4096)), true)
		helpers.assert_eq(verdict(sized(4097)), false)
	end)

	helpers.it("refuses a reply that does not answer its request", function()
		for name, fields in pairs({ type = { type = 0 }, opcode = { opcode = 59 }, sequence = { sequence = 5 } }) do
			local prepare = answering(48, function(request, x)
				return Receiving.reply(request, Receiving.devices(x.devices), fields)
			end)
			helpers.assert_eq(verdict(prepare, name), false, name)
		end
	end)
end

--- Fills a slot with an owned block, as libxcb allocates replies and errors.
local function fill(x, slot, kind)
	local block = Receiving.own(x, real.new("unsigned char[?]", 64))
	slot[0] = real.cast(kind, block)
	return block
end

local ERROR = "struct xcb_generic_error_t *"

local function poll_cases()
	helpers.it("waits for a reply without asking again", function()
		Receiving.captured(function(ports, x)
			x.pending_polls = 3
			for _ = 1, 3 do helpers.assert_nil(ports.drive()) end
			helpers.assert_eq(#x.requests, 1)
			helpers.assert_eq(Receiving.settle(ports), true)
		end)
	end)

	helpers.it("ends on an answer that is no reply, freeing what came with it", function()
		local cases = {
			nothing = { 1 }, unknown = { 2, true }, error = { 1, false, true }, both = { 1, true, true },
			error_unfinished = { 0, false, true }, reply_unfinished = { 0, true },
		}
		for name, case in pairs(cases) do
			helpers.assert_eq(verdict(function(x)
				x.on.xcb_poll_for_reply64 = function(_, _, sequence, reply, failure)
					if case[1] == 1 then x.awaited[tonumber(sequence)] = nil end
					if case[2] then fill(x, reply, "void *") end
					if case[3] then fill(x, failure, ERROR) end
					return case[1]
				end
			end, name), false, name)
		end
	end)

	helpers.it("frees once a block that came as both reply and error", function()
		helpers.assert_eq(verdict(function(x)
			x.on.xcb_poll_for_reply64 = function(_, _, sequence, reply, failure)
				x.awaited[tonumber(sequence)] = nil
				failure[0] = real.cast(ERROR, fill(x, reply, "void *"))
				return 1
			end
		end), false)
	end)

	helpers.it("refuses a subscription answered with a reply", function()
		helpers.assert_eq(verdict(function(x)
			x.on.xcb_poll_for_reply64 = function(default, xcb, sequence, reply, failure)
				local request = x.awaited[tonumber(sequence)]
				local status = default(xcb, sequence, reply, failure)
				if request.void then fill(x, reply, "void *") end
				return status
			end
		end), false)
	end)

	helpers.it("ends when the connection broke, while waiting or with the reply", function()
		for _, polls in ipairs({ 0, 1 }) do
			helpers.assert_eq(verdict(function(x)
				x.pending_polls = polls
				x.on.xcb_connection_has_error = function() return 1 end
			end, polls), false)
		end
	end)

	helpers.it("cancels the request it had no memory to poll", function()
		helpers.assert_eq(verdict(function(x)
			x.on.new = function(default, kind, ...)
				if kind == "void *[1]" then error("not enough memory") end
				return default(kind, ...)
			end
		end), false)
	end)
end

--- Expects the source to end and the display to stay with what is unresolved.
local function unresolved(prepare, label)
	Receiving.captured(function(ports, x, probe)
		prepare(x)
		helpers.assert_eq(Receiving.settle(ports), false, label)
		helpers.assert_eq(ports.retire(), false, label)
		x.on = {}
		probe.close()
		helpers.assert_eq(x.count.XCloseDisplay, nil, label)
	end)
end

local function custody_cases()
	helpers.it("keeps the display when a poll, a free or a discard is unresolved", function()
		local throws = function() error("native failure") end
		local cases = {
			poll = function(x) x.on.xcb_poll_for_reply64 = throws end,
			free = function(x) x.on.free = throws end,
			free_answers = function(x) x.on.free = function() return 0 end end,
			discard = function(x)
				x.pending_polls = 1
				x.on.xcb_connection_has_error = function() return 1 end
				x.on.xcb_discard_reply64 = throws
			end,
		}
		for name, prepare in pairs(cases) do unresolved(prepare, name) end
	end)

	helpers.it("sends nothing on a broken connection, and takes back a request that broke it", function()
		for rank, discards in pairs({ [1] = 0, [2] = 1 }) do
			Receiving.with(function(probe, x)
				x.on.xcb_connection_has_error = function() return x.count.xcb_connection_has_error == rank and 1 or 0 end
				helpers.assert_nil(probe.capture_receiving_source(x.kernel))
				helpers.assert_eq(#x.requests, discards)
				helpers.assert_eq(x.count.xcb_discard_reply64 or 0, discards)
				probe.close()
				helpers.assert_eq(x:leaks(), "")
			end)
		end
	end)

	helpers.it("keeps the display when a request may have been sent", function()
		for name, hooks in pairs({
			send = { xcb_send_request64 = function() error("native failure") end },
			discard = { xcb_connection_has_error = 2, xcb_discard_reply64 = function() error("native failure") end },
		}) do
			Receiving.with(function(probe, x)
				if hooks.xcb_connection_has_error then
					x.on.xcb_connection_has_error = function() return x.count.xcb_connection_has_error == 2 and 1 or 0 end
				end
				x.on.xcb_send_request64, x.on.xcb_discard_reply64 = hooks.xcb_send_request64, hooks.xcb_discard_reply64
				helpers.assert_nil(probe.capture_receiving_source(x.kernel), name)
				x.on = {}
				probe.close()
				helpers.assert_eq(x.count.XCloseDisplay, nil, name)
			end)
		end
	end)
end

helpers.describe("xkb receiving wire: requests", request_cases)
helpers.describe("xkb receiving wire: devices", device_cases)
helpers.describe("xkb receiving wire: node property", property_cases)
helpers.describe("xkb receiving wire: reply header", header_cases)
helpers.describe("xkb receiving wire: polling", poll_cases)
helpers.describe("xkb receiving wire: custody", custody_cases)
