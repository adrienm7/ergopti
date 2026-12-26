--- tests/unit/gestures/engine/engine/test_lifecycle_catalogue.lua

--- ==============================================================================
--- MODULE: Gesture Lifecycle Load and Slot Catalogue
--- DESCRIPTION:
--- What loading the gesture module publishes: the touch library it picked, the
--- complete slot inventory, the defaults and recommendations read from the
--- manifest, and the binding catalogue other modules judge stored ids against.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local DIRECTIONS = {
	"left", "right", "up", "down", "left_up", "right_up", "left_down", "right_down",
}
local AXES = { "swipe_3_horiz", "swipe_4_horiz", "swipe_5_horiz" }

local function expected_singles()
	local slots = { "tap_2", "tap_3", "tap_4", "tap_5" }
	for fingers = 2, 5 do
		for _, direction in ipairs(DIRECTIONS) do
			slots[#slots + 1] = "swipe_" .. fingers .. "_" .. direction
		end
	end
	return slots
end

local function catalogue_error(gestures)
	local ok, err = pcall(gestures.gesture_slot_catalogue)
	helpers.assert_eq(ok, false, "a malformed inventory must be refused")
	helpers.assert_contains(tostring(err), "invalid published slot catalogue")
end





-- ================================
-- ================================
-- ======= 1/ Touch Library =======
-- ================================
-- ================================

helpers.describe("gesture module picks a touch library at load", function()
	helpers.it("takes the shipped library first and names it", function()
		H.run({}, function(_, ctx)
			helpers.assert_eq(H.logged(ctx, "info",
				"Touchdevice module loaded from 'hs._asm.undocumented.touchdevice'"), 1)
		end)
	end)

	helpers.it("falls back to the vendored library", function()
		H.run({ touch = "vendor" }, function(gestures, ctx)
			helpers.assert_eq(H.logged(ctx, "info",
				"loaded from 'vendor.hs_asm.undocumented.touchdevice'"), 1)
			helpers.assert_eq(gestures.start(), true)
			helpers.assert_eq(#ctx.watchers, 1)
		end)
	end)

	helpers.it("skips a library that answers false", function()
		H.run({ touch = "false" }, function(_, ctx)
			helpers.assert_eq(H.logged(ctx, "info",
				"loaded from 'vendor.hs_asm.undocumented.touchdevice'"), 1)
		end)
	end)

	helpers.it("loads without one and then refuses to start, saying why", function()
		H.run({ touch = "none" }, function(gestures, ctx)
			helpers.assert_eq(H.logged(ctx, "info", "Touchdevice module loaded"), 0)
			helpers.assert_eq(gestures.start(), nil)
			helpers.assert_eq(H.logged(ctx, "warn", "Touchdevice API is not available"), 1)
			helpers.assert_eq(H.logged(ctx, "info", "touchdevice module available: false"), 1)
			helpers.assert_eq(#ctx.primers, 0)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Inventory =======
-- ============================
-- ============================

helpers.describe("gesture slot inventory", function()
	helpers.it("lists every tap and swipe, then the three horizontal axes", function()
		H.run({}, function(gestures)
			helpers.assert_eq(gestures.SINGLE_SLOTS, expected_singles())
			helpers.assert_eq(gestures.AXIS_SLOTS, AXES)
		end)
	end)

	helpers.it("publishes exactly those ids under an empty prefix", function()
		H.run({}, function(gestures)
			local catalogue = gestures.gesture_slot_catalogue()
			local wanted = {}
			for _, slot in ipairs(expected_singles()) do wanted[slot] = true end
			for _, slot in ipairs(AXES) do wanted[slot] = true end
			helpers.assert_eq(catalogue.prefix, "")
			helpers.assert_eq(catalogue.slots, wanted)
			catalogue.slots.tap_2 = nil
			helpers.assert_eq(gestures.gesture_slot_catalogue().slots.tap_2, true,
				"each call hands out its own set")
		end)
	end)

	local malformed = {
		["a text key"] = { "a", extra = "b" },
		["a fractional key"] = { "a", "b", [1.5] = "c" },
		["a zero key"] = { "a", [0] = "z" },
		["a key past the end"] = { "a", "b", [40] = "c" },
		["a hole"] = { "a", nil, "c" },
		["a number id"] = { "a", 7 },
		["an empty id"] = { "a", "" },
		["a parameter separator"] = { "a", "b__c" },
		["a leading parameter separator"] = { "a", "__c" },
		["a duplicate"] = { "a", "a" },
		["no entry"] = {},
	}
	for name, list in pairs(malformed) do
		helpers.it("refuses an inventory with " .. name, function()
			H.run({}, function(gestures)
				gestures.SINGLE_SLOTS = list
				catalogue_error(gestures)
			end)
		end)
	end

	helpers.it("accepts a list of one id", function()
		H.run({}, function(gestures)
			gestures.AXIS_SLOTS = { "swipe_3_horiz" }
			helpers.assert_eq(gestures.gesture_slot_catalogue().slots.swipe_3_horiz, true)
		end)
	end)

	helpers.it("refuses an id shared by both lists", function()
		H.run({}, function(gestures)
			gestures.AXIS_SLOTS = { "tap_2" }
			catalogue_error(gestures)
		end)
	end)

	for _, field in ipairs({ "SINGLE_SLOTS", "AXIS_SLOTS" }) do
		for label, value in pairs({ withdrawn = false, ["replaced by text"] = "x" }) do
			helpers.it("refuses " .. field .. " " .. label, function()
				H.run({}, function(gestures)
					gestures[field] = value or nil
					catalogue_error(gestures)
				end)
			end)
		end
	end
end)





-- =========================================
-- =========================================
-- ======= 3/ Defaults and Catalogue =======
-- =========================================
-- =========================================

helpers.describe("gesture defaults come from the manifest", function()
	helpers.it("reads a default and a recommendation for every slot", function()
		H.run({}, function(gestures)
			for _, slot in ipairs({ "tap_2", "swipe_5_right_down", "swipe_3_horiz" }) do
				helpers.assert_eq(gestures.DEFAULT_GESTURES[slot], "default:gestures." .. slot)
				helpers.assert_eq(gestures.RECOMMENDED_GESTURES[slot], "recommended:gestures." .. slot)
				helpers.assert_eq(gestures.get_action(slot), "default:gestures." .. slot)
			end
			helpers.assert_eq(gestures.DEFAULT_STATE.gestures, "ENABLED_DEFAULT")
		end)
	end)

	helpers.it("gives swipes, and no tap, a mode and a step", function()
		H.run({}, function(gestures)
			local state = gestures.DEFAULT_STATE
			helpers.assert_eq(state.modes.swipe_3_horiz, "mode:gestures.modes.swipe_3_horiz")
			helpers.assert_eq(state.sensitivities.swipe_2_up, 5)
			helpers.assert_eq(state.modes.tap_2, nil)
			helpers.assert_eq(state.sensitivities.tap_2, nil)
			helpers.assert_eq(gestures.DEFAULT_MODES, {})
			helpers.assert_eq(gestures.get_mode("swipe_2_up"), "mode:gestures.modes.swipe_2_up")
			helpers.assert_eq(gestures.get_mode("tap_2"), "x1")
		end)
	end)

	helpers.it("starts OFF, unsuspended, with the system conflict reader in the engine", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(gestures.is_suspended(), false)
			helpers.assert_true(ctx.core.system_held == ctx.conflicts.slot_held_by_system)
			helpers.assert_eq(ctx.core.action_params, {})
			helpers.assert_eq(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME, false)
		end)
	end)
end)

helpers.describe("gesture binding catalogue publication", function()
	helpers.it("answers while the module and both lists are the shipped ones", function()
		H.run({}, function(gestures)
			helpers.assert_eq(gestures.published_binding_catalogue(), gestures.gesture_slot_catalogue())
		end)
	end)

	helpers.it("withdraws when the module is replaced in the loader", function()
		H.run({}, function(gestures)
			package.loaded["gestures.engine"] = {}
			helpers.assert_eq(gestures.published_binding_catalogue(), nil)
		end)
	end)

	helpers.it("withdraws when its getter is replaced", function()
		H.run({}, function(gestures)
			gestures.gesture_slot_catalogue = function() return { prefix = "", slots = {} } end
			helpers.assert_eq(gestures.published_binding_catalogue(), nil)
		end)
	end)

	for _, field in ipairs({ "SINGLE_SLOTS", "AXIS_SLOTS" }) do
		helpers.it("withdraws when " .. field .. " is another, shorter, longer or edited list", function()
			local changes = {
				function(g) local copy = {} for i, v in ipairs(g[field]) do copy[i] = v end g[field] = copy end,
				function(g) table.remove(g[field]) end,
				function(g) table.insert(g[field], "swipe_extra") end,
				function(g) g[field][2] = "swipe_renamed" end,
			}
			for _, change in ipairs(changes) do
				H.run({}, function(gestures)
					change(gestures)
					helpers.assert_eq(gestures.published_binding_catalogue(), nil)
				end)
			end
		end)

		helpers.it("refuses to judge " .. field .. " that is not a plain list", function()
			for _, value in ipairs({ "text", setmetatable({ "a" }, {}) }) do
				H.run({}, function(gestures)
					gestures[field] = value
					local ok, err = pcall(gestures.published_binding_catalogue)
					helpers.assert_eq(ok, false)
					helpers.assert_contains(tostring(err), "invalid published slot catalogue")
				end)
			end
		end)
	end
end)
