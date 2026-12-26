--- tests/unit/layouts/adapters/xkb_source_probe/test_receiving_map.lua

--- ==============================================================================
--- MODULE: Keymap Inspection Of The Receiving Source
--- DESCRIPTION:
--- An inspection lends the keymap and state of the receiving keyboard to one
--- callback. Both the keyboard and its master must hold the acknowledged keymap,
--- the state must not move meanwhile, and every native object is released before
--- the result is returned.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Base = require("tests.support.layouts.adapters.xkb_source_probe_fixture")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")

local MAP, OTHER = Receiving.MAP, Base.keymap("fr")
local MASTER, SLAVE = Receiving.MASTER, Receiving.SLAVE
local HELD = "context,display,node"

--- Inspects a prepared source with a callback that counts its calls.
--- @return any result, number calls
local function inspected(prepare, map, groups)
	local result, calls = nil, 0
	Receiving.settled(function(ports, x, probe)
		prepare(x, ports, probe)
		result = ports.inspect(map or MAP, groups or 2, function() calls = calls + 1 return "value" end)
		helpers.assert_eq(x:leaks(), HELD, "the maps, texts and state are released")
		x.on, x.device_maps, x.mod_indexes = {}, nil, { Shift = 0, Lock = 1 }
		helpers.assert_eq(ports.inspect(MAP, 2, function() return "again" end), "again", "a refusal ends nothing")
	end)
	return result, calls
end

local function scope_cases()
	helpers.it("lends the master's map and its whole modifier state", function()
		Receiving.settled(function(ports, x)
			x.state = { group = 1, mods = 0, base_mods = 1, latched_mods = 4, locked_mods = 18 }
			x.mod_indexes = { Shift = 2, Lock = 4 }
			local lent
			local result = ports.inspect(MAP, 2, function(scope, current)
				lent = { scope = scope, map = scope.keymap.text, state = scope.state.device, current = current() }
				helpers.assert_true(x:leaks():find("state", 1, true) ~= nil, "alive during the call")
				return "value"
			end)
			helpers.assert_eq(result, "value")
			helpers.assert_eq({ lent.map, lent.state, lent.current }, { MAP, MASTER, true })
			lent.scope.keymap, lent.scope.state = nil, nil
			helpers.assert_eq(lent.scope, { group = 1, raw_map = MAP:gsub('name%[1%]="us"', 'name[1]=""'), depressed = 1,
				latched = 4, locked = 18, shift_mask = 4, caps = true, device = SLAVE, attachment = MASTER })
			helpers.assert_eq(x:leaks(), HELD)
		end)
	end)

	helpers.it("reads Caps Lock from the bit the map gives it", function()
		for _, case in ipairs({ { 1, 0, false }, { 1, 2, true }, { 1, 1, false }, { 1, 4, false }, { 1, 8, false }, { 1, 6, true }, { 0, 1, true }, { 3, 15, true },
			{ 3, 7, false }, { 31, 2147483648, true }, { 31, 2147483647, false } }) do
			Receiving.settled(function(ports, x)
				x.mod_indexes.Lock, x.state = case[1], { group = 0, base_mods = 0, latched_mods = 0, locked_mods = case[2] }
				-- The core state is one byte wide; only this state is read past it.
				x.on.XkbGetState = function() return 1 end
				local caps
				ports.inspect(MAP, 1, function(scope) caps = scope.caps return true end)
				helpers.assert_eq(caps, case[3], case[1] .. "/" .. case[2])
			end)
		end
	end)

	helpers.it("accepts a map that differs only by what the codec drops", function()
		helpers.assert_eq(inspected(function(x)
			x.device_maps = { [SLAVE] = Base.keymap("us", Base.UNREFERENCED) }
		end), "value")
		helpers.assert_eq(inspected(function() end, Base.keymap("us", Base.UNREFERENCED)), "value")
	end)

	helpers.it("ends the lease with the call", function()
		Receiving.settled(function(ports)
			local lease
			ports.inspect(MAP, 2, function(_, current) lease = current return true end)
			helpers.assert_eq(lease(), false)
			ports.inspect(MAP, 2, function(_, current)
				helpers.assert_eq(lease(), false, "a later call does not renew it")
				return current()
			end)
			helpers.assert_eq(ports.inspect(MAP, 2, function(_, current) return current() end), true)
		end)
	end)
