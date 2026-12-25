--- tests/unit/layouts/adapters/xkb_source_probe/test_receipts.lua

--- ==============================================================================
--- MODULE: Keymap And State Receipts Of The X11 Source Probe
--- DESCRIPTION:
--- A receipt says which group and modifiers the server has under the keymap the
--- caller loaded. It is refused as soon as the server's keymap is another one or
--- anything moved while it was read, and it stops being current as soon as a
--- later read sees a change it covers.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")

local MAP, OTHER = Fixture.keymap("us"), Fixture.keymap("fr", "\tkey <AC01> { [ q ] };\n")
local READS = { "read", "read_locked", "read_input_state" }

--- The refusal of a call, which must return nothing else.
local function refused(call, ...)
	local receipt, reason = call(...)
	helpers.assert_nil(receipt)
	return reason
end

--- A receipt without its closure, for a whole comparison.
local function facts(receipt)
	local copy = {}
	for name, value in pairs(receipt) do if name ~= "observed_current" then copy[name] = value end end
	return copy
end

local function content_cases()
	helpers.it("reports the group and exactly the modifiers each reading asks for", function()
		Fixture.with({}, function(probe, x)
			x.state = { group = 1, mods = 11, base_mods = 1, latched_mods = 8, locked_mods = 2 }
			-- The generations count the opening, then the first keymap or state seen.
			helpers.assert_eq(facts(probe.read(MAP, 2)), { group = 1, generation = 2, backend = "x11" })
			helpers.assert_eq(facts(probe.read_locked(MAP, 2)),
				{ group = 1, generation = 2, backend = "x11", locked_mods = 2, locked_generation = 2 })
			helpers.assert_eq(facts(probe.read_input_state(MAP, 2)), { group = 1, generation = 2, backend = "x11",
				mods = 11, base_mods = 1, latched_mods = 8, locked_mods = 2, locked_generation = 2, input_generation = 2 })
		end)
	end)

	helpers.it("counts each change of the state it sees, and only that change", function()
		Fixture.with({}, function(probe, x)
			local cases = {
				{ "group", 1, { 3, 2, 2 } }, { "locked_mods", 2, { 3, 3, 3 } }, { "mods", 4, { 3, 3, 4 } },
				{ "base_mods", 4, { 3, 3, 5 } }, { "latched_mods", 1, { 3, 3, 6 } }, { "group", 1, { 3, 3, 6 } },
			}
			probe.read(MAP, 2)
			for _, case in ipairs(cases) do
				x.state[case[1]] = case[2]
				local receipt = probe.read_input_state(MAP, 2)
				helpers.assert_eq({ receipt.generation, receipt.locked_generation, receipt.input_generation }, case[3], case[1])
			end
		end)
	end)

	helpers.it("refuses a group the loaded keymap does not have", function()
		Fixture.with({}, function(probe, x)
			x.state.group = 1
			helpers.assert_eq(refused(probe.read, MAP, 1), "native-group-outside-keymap")
			helpers.assert_eq(probe.read(MAP, 2).group, 1)
			x.state.group = 2
			helpers.assert_eq(refused(probe.read, MAP, 2), "native-group-outside-keymap")
		end)
	end)

	helpers.it("rejects a caller that names no keymap or no group count", function()
		Fixture.with({}, function(probe, x)
			for _, arguments in ipairs({ { "", 1 }, { 5, 1 }, { MAP, 0 }, { MAP, 1.5 }, { MAP, "2" }, { MAP } }) do
				helpers.assert_throws(function() probe.read(arguments[1], arguments[2]) end)
			end
			helpers.assert_eq(#x.opened, 0)
		end)
	end)
end

local function identity_cases()
	helpers.it("acknowledges a keymap that differs only by what the codec drops", function()
		Fixture.with({}, function(probe, x)
			x.keymap = Fixture.keymap("us", Fixture.UNREFERENCED)
			helpers.assert_eq(probe.read(MAP, 1).group, 0)
			x.replace_keymap(MAP)
			helpers.assert_eq(probe.read(Fixture.keymap("us", Fixture.UNREFERENCED), 1).group, 0)
		end)
	end)

	helpers.it("refuses any other keymap, then follows the server to it", function()
		Fixture.with({}, function(probe, x)
			helpers.assert_eq(refused(probe.read, OTHER, 1), "native-keymap-unacknowledged")
			local before = probe.read(MAP, 1).generation
			x.replace_keymap(OTHER)
			helpers.assert_eq(refused(probe.read, MAP, 1), "native-keymap-unacknowledged")
			-- The notification and the new text are one change each.
			helpers.assert_eq(probe.read(OTHER, 1).generation, before + 2)
		end)
	end)

	helpers.it("refuses a keymap the codec cannot parse or serialize, on either side", function()
		local reason = "native-keymap-canonicalization-refused"
		Fixture.with({}, function(probe, x)
			x.keymap = "unparsable"
			helpers.assert_eq(refused(probe.read, MAP, 1), reason)
			x.replace_keymap(MAP)
			helpers.assert_eq(refused(probe.read, "unparsable", 1), reason)
			helpers.assert_eq(refused(probe.read, "a map without key codes", 1), reason)
			x.on.xkb_keymap_get_as_string = function() return nil end
			helpers.assert_eq(refused(probe.read, OTHER, 1), reason)
			helpers.assert_eq(x:leaks(), "context,display", "refused maps are released")
		end)
	end)
end

local OPENING = 7
local FIRST_READ = { "XSync", "XPending", "XkbGetState", "xkb_x11_get_core_keyboard_device_id",
	"xkb_x11_keymap_new_from_device", "xkb_keymap_get_as_string", "free", "xkb_keymap_unref", "XkbGetState",
	"xkb_keymap_new_from_string", "xkb_keymap_get_as_string", "free", "xkb_keymap_unref", "XSync", "XPending",
	"xkb_keymap_new_from_string", "xkb_keymap_get_as_string", "free", "xkb_keymap_unref" }

local function cost_cases()
	helpers.it("downloads the keymap once, then pays one round trip a read", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			for index, name in ipairs(FIRST_READ) do helpers.assert_eq(x.calls[OPENING + index], name, index) end
			helpers.assert_eq(#x.calls, OPENING + #FIRST_READ)
			x.calls = {}
			for _, name in ipairs(READS) do probe[name](MAP, 2) end
			helpers.assert_eq(x.calls, { "XkbGetState", "XPending", "XkbGetState", "XPending", "XkbGetState", "XPending" })
		end)
	end)

	helpers.it("downloads again after a keymap notification, not after a group one", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			x.change_state({ group = 1 }, 0x10)
			helpers.assert_eq(probe.read(MAP, 2).group, 1)
			helpers.assert_eq(x.count.xkb_x11_keymap_new_from_device, 1)
			x.send({ kind = 0 })
			helpers.assert_eq(probe.read(MAP, 2).group, 1)
			helpers.assert_eq(x.count.xkb_x11_keymap_new_from_device, 2)
		end)
	end)

	helpers.it("keeps nothing of a closed connection", function()
		Fixture.with({}, function(probe, x)
			local first = probe.read(MAP, 2)
			probe.close()
			x.keymap = OTHER
			helpers.assert_eq(refused(probe.read, MAP, 2), "native-keymap-unacknowledged")
			helpers.assert_eq(probe.read(OTHER, 2).group, 0)
			helpers.assert_eq(first.observed_current(), false)
		end)
	end)
