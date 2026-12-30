--- tests/support/layouts/adapters/xkb_probe_receiving_fixture.lua

--- ==============================================================================
--- MODULE: XInput Device Double For The Receiving Source
--- DESCRIPTION:
--- Adds to the X server double (xkb_source_probe_fixture.lua) what the receiving
--- source needs: the XInput 2 replies as wire bytes, the per-device keymaps and
--- states, and the uinput writer that recognizes its own kernel node.
---
--- FEATURES & RATIONALE:
--- 1. Replies are encoded here from the XInput 2 protocol tables, so the product
---    parses real bytes at their real offsets.
--- 2. Replies, nodes and states are owned handles like every other: leaks() of
---    the server double lists the ones never given back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Base = require("tests.support.layouts.adapters.xkb_source_probe_fixture")
local real = require("ffi")

local M = {}

local WRITER = "platform.input.uinput_writer"

M.MASTER, M.SLAVE, M.OTHER = 3, 12, 13
M.PATH, M.OTHER_PATH = "/dev/input/event7", "/dev/input/event4"
M.ATOM = 290
M.MAP = Base.keymap("us")





-- ==============================
-- ==============================
-- ======= 1/ Wire format =======
-- ==============================
-- ==============================

local function p16(n) return string.char(n % 256, math.floor(n / 256) % 256) end
local function p32(n) return p16(n % 65536) .. p16(math.floor(n / 65536)) end
M.p16, M.p32 = p16, p32

