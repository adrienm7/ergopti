--- tests/unit/layouts/adapters/xkb_source_probe/test_receiving_drive.lua

--- ==============================================================================
--- MODULE: Device Association Of The Receiving Source
--- DESCRIPTION:
--- The receiving source finds the one X11 keyboard whose kernel node is the
--- writer's own, then checks it a second time before trusting it. No match, two
--- matches, or a device that changed in between end it: typing for another
--- keyboard's layout would be worse than not using the source at all.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")

local HELD = "context,display"
local MASTER, SLAVE, OTHER = Receiving.MASTER, Receiving.SLAVE, Receiving.OTHER

--- Finds a device of the server by its id.
local function device(x, id)
	for _, item in ipairs(x.devices) do if item.id == id then return item end end
	error("fixture: no device " .. id, 0)
end

--- Settles a prepared source, then checks it holds nothing once retired.
--- @param held string|nil What a refused source still holds until then; by
---   default nothing, since a failed association gives its nodes back at once.
--- @return boolean verdict
local function verdict(prepare, label, held)
	local result
	Receiving.captured(function(ports, x, probe)
		prepare(x, ports, probe)
		result = Receiving.settle(ports)
		if result == false then helpers.assert_eq(x:leaks(), held or HELD, label) end
		x.on = {}
		helpers.assert_eq(ports.retire(), true, label)
		helpers.assert_eq(x:leaks(), HELD, label)
		helpers.assert_nil(next(x.awaited), label)
	end)
	return result
end