end

local function unavailable_cases()
	helpers.it("needs an X11 display, and lets go of one that went away", function()
		Fixture.with({}, function(probe, x)
			for _, call in ipairs({ probe.read, probe.dump_keymap }) do
				for _, name in ipairs({ "", false }) do
					x.display_name = name
					helpers.assert_eq(refused(call, MAP, 1), "native-display-unavailable")
				end
				x.display_name, x.wayland = ":7", true
				helpers.assert_eq(refused(call, MAP, 1), "native-wayland-seat-unqualified")
				x.wayland = false
			end
			helpers.assert_eq(#x.opened, 0)
			probe.read(MAP, 1)
			x.display_name = nil
			helpers.assert_eq(refused(probe.read, MAP, 1), "native-display-unavailable")
			helpers.assert_eq(x:leaks(), "")
		end)
	end)

	helpers.it("names what the server did not answer, and keeps no map of it", function()
		local cases = {
			{ "xkb_x11_get_core_keyboard_device_id", -1, "native-keyboard-unavailable" },
			{ "xkb_x11_keymap_new_from_device", nil, "native-keymap-unavailable" },
			{ "xkb_keymap_get_as_string", nil, "native-keymap-identity-unavailable" },
			{ "XkbGetState", 1, "native-group-unavailable" },
		}
		for _, case in ipairs(cases) do
			Fixture.with({}, function(probe, x)
				x.on[case[1]] = function() return case[2] end
				helpers.assert_eq(refused(probe.read, MAP, 1), case[3])
				helpers.assert_eq(x:leaks(), "context,display", case[1])
			end)
		end
	end)

	helpers.it("names a group race before a keymap it could not serialize", function()
		Fixture.with({}, function(probe, x)
			x.on.xkb_keymap_get_as_string = function() x.state.group = 1 return nil end
			helpers.assert_eq(refused(probe.read, MAP, 2), "native-group-raced")
		end)
	end)

	helpers.it("needs both state answers around a download and the one after it", function()
		for _, failing in ipairs({ 2, 3 }) do
			Fixture.with({}, function(probe, x)
				x.on.XkbGetState = function(default, ...)
					if x.count.XkbGetState == failing then return 1 end
					return default(...)
				end
				if failing == 3 then probe.read(MAP, 1) end
				helpers.assert_eq(refused(probe.read, MAP, 1), "native-group-unavailable")
			end)
		end
	end)

	helpers.it("accepts zero as the core keyboard's device", function()
		Fixture.with({}, function(probe, x)
			x.device_maps = { [0] = MAP, [3] = OTHER }
			x.on.xkb_x11_get_core_keyboard_device_id = function() return 0 end
			helpers.assert_eq(probe.read(MAP, 1).group, 0)
		end)
	end)
end

--- Runs an action right after the state answer of a given rank.
local function after_state(x, rank, action)
	x.on.XkbGetState = function(default, ...)
		local status = default(...)
		if x.count.XkbGetState == rank then action() end
		return status
	end
end

local function race_cases()
	helpers.it("refuses a state that differs before and after the download", function()
		local input, locked = "native-input-modifiers-raced", "native-locked-modifiers-raced"
		local cases = {
			group = { "native-group-raced", "native-group-raced", "native-group-raced" },
			mods = { false, false, input }, base_mods = { false, false, input }, latched_mods = { false, false, input },
			locked_mods = { false, locked, locked },
		}
		for field, reasons in pairs(cases) do
			for index, name in ipairs(READS) do
				Fixture.with({}, function(probe, x)
					after_state(x, 1, function() x.state[field] = 1 end)
					local receipt, reason = probe[name](MAP, 2)
					helpers.assert_eq(receipt == nil and reason, reasons[index], name .. " " .. field)
					helpers.assert_eq(x.count.XSync, 2, "the queue is read whatever the verdict")
				end)
			end
		end
	end)

	helpers.it("refuses a notification that follows the state it read", function()
		local source, input, locked = "native-source-raced", "native-input-modifiers-raced", "native-locked-modifiers-raced"
		local cases = {
			{ { kind = 1 }, { source, source, source } },
			{ { kind = 2, changed = 0x10 }, { source, source, source } },
			{ { kind = 2, changed = 0x8 }, { false, locked, locked } },
			{ { kind = 2, changed = 0x1 }, { false, false, input } },
		}
		for _, case in ipairs(cases) do
			for index, name in ipairs(READS) do
				Fixture.with({}, function(probe, x)
					after_state(x, 2, function() x.send(case[1]) end)
					local receipt, reason = probe[name](MAP, 2)
					helpers.assert_eq(receipt == nil and reason, case[2][index], name .. " " .. tostring(case[1].changed))
				end)
			end
		end
	end)

	helpers.it("refuses when the queue around the download cannot be read", function()
		for _, failing in ipairs({ 1, 2 }) do
			Fixture.with({}, function(probe, x)
				x.on.XSync = function(default, ...)
					if x.count.XSync == failing then error("connection lost") end
					return default(...)
				end
				helpers.assert_eq(refused(probe.read, MAP, 1), "native-queue-observation-refused")
			end)
		end
	end)

	helpers.it("refuses when the queue behind a single state answer cannot be read", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 1)
			x.on.XPending = function() error("connection lost") end
			helpers.assert_eq(refused(probe.read, MAP, 1), "native-queue-observation-refused")
			helpers.assert_eq(x.count.XSync, 2, "no second attempt after the refusal")
		end)
	end)