local function padded(text) return text .. ("\0"):rep(-#text % 4) end

--- Owns a raw block as libxcb allocates one, until free().
function M.own(x, block) return Base.own(x, "reply", block) end

--- Encodes the XIKeyClass of a device.
function M.key_class(source, codes)
	local words = { p16(0), p16(2 + #codes), p16(source), p16(#codes) }
	for _, code in ipairs(codes) do words[#words + 1] = p32(code) end
	return table.concat(words)
end

--- Encodes one xXIDeviceInfo with its name and classes.
function M.device(device)
	local classes = device.classes or {}
	local name = device.name or "keyboard"
	return p16(device.id) .. p16(device.use) .. p16(device.attachment) .. p16(device.class_count or #classes)
		.. p16(device.name_length or #name) .. string.char(device.enabled or 1) .. "\0" .. padded(name) .. table.concat(classes)
end

--- Encodes an XIQueryDevice reply body, header fields included.
function M.devices(devices)
	local body = {}
	for _, device in ipairs(devices) do body[#body + 1] = M.device(device) end
	return p16(#devices) .. ("\0"):rep(22) .. table.concat(body)
end

--- Encodes an XIGetProperty reply body: a STRING, or no property for nil.
function M.property(path, fields)
	fields = fields or {}
	local kind, format = path and 31 or 0, path and 8 or 0
	path = path or ""
	return p32(fields.kind or kind) .. p32(fields.remaining or 0) .. p32(fields.count or #path)
		.. string.char(fields.format or format) .. ("\0"):rep(11) .. padded(path)
end

--- Adds the common reply header to a body.
function M.reply(request, body, fields)
	fields = fields or {}
	return string.char(fields.type or 1, fields.opcode or request.opcode)
		.. p16(fields.sequence or request.sequence % 65536) .. p32(fields.words or (#body - 24) / 4) .. body
end

--- The number row key codes, 10 to 19, and one letter.
function M.row_codes()
	local codes = { 38 }
	for code = 10, 19 do codes[#codes + 1] = code end
	return codes
end

--- A pointer and keyboard master pair, the writer's own keyboard and another one.
local function default_devices()
	return {
		{ id = 2, use = 1, attachment = M.MASTER, name = "Virtual core pointer" },
		{ id = M.MASTER, use = 2, attachment = 2, name = "Virtual core keyboard",
			classes = { M.key_class(M.SLAVE, { 38 }) } },
		{ id = 9, use = 3, attachment = 2, name = "mouse", classes = { p16(1) .. p16(3) .. p16(9) .. p16(5) .. p32(0) } },
		{ id = M.OTHER, use = 4, attachment = M.MASTER, name = "AT keyboard",
			classes = { M.key_class(M.OTHER, M.row_codes()) } },
		{ id = M.SLAVE, use = 4, attachment = M.MASTER, name = "Virtual writer",
			classes = { M.key_class(M.SLAVE, M.row_codes()) } },
	}
end





-- ===============================
-- ===============================
-- ======= 2/ Native calls =======
-- ===============================
-- ===============================

--- The body the server answers to a request.
local function answer(x, request)
	local device = request.bytes:byte(5) + request.bytes:byte(6) * 256
	if request.opcode == 59 then return M.property(x.nodes[device]) end
	if device == 0 then return M.devices(x.devices) end
	local found = {}
	for _, item in ipairs(x.devices) do if item.id == device then found[1] = item end end
	return M.devices(found)
end

local function send_request(x, xcb, flags, vector, descriptor)
	assert(xcb == x.xcb and flags == 3 and tonumber(descriptor[0].count) == 2 and descriptor[0].ext == nil,
		"fixture: a request is checked, raw and in two parts")
	assert(vector[1].iov_base == nil and tonumber(vector[1].iov_len) == 0)
	x.sequence = x.sequence + 1
	local bytes = real.string(vector[0].iov_base, tonumber(vector[0].iov_len))
	local request = { sequence = x.sequence, bytes = bytes, major = bytes:byte(1), opcode = bytes:byte(2),
		void = descriptor[0].isvoid == 1 }
	assert(descriptor[0].opcode == request.opcode and bytes:byte(3) + bytes:byte(4) * 256 == #bytes / 4)
	x.requests[#x.requests + 1] = request
	x.awaited[x.sequence] = request
	return x.sequence
end

local function take_request(x, sequence)
	local request = x.awaited[tonumber(sequence)]
	assert(request, "fixture: a request is polled to its end, or discarded, once")
	return request
end

local function poll_reply(x, _, sequence, reply_slot)
	local request = take_request(x, sequence)
	if x.pending_polls > 0 then x.pending_polls = x.pending_polls - 1 return 0 end
	x.awaited[request.sequence] = nil
	if request.void then return 1 end
	local bytes = x.raw_reply and x.raw_reply(request) or M.reply(request, answer(x, request))
	reply_slot[0] = Base.own(x, "reply", real.new("unsigned char[?]", #bytes + 1, bytes))
	return 1
end

local function install_native(x)
	local xkb11, xkb = x.xkb11, x.xkb
	local function define(library, name, default) library[name] = Base.port(x, name, default) end
	define(xkb11, "xcb_send_request64", function(...) return send_request(x, ...) end)
	define(xkb11, "xcb_poll_for_reply64", function(...) return poll_reply(x, ...) end)
	define(xkb11, "xcb_discard_reply64", function(_, sequence)
		x.awaited[take_request(x, sequence).sequence] = nil
	end)
	xkb11.xcb_connection_has_error = Base.port(x, "xcb_connection_has_error", function() return 0 end, true)
	define(xkb11, "xkb_x11_state_new_from_device", function(map, _, device)
		Base.owned(x, "keymap", map)
		return Base.own(x, "state", { device = device })
	end)
	define(xkb, "xkb_state_unref", function(state) Base.release(x, "state", state) end)
	define(xkb, "xkb_state_serialize_layout", function(state, component)
		Base.owned(x, "state", state)
		return component == 128 and x.state.group or 99
	end)
	define(xkb, "xkb_state_serialize_mods", function(state, component)
		Base.owned(x, "state", state)
		return ({ [1] = x.state.base_mods, [2] = x.state.latched_mods, [4] = x.state.locked_mods })[component]
	end)
	define(xkb, "xkb_keymap_mod_get_index", function(map, name)
		Base.owned(x, "keymap", map)
		return x.mod_indexes[name]
	end)
	x.ffi.C.strnlen = Base.port(x, "strnlen", function(pointer, limit)
		return math.min(#Base.owned(x, "text", pointer).text, limit)
	end)
end





-- ================================
-- ================================
-- ======= 3/ Writer double =======
-- ================================
-- ================================

--- Declares the writer whose kernel node is M.PATH.
local function install_writer(x)
	local function port(name, default) return Base.port(x, "writer." .. name, default, true) end
	x.kernel = {}
	x.writer = {
		owner_current = port("owner_current", function() return true end),
		acquire_path = port("acquire_path", function(path)
			if path ~= M.PATH then return nil, "nonmatch" end
			return Base.own(x, "node", { path = path }), "matched"
		end),
		current = port("current", function(node) return Base.owned(x, "node", node) == node end),
		retire = port("retire", function(node) Base.release(x, "node", node) return true end),
		closed = port("closed", function() return true end),
		close = port("close", function() return true end),
	}
	x.Writer = { kernel_source_ports = function(kernel) return kernel == x.kernel and x.writer or nil end }
	package.loaded[WRITER] = x.Writer
end

--- Runs a body against a probe whose server has an XInput keyboard of ours.
--- @param body function(probe, x)
--- @param options table|nil Options of the server double; libXi is declared.
function M.with(body, options)
	local restore = helpers.keep_loaded({ WRITER })
	local ok, failure = pcall(Base.with, options or { xi = true }, function(probe, x)
		x.requests, x.awaited, x.sequence, x.pending_polls = {}, {}, 65530, 0
		x.devices, x.nodes = default_devices(), { [M.OTHER] = M.OTHER_PATH, [M.SLAVE] = M.PATH }
		x.mod_indexes = { Shift = 0, Lock = 1 }
		x.atoms["Device Node"] = M.ATOM
		install_native(x)
		install_writer(x)
		body(probe, x)
	end)
	restore()
	if not ok then error(failure, 0) end
end

--- Runs a body with a receiving source already captured.
--- @param body function(ports, x, probe)
function M.captured(body)
	M.with(function(probe, x)
		local capability = probe.capture_receiving_source(x.kernel)
		body(assert(probe.receiving_source_ports(capability), "the receiving source is captured"), x, probe)
	end)
end

--- Drives a source until it answers something else than "not yet".
--- @return boolean verdict, number drives
function M.settle(ports)
	for drives = 1, 30 do
		local verdict = ports.drive()
		if verdict ~= nil then return verdict, drives end
	end
	error("fixture: the source never settled", 0)
end

--- Runs a body with a source that associated its device and its subscriptions.
--- @param body function(ports, x, probe)
function M.settled(body)
	M.captured(function(ports, x, probe)
		helpers.assert_eq(M.settle(ports), true)
		body(ports, x, probe)
	end)
end

return M