--- Row codes with one missing.
local function without(missing)
	local codes = {}
	for _, code in ipairs(Receiving.row_codes()) do if code ~= missing then codes[#codes + 1] = code end end
	return codes
end

local function selection_cases()
	helpers.it("asks each enabled keyboard for its node, one request a drive", function()
		Receiving.captured(function(ports, x)
			local count = 1
			for _ = 1, 6 do
				helpers.assert_nil(ports.drive())
				count = count + 1
				helpers.assert_eq(#x.requests, count)
			end
			helpers.assert_eq(ports.drive(), true)
			helpers.assert_eq(ports.drive(), true, "it stays associated")
			helpers.assert_eq(#x.requests, count, "and asks nothing more")
			helpers.assert_eq(x.count["writer.acquire_path"], 2)
		end)
	end)

	helpers.it("skips a disabled keyboard", function()
		Receiving.captured(function(ports, x)
			device(x, OTHER).enabled = 0
			helpers.assert_eq(Receiving.settle(ports), true)
			helpers.assert_eq(x.count["writer.acquire_path"], 1)
		end)
	end)

	helpers.it("accepts a device up to the highest XKB id", function()
		helpers.assert_eq(verdict(function(x)
			local ours = device(x, SLAVE)
			ours.id, ours.classes = 127, { Receiving.key_class(127, Receiving.row_codes()) }
			x.nodes[127] = Receiving.PATH
		end), true)
		helpers.assert_eq(verdict(function(x)
			device(x, SLAVE).attachment, device(x, MASTER).id = 127, 127
		end), true)
	end)
end

local function unusable_cases()
	helpers.it("ends without exactly one usable keyboard of ours", function()
		local cases = {
			none = function(x) x.nodes[SLAVE] = nil end,
			disabled = function(x) device(x, SLAVE).enabled = 0 end,
			two = function(x) x.nodes[OTHER] = Receiving.PATH end,
			two_past_xkb = function(x)
				device(x, OTHER).id = 300
				x.nodes[300] = Receiving.PATH
			end,
			past_xkb = function(x)
				local ours = device(x, SLAVE)
				ours.id, ours.classes = 128, { Receiving.key_class(128, Receiving.row_codes()) }
				x.nodes[128] = Receiving.PATH
			end,
			master_past_xkb = function(x) device(x, SLAVE).attachment, device(x, MASTER).id = 128, 128 end,
			no_master = function(x) device(x, SLAVE).attachment = 9 end,
			disabled_master = function(x) device(x, MASTER).enabled = 0 end,
			pointer_master = function(x) device(x, SLAVE).attachment = 2 end,
			no_keys = function(x) device(x, SLAVE).classes = nil end,
			keys_of_another = function(x)
				device(x, SLAVE).classes = { Receiving.key_class(OTHER, Receiving.row_codes()) }
			end,
		}
		for code = 10, 19 do
			cases["no key " .. code] = function(x) device(x, SLAVE).classes = { Receiving.key_class(SLAVE, without(code)) } end
		end
		for name, prepare in pairs(cases) do helpers.assert_eq(verdict(prepare, name), false, name) end
	end)

	helpers.it("ends when the writer cannot tell whether a node is its own", function()
		local cases = {
			unresolved = function() return nil, "unresolved" end, silent = function() return nil end,
			throwing = function() error("native failure") end,
		}
		for name, acquire in pairs(cases) do
			helpers.assert_eq(verdict(function(x) x.on["writer.acquire_path"] = acquire end, name), false, name)
		end
	end)

	helpers.it("ends when any node is undecided, even after a match elsewhere", function()
		helpers.assert_eq(verdict(function(x)
			x.on["writer.acquire_path"] = function(default, path)
				if path == Receiving.OTHER_PATH then return nil, "unresolved" end
				return default(path)
			end
		end), false)
	end)

	helpers.it("shows the writer no keyboard without a node", function()
		Receiving.captured(function(ports, x)
			x.nodes[OTHER] = nil
			helpers.assert_eq(Receiving.settle(ports), true)
			helpers.assert_eq(x.count["writer.acquire_path"], 1)
		end)
	end)

	helpers.it("gives back a node acquired under another disposition", function()
		helpers.assert_eq(verdict(function(x)
			x.on["writer.acquire_path"] = function(default, path)
				local node, disposition = default(path)
				return node, node and "ambiguous" or disposition
			end
		end), false)
	end)
end

--- Changes the server once the node of our keyboard was acquired.
local function after_match(change)
	return function(x, ports, probe)
		x.on["writer.acquire_path"] = function(default, path)
			local node, disposition = default(path)
			if node then change(x, ports, probe) end
			return node, disposition
		end
	end
end

local function verification_cases()
	helpers.it("ends when the keyboard is another one the second time", function()
		local cases = {
			gone = function(x) table.remove(x.devices) end,
			use = function(x) device(x, SLAVE).use = 5 end,
			attachment = function(x) device(x, SLAVE).attachment = 9 end,
			disabled = function(x) device(x, SLAVE).enabled = 0 end,
			fewer_keys = function(x) device(x, SLAVE).classes = { Receiving.key_class(SLAVE, without(38)) } end,
			more_keys = function(x)
				local codes = Receiving.row_codes()
				codes[#codes + 1] = 39
				device(x, SLAVE).classes = { Receiving.key_class(SLAVE, codes) }
			end,
			no_keys = function(x) device(x, SLAVE).classes = nil end,
			another_node = function(x) x.nodes[SLAVE] = "/dev/input/event8" end,
			no_node = function(x) x.nodes[SLAVE] = nil end,
			node_retired = function(x) x.on["writer.current"] = function() return false end end,
			node_unknown = function(x) x.on["writer.current"] = function() error("native failure") end end,
		}
		for name, change in pairs(cases) do helpers.assert_eq(verdict(after_match(change), name), false, name) end
	end)

	helpers.it("ends when the server answers for another device", function()
		local cases = {
			renumbered = function(devices) devices[1].id = 14 end,
			two = function(devices) devices[2] = { id = 14, use = 4, attachment = MASTER } end,
		}
		for name, change in pairs(cases) do
			helpers.assert_eq(verdict(function(x)
				x.raw_reply = function(request)
					if request.opcode ~= 48 or request.bytes:byte(5) == 0 then return nil end
					local copy = {}
					for field, value in pairs(device(x, SLAVE)) do copy[field] = value end
					local devices = { copy }
					change(devices)
					return Receiving.reply(request, Receiving.devices(devices))
				end
			end, name), false, name)
		end
	end)

	helpers.it("ends when a request is refused at any step", function()
		for rank = 2, 7 do
			helpers.assert_eq(verdict(function(x)
				x.on.xcb_send_request64 = function(default, ...)
					if x.count.xcb_send_request64 == rank then return 0 end
					return default(...)
				end
				-- From the sixth on, the association holds and a subscription is refused.
			end, rank, rank > 5 and HELD .. ",node" or nil), false, rank)
		end
	end)
end

local function same_drive_cases()
	helpers.it("ends in the very drive that learns there is nothing to find", function()
		Receiving.captured(function(ports, x)
			x.devices = {}
			helpers.assert_eq(ports.drive(), false)
		end)
	end)

	helpers.it("answers no while its queue cannot be read, then goes on", function()
		Receiving.settled(function(ports, x)
			x.on.XSync = function() error("connection lost") end
			helpers.assert_eq(ports.drive(), false)
			x.on = {}
			helpers.assert_eq(ports.drive(), true)
		end)
	end)
end

local function reentrancy_cases()
	helpers.it("refuses a drive made during another, which goes on", function()
		Receiving.captured(function(ports, x)
			local nested
			x.on["writer.acquire_path"] = function(default, path)
				if nested == nil then nested = ports.drive() end
				return default(path)
			end
			helpers.assert_eq(Receiving.settle(ports), true)
			helpers.assert_eq(nested, false)
		end)
	end)

	helpers.it("postpones a retirement asked for during a drive", function()
		local nested
		helpers.assert_eq(verdict(after_match(function(_, ports) nested = ports.retire() end)), false)
		helpers.assert_eq(nested, false)
	end)

	helpers.it("postpones a retirement asked for during a poll", function()
		local nested
		helpers.assert_eq(verdict(function(x, ports)
			x.on.free = function(default, pointer)
				nested = ports.retire()
				return default(pointer)
			end
		end), false)
		helpers.assert_eq(nested, false)
	end)
end

local function subscription_cases()
	helpers.it("waits for the server to confirm each subscription", function()
		Receiving.captured(function(ports, x)
			for _ = 1, 5 do ports.drive() end
			for expected = 6, 7 do
				x.pending_polls = 2
				for _ = 1, 2 do helpers.assert_nil(ports.drive()) end
				helpers.assert_eq(#x.requests, expected)
				helpers.assert_eq(ports.input_allowed(Receiving.OTHER_PATH), false, "not before the last one")
				if expected == 6 then helpers.assert_nil(ports.drive()) end
			end
			helpers.assert_eq(ports.drive(), true)
			helpers.assert_eq(ports.input_allowed(Receiving.OTHER_PATH), true)
		end)
	end)

	helpers.it("ends when a subscription is refused", function()
		helpers.assert_eq(verdict(function(x)
			x.on.xcb_poll_for_reply64 = function(default, xcb, sequence, ...)
				if x.awaited[tonumber(sequence)].void then return 2 end
				return default(xcb, sequence, ...)
			end
		end, "subscription", HELD .. ",node"), false)
	end)
end

local function input_cases()
	helpers.it("lets in any kernel node but the writer's own", function()
		Receiving.settled(function(ports)
			for _, path in ipairs({ "/dev/input/event0", "/dev/input/event4", "/dev/input/event70" }) do
				helpers.assert_eq(ports.input_allowed(path), true, path)
			end
			helpers.assert_eq(ports.input_allowed(Receiving.PATH), false)
		end)
	end)

	helpers.it("lets in no other spelling of a node", function()
		Receiving.settled(function(ports)
			local refused = { "/dev/input/event07", "/dev/input/event00", "/dev/input/event", "/dev/input/event4 ", "/dev/input/mouse0",
				"x/dev/input/event4", "/dev/input/by-id/usb-kbd", "", 4, "/dev/input/event" .. ("1"):rep(1009) }
			for index, path in ipairs(refused) do helpers.assert_eq(ports.input_allowed(path), false, index) end
			helpers.assert_eq(ports.input_allowed(nil), false)
			helpers.assert_eq(ports.input_allowed("/dev/input/event" .. ("1"):rep(1008)), true, "1024 bytes")
		end)
	end)

	helpers.it("lets in nothing once retired", function()
		Receiving.settled(function(ports)
			ports.retire()
			helpers.assert_eq(ports.input_allowed(Receiving.OTHER_PATH), false)
			helpers.assert_eq(ports.drive(), false)
		end)
	end)

	helpers.it("lets in nothing when its node ended", function()
		Receiving.settled(function(ports, x)
			x.on["writer.current"] = function() return false end
			helpers.assert_eq(ports.input_allowed(Receiving.OTHER_PATH), false)
		end)
	end)
end

helpers.describe("xkb receiving source: device selection", selection_cases)
helpers.describe("xkb receiving source: no usable device", unusable_cases)
helpers.describe("xkb receiving source: second look", verification_cases)
helpers.describe("xkb receiving source: the drive that ends it", same_drive_cases)
helpers.describe("xkb receiving source: association reentrancy", reentrancy_cases)
helpers.describe("xkb receiving source: subscriptions", subscription_cases)
helpers.describe("xkb receiving source: allowed input", input_cases)
