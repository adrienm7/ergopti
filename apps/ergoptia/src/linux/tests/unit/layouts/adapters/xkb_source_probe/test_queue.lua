--- tests/unit/layouts/adapters/xkb_source_probe/test_queue.lua

--- ==============================================================================
--- MODULE: XKB Event Queue Of The X11 Source Probe
--- DESCRIPTION:
--- Each XKB notification ends the receipts it concerns, even when the state is
--- back to what it was. The queue is read to its end once, by one reader, and a
--- probe closed or broken in the middle keeps its display until that reader left.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")

local MAP = Fixture.keymap("us")

--- How far each generation moved, and how many keymaps were downloaded, when the
--- given events reach the next read.
local function moved(events)
	local result
	Fixture.with({}, function(probe, x)
		local before = probe.read_input_state(MAP, 2)
		for _, event in ipairs(events) do x.send(event) end
		local after = probe.read_input_state(MAP, 2)
		result = { after.generation - before.generation, after.locked_generation - before.locked_generation,
			after.input_generation - before.input_generation, x.count.xkb_x11_keymap_new_from_device - 1 }
		helpers.assert_eq(#x.queue, 0, "every event was read")
	end)
	return result
end

local function notification_cases()
	helpers.it("counts a notification for the generations it concerns", function()
		local cases = {
			{ "new keyboard", { kind = 0 }, { 1, 1, 1, 1 } }, { "new map", { kind = 1 }, { 1, 1, 1, 1 } },
			{ "effective group", { kind = 2, changed = 0x10 }, { 1, 0, 0, 0 } },
			{ "locked group", { kind = 2, changed = 0x80 }, { 1, 0, 0, 0 } },
			{ "locked modifiers", { kind = 2, changed = 0x8 }, { 0, 1, 1, 0 } },
			{ "effective modifiers", { kind = 2, changed = 0x1 }, { 0, 0, 1, 0 } },
			{ "depressed modifiers", { kind = 2, changed = 0x2 }, { 0, 0, 1, 0 } },
			{ "latched modifiers", { kind = 2, changed = 0x4 }, { 0, 0, 1, 0 } },
			{ "compatibility state", { kind = 2, changed = 0x100 }, { 0, 0, 0, 0 } },
			{ "another XKB event", { kind = 3, changed = 0xff }, { 0, 0, 0, 0 } },
			{ "another extension", { type = 86, kind = 1 }, { 0, 0, 0, 0 } },
			{ "a generic event without libXi", { type = 35, kind = 1 }, { 0, 0, 0, 0 } },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(moved({ case[2] }), case[3], case[1]) end
	end)

	helpers.it("reads every queued notification in one pass", function()
		helpers.assert_eq(moved({ { kind = 2, changed = 0x18 }, { kind = 2, changed = 0x10 }, { kind = 1 } }), { 3, 2, 2, 1 })
	end)

	helpers.it("keeps the notifications a synchronization brings", function()
		Fixture.with({}, function(probe, x)
			local receipt = probe.read(MAP, 2)
			x.send({ kind = 2, changed = 0x10 })
			probe.dump_keymap()
			probe.read(MAP, 2)
			helpers.assert_eq(receipt.observed_current(), false)
		end)
	end)
end

local function ownership_cases()
	helpers.it("lets nobody else read the queue meanwhile", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			local reason
			x.send({ kind = 2, changed = 0x10 })
			x.on.XNextEvent = function(default, ...)
				reason = select(2, probe.dump_keymap())
				return default(...)
			end
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_eq(reason, "native-queue-unavailable")
			helpers.assert_eq(x.count.XNextEvent, 1)
		end)
	end)

	helpers.it("keeps the display until the reader left when closed in the middle", function()
		for name, events_read in pairs({ XSync = 0, XPending = 0, XNextEvent = 1 }) do
			Fixture.with({}, function(probe, x)
				probe.read(MAP, 2)
				x.send({ kind = 1 })
				x.send({ kind = 1 })
				x.on[name] = function(default, ...)
					local answer = default(...)
					probe.close()
					helpers.assert_eq(x:leaks(), "context,display", "still in use")
					return answer
				end
				local text, reason = probe.dump_keymap()
				helpers.assert_nil(text)
				helpers.assert_eq(reason, "native-queue-owner-retired", name)
				helpers.assert_eq(x.count.XNextEvent or 0, events_read, name)
				helpers.assert_eq(x:leaks(), "", name)
			end)
		end
	end)

	helpers.it("stops when closed on the last event, or with none left", function()
		for _, name in ipairs({ "XSync", "XNextEvent" }) do
			Fixture.with({}, function(probe, x)
				probe.read(MAP, 2)
				if name == "XNextEvent" then x.send({ kind = 1 }) end
				x.on[name] = function(default, ...) probe.close() return default(...) end
				helpers.assert_eq(select(2, probe.dump_keymap()), "native-queue-owner-retired")
				helpers.assert_eq(x:leaks(), "")
			end)
		end
	end)

	helpers.it("stops when a bound function is replaced under it", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			local bound = x.x11.XNextEvent
			x.on.XPending = function() x.x11.XNextEvent = function() return 0 end return 1 end
			helpers.assert_eq(select(2, probe.dump_keymap()), "native-queue-owner-retired")
			helpers.assert_eq(x.count.XNextEvent, nil)
			x.x11.XNextEvent, x.on = bound, {}
			helpers.assert_eq(probe.read(MAP, 2).group, 0, "the reader left the queue usable")
		end)
	end)
end

local function failure_cases()
	helpers.it("reports a queue that throws, then reads it again", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			x.on.XSync = function() error("connection lost") end
			local text, reason = probe.dump_keymap()
			helpers.assert_nil(text)
			helpers.assert_eq(reason, "native-queue-observation-refused")
			helpers.assert_eq(probe.property_invalidation_view(),
				{ status = "refused", reason = "native-queue-observation-refused" })
			x.on = {}
			helpers.assert_eq(probe.dump_keymap(), MAP)
		end)
	end)

	helpers.it("keeps the closing as the last word when it throws after it", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			x.on.XSync = function() probe.close() error("connection lost") end
			helpers.assert_eq(select(2, probe.dump_keymap()), "native-queue-observation-refused")
			helpers.assert_true(probe.property_invalidation_view().status ~= "refused",
				"the failure belongs to a connection that is gone")
			helpers.assert_eq(x:leaks(), "")
		end)
	end)
end

helpers.describe("xkb source probe: notifications", notification_cases)
helpers.describe("xkb source probe: queue ownership", ownership_cases)
helpers.describe("xkb source probe: queue failure", failure_cases)