end

local function currency_cases()
	helpers.it("ends a receipt at the first later change it covers", function()
		local cases = {
			{ "nothing", function() end, { true, true, true } },
			{ "group", function(x) x.state.group = 1 end, { false, false, false } },
			{ "group away and back", function(x) x.send({ kind = 2, changed = 0x80 }) end, { false, false, false } },
			{ "keymap", function(x) x.replace_keymap(OTHER) end, { false, false, false } },
			{ "locked", function(x) x.state.locked_mods = 2 end, { true, false, false } },
			{ "locked away and back", function(x) x.send({ kind = 2, changed = 0x8 }) end, { true, false, false } },
			{ "depressed", function(x) x.state.base_mods = 4 end, { true, true, false } },
			{ "latched away and back", function(x) x.send({ kind = 2, changed = 0x4 }) end, { true, true, false } },
		}
		for _, case in ipairs(cases) do
			Fixture.with({}, function(probe, x)
				local receipts = {}
				for index, name in ipairs(READS) do receipts[index] = probe[name](MAP, 2) end
				case[2](x)
				probe.read(MAP, 2)
				for index, name in ipairs(READS) do
					helpers.assert_eq(receipts[index].observed_current(), case[3][index], name .. " after " .. case[1])
				end
			end)
		end
	end)

	helpers.it("ends a receipt when another keymap is asked for or the probe closes", function()
		for _, name in ipairs(READS) do
			Fixture.with({}, function(probe)
				local receipt = probe[name](MAP, 2)
				probe.read(OTHER, 2)
				helpers.assert_eq(receipt.observed_current(), false, name)
				receipt = probe[name](MAP, 2)
				helpers.assert_eq(receipt.observed_current(), true, name)
				probe.close()
				helpers.assert_eq(receipt.observed_current(), false, name)
			end)
		end
	end)

	helpers.it("performs no native call to tell whether a receipt is current", function()
		Fixture.with({}, function(probe, x)
			local receipt = probe.read_input_state(MAP, 2)
			x.calls = {}
			helpers.assert_eq(receipt.observed_current(), true)
			helpers.assert_eq(x.calls, {})
		end)
	end)