end

local function refusal_cases()
	helpers.it("reads nothing for a badly formed question", function()
		Receiving.settled(function(ports, x)
			local receive = function() return "value" end
			x.calls = {}
			for index, case in ipairs({ { 5, 1, receive }, { "", 1, receive }, { MAP, 0, receive }, { MAP, 256, receive },
				{ MAP, 1.5, receive }, { MAP, -1, receive }, { MAP, "1", receive }, { MAP, 1, "receive" } }) do
				helpers.assert_nil(ports.inspect(case[1], case[2], case[3]), index)
			end
			for _, name in ipairs(x.calls) do helpers.assert_true(name ~= "xkb_x11_keymap_new_from_device") end
			helpers.assert_eq(ports.inspect(MAP, 255, receive), "value")
		end)
	end)

	helpers.it("lends nothing before the server confirmed the subscriptions", function()
		Receiving.captured(function(ports)
			for _ = 1, 5 do ports.drive() end
			helpers.assert_nil(ports.inspect(MAP, 2, function() return "value" end))
			helpers.assert_eq(Receiving.settle(ports), true)
			helpers.assert_eq(ports.inspect(MAP, 2, function() return "value" end), "value")
		end)
	end)

	helpers.it("lends nothing unless both keyboards hold the acknowledged map", function()
		local cases = {
			keyboard = function(x) x.device_maps = { [SLAVE] = OTHER } end,
			master = function(x) x.device_maps = { [MASTER] = OTHER } end,
			both = function(x) x.device_maps = { [SLAVE] = OTHER, [MASTER] = OTHER } end,
			unparsable = function(x) x.device_maps = { [SLAVE] = "unparsable" } end,
			core = function(x) x.on.xkb_x11_get_core_keyboard_device_id = function() return 5 end end,
		}
		for name, prepare in pairs(cases) do
			helpers.assert_eq({ inspected(prepare) }, { nil, 0 }, name)
		end
		for _, map in ipairs({ OTHER, "unparsable", "no key codes" }) do
			helpers.assert_eq({ inspected(function() end, map) }, { nil, 0 }, map)
		end
	end)

	helpers.it("lends nothing when an object is refused", function()
		for name, ranks in pairs({ xkb_x11_keymap_new_from_device = 2, xkb_keymap_get_as_string = 5,
			xkb_keymap_new_from_string = 3, xkb_x11_state_new_from_device = 1 }) do
			for rank = 1, ranks do
				helpers.assert_eq({ inspected(function(x)
					local first = x.count[name] or 0
					x.on[name] = function(default, ...)
						if x.count[name] == first + rank then return nil end
						return default(...)
					end
				end) }, { nil, 0 }, name .. " " .. rank)
			end
		end
	end)

	helpers.it("reads a text of one mebibyte and no longer or empty one", function()
		local size = 1048576
		for _, case in ipairs({ { size, "value" }, { size + 1 }, { 0 } }) do
			local limit
			local result = inspected(function(x)
				x.on.strnlen = function(_, _, asked) limit = asked return case[1] end
			end)
			helpers.assert_eq(result, case[2], case[1])
			helpers.assert_eq(limit, size + 1)
		end
	end)
end

