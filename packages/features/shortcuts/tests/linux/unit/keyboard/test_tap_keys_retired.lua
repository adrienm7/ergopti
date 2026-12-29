--- tests/unit/shortcuts/keyboard/test_tap_keys_retired.lua

--- ==============================================================================
--- MODULE: Number-Row Tap Keys, Retired Work (Linux)
--- DESCRIPTION:
--- A queued tap stays retired whatever edits, resets or hand-overs follow, an
--- expired claim frame reads nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.tap_keys_fixture")

local with_keys, full_state = Fixture.with_keys, Fixture.full_state
local CAPTURE_LEFT = Fixture.CAPTURE_LEFT
local PRESS = { code = 41, mods = {} }

local function hand_over(TapKeys)
	local owner = {}
	assert(TapKeys.acquire_configuration(owner))
	assert(TapKeys.release_configuration(owner))
end

helpers.describe("tap keys: a retired tap", function()
	helpers.it("tap-retired: no later change revives a queued tap", function()
		local sequences = {
			["hand-over then edit"] = function(TapKeys)
				hand_over(TapKeys)
				assert(TapKeys.set_action("number_row_left", "screen_capture"))
			end,
			["edit then hand-over"] = function(TapKeys)
				assert(TapKeys.set_action("number_row_left", "screen_capture"))
				hand_over(TapKeys)
			end,
			["applied map"] = function(TapKeys)
				local owner = {}
				assert(TapKeys.acquire_configuration(owner))
				assert(TapKeys.apply_configuration(owner,
					full_state(TapKeys, { number_row_left = "screen_capture" })))
				assert(TapKeys.release_configuration(owner))
			end,
			["reset, rewiring and hand-over"] = function(TapKeys, seen)
				TapKeys._reset()
				TapKeys.init(seen.ports)
				hand_over(TapKeys)
			end,
		}
		for name, sequence in pairs(sequences) do
			with_keys(CAPTURE_LEFT, function(TapKeys, seen)
				TapKeys.init(seen.ports)
				helpers.assert_eq(TapKeys.on_key(PRESS), true, name)
				sequence(TapKeys, seen)
				seen.queue[1]()
				helpers.assert_eq(seen.fired, {}, name)
			end)
		end
	end)
end)

helpers.describe("tap keys: an expired claim frame reads nothing", function()
	helpers.it("tap-retired: an owned, moved or idle frame does not read the file", function()
		local changes = {
			owned = function(TapKeys) TapKeys.acquire_configuration({}) end,
			["route moved"] = function(_, seen) seen.route = seen.path .. ".moved" end,
			idle = function(_, seen) seen.idle = true end,
		}
		for name, change in pairs(changes) do
			with_keys(CAPTURE_LEFT, function(TapKeys, seen)
				TapKeys.init(seen.ports)
				local frame = TapKeys.capture_collision_inventory()
				helpers.assert_eq(frame.current(), true, name)
				change(TapKeys, seen)
				local before = seen.reads
				helpers.assert_eq(frame.current(), false, name)
				helpers.assert_eq(seen.reads, before, name)
			end)
		end
	end)
end)