end

local function dump_cases()
	helpers.it("dumps the server's own text, which the next read reuses", function()
		Fixture.with({}, function(probe, x)
			x.keymap = Fixture.keymap("us", Fixture.UNREFERENCED)
			helpers.assert_eq(probe.dump_keymap(), x.keymap)
			helpers.assert_eq(probe.dump_keymap(), x.keymap)
			helpers.assert_eq(probe.read(MAP, 1).group, 0)
			helpers.assert_eq(x.count.xkb_x11_keymap_new_from_device, 1)
			x.replace_keymap(OTHER)
			helpers.assert_eq(probe.dump_keymap(), OTHER)
			helpers.assert_eq(x:leaks(), "context,display")
		end)
	end)

	helpers.it("names each reason it has no text", function()
		local cases = {
			{ "load", "native-x11-libraries-unavailable" }, { "XkbQueryExtension", "native-construction-refused" },
			{ "XSync", "native-queue-observation-refused" },
		}
		for _, case in ipairs(cases) do
			Fixture.with({}, function(probe, x)
				x.on[case[1]] = function() error("native failure") end
				helpers.assert_eq(refused(probe.dump_keymap), case[2])
			end)
		end
		Fixture.with({}, function(probe, x)
			x.on.xkb_x11_get_core_keyboard_device_id = function() return -1 end
			helpers.assert_eq(refused(probe.dump_keymap), "native-keyboard-unavailable")
		end)
	end)
end

helpers.describe("xkb source probe: receipt content", content_cases)
helpers.describe("xkb source probe: keymap identity", identity_cases)
helpers.describe("xkb source probe: cost of a read", cost_cases)
helpers.describe("xkb source probe: unavailable server", unavailable_cases)
helpers.describe("xkb source probe: races", race_cases)
helpers.describe("xkb source probe: receipt currency", currency_cases)
helpers.describe("xkb source probe: keymap dump", dump_cases)