local function bound_cases()
	helpers.it("lends nothing for a state outside its bounds", function()
		local wide = 4294967295
		local cases = {
			{ "xkb_state_serialize_layout", 1, "value" }, { "xkb_state_serialize_layout", 2 },
			{ "xkb_state_serialize_mods", wide, "value" }, { "xkb_state_serialize_mods", wide + 1 },
			{ "xkb_state_serialize_mods", -1 }, { "xkb_state_serialize_mods", 0.5 },
			{ "xkb_keymap_mod_get_index", 31, "value" }, { "xkb_keymap_mod_get_index", 32 }, { "xkb_keymap_mod_get_index", wide },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(inspected(function(x) x.on[case[1]] = function() return case[2] end end), case[3], index)
		end
		for _, component in ipairs({ 1, 2, 4 }) do
			helpers.assert_nil(inspected(function(x)
				x.on.xkb_state_serialize_mods = function(default, state, asked)
					return asked == component and wide + 1 or default(state, asked)
				end
			end), "component " .. component)
		end
		for _, name in ipairs({ "Shift", "Lock" }) do
			helpers.assert_nil(inspected(function(x) x.mod_indexes[name] = 32 end), name)
		end
	end)
end

local function race_cases()
	helpers.it("returns nothing when the keyboard moved during the call", function()
		local cases = {
			modifiers = { kind = 2, changed = 0x1 }, group = { kind = 2, changed = 0x10 }, map = { kind = 1 },
			device = { cookie = true, evtype = 1 },
		}
		for name, event in pairs(cases) do
			Receiving.settled(function(ports, x, probe)
				helpers.assert_nil(ports.inspect(MAP, 2, function() x.send(event) return "value" end), name)
				helpers.assert_nil(ports.inspect(MAP, 2, function(_, current)
					x.send(event)
					probe.read(MAP, 2)
					helpers.assert_eq(current(), false, name)
					return "value"
				end), name)
				helpers.assert_eq(x:leaks(), HELD, name)
			end)
		end
	end)

	helpers.it("lends nothing when a native function is replaced", function()
		local functions = { xkb11 = { "xkb_x11_keymap_new_from_device", "xkb_x11_state_new_from_device",
			"xkb_x11_get_core_keyboard_device_id" }, xkb = { "xkb_keymap_unref", "xkb_state_unref", "xkb_keymap_get_as_string",
			"xkb_keymap_new_from_string", "xkb_keymap_mod_get_index", "xkb_state_serialize_mods", "xkb_state_serialize_layout" } }
		for library, names in pairs(functions) do
			for _, name in ipairs(names) do
				Receiving.settled(function(ports, x)
					local original = x[library][name]
					x[library][name] = function(...) return original(...) end
					helpers.assert_eq(ports.current(), false, name)
					helpers.assert_eq(ports.drive(), false, name)
					helpers.assert_nil(ports.inspect(MAP, 2, function() return "value" end), name)
				end)
			end
		end
	end)

	helpers.it("refuses an inspection made during another", function()
		Receiving.settled(function(ports)
			local calls = 0
			local function receive() calls = calls + 1 return "value" end
			local result = ports.inspect(MAP, 2, function()
				helpers.assert_nil(ports.inspect(MAP, 2, receive))
				return "outer"
			end)
			helpers.assert_eq({ result, calls }, { "outer", 0 })
			helpers.assert_eq(ports.inspect(MAP, 2, receive), "value", "and allows the next one")
		end)
	end)

	helpers.it("releases everything when the callback throws", function()
		Receiving.settled(function(ports, x)
			helpers.assert_nil(ports.inspect(MAP, 2, function() error("consumer failure") end))
			helpers.assert_eq(x:leaks(), HELD)
			helpers.assert_eq(ports.inspect(MAP, 2, function() return "value" end), "value")
		end)
	end)
end

--- Inspects while the writer leaves inside the nth call of a native function from now.
--- @return number received How often the callback ran, table count The calls by name.
local function left_during(name, rank)
	local received, count = 0, nil
	Receiving.settled(function(ports, x)
		local first = x.count[name] or 0
		x.count.xkb_x11_get_core_keyboard_device_id = 0
		x.on[name] = function(default, ...)
			if x.count[name] == first + rank then x.on["writer.current"] = function() return false end end
			return default(...)
		end
		helpers.assert_nil(ports.inspect(MAP, 2, function() received = received + 1 return "value" end), name)
		count = { core = x.count.xkb_x11_get_core_keyboard_device_id, maps = x.count.xkb_x11_keymap_new_from_device or 0 }
	end)
	return received, count
end

local function departure_cases()
	helpers.it("asks the server for nothing more once the writer left", function()
		-- The first synchronization is the drive's, the second the inspection's own.
		local received, count = left_during("XSync", 2)
		helpers.assert_eq({ received, count.core, count.maps }, { 0, 0, 0 })
		received, count = left_during("xkb_x11_keymap_new_from_device", 1)
		helpers.assert_eq({ received, count.core, count.maps }, { 0, 1, 1 })
		helpers.assert_eq((left_during("xkb_keymap_mod_get_index", 2)), 0, "nothing is lent")
	end)

	helpers.it("lends nothing when its own queue reading fails, and can be asked again", function()
		Receiving.settled(function(ports, x)
			local first, received = x.count.XSync, 0
			x.on.XSync = function(default, ...)
				if x.count.XSync == first + 2 then error("connection lost") end
				return default(...)
			end
			helpers.assert_nil(ports.inspect(MAP, 2, function() received = received + 1 return "value" end))
			helpers.assert_eq(received, 0)
			helpers.assert_eq(ports.inspect(MAP, 2, function() return "value" end), "value")
		end)
	end)

	helpers.it("releases nothing for an object whose creation is unknown", function()
		Receiving.settled(function(ports, x)
			x.on.xkb_x11_keymap_new_from_device = function() error("native failure") end
			local released = x.count.xkb_keymap_unref or 0
			helpers.assert_nil(ports.inspect(MAP, 2, function() return "value" end))
			helpers.assert_eq(x.count.xkb_keymap_unref or 0, released)
		end)
	end)
end

local function custody_cases()
	helpers.it("inspects nothing more once an object is unresolved", function()
		local throws = function() error("native failure") end
		local cases = {}
		for _, name in ipairs({ "xkb_x11_keymap_new_from_device", "xkb_x11_state_new_from_device", "xkb_keymap_new_from_string",
			"xkb_keymap_unref", "xkb_state_unref", "free" }) do
			cases[name] = { name, throws }
		end
		for _, name in ipairs({ "xkb_keymap_unref", "xkb_state_unref", "free" }) do
			cases[name .. " answering"] = { name, function() return 1 end }
		end
		for label, case in pairs(cases) do
			Receiving.settled(function(ports, x, probe)
				local before = x.count[case[1]] or 0
				x.on[case[1]] = case[2]
				helpers.assert_nil(ports.inspect(MAP, 2, function() return "value" end), label)
				helpers.assert_true((x.count[case[1]] or 0) > before, label)
				x.on = {}
				helpers.assert_nil(ports.inspect(MAP, 2, function() return "value" end), label)
				helpers.assert_eq(ports.current(), false, label)
				probe.close()
				helpers.assert_eq(x.count.XCloseDisplay, nil, label)
			end)
		end
	end)

	helpers.it("lets the display close after its inspections", function()
		Receiving.settled(function(ports, x, probe)
			for _ = 1, 2 do ports.inspect(MAP, 2, function() return "value" end) end
			probe.close()
			helpers.assert_eq(x:leaks(), "")
		end)
	end)

	helpers.it("still releases the rest when one release fails", function()
		Receiving.settled(function(ports, x)
			x.on.xkb_state_unref = function() error("native failure") end
			ports.inspect(MAP, 2, function() return "value" end)
			helpers.assert_eq(x:leaks(), HELD .. ",state")
		end)
	end)
end

helpers.describe("xkb receiving map: scope", scope_cases)
helpers.describe("xkb receiving map: refusals", refusal_cases)
helpers.describe("xkb receiving map: state bounds", bound_cases)
helpers.describe("xkb receiving map: races", race_cases)
helpers.describe("xkb receiving map: departure", departure_cases)
helpers.describe("xkb receiving map: custody", custody_cases)
