--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_click_binding.lua

--- ==============================================================================
--- MODULE: Gestures menu click binding
--- DESCRIPTION:
--- A change of a slot's action holds its click binding until the new value is
--- saved; a change that cannot finish is rolled back, and a rollback that does
--- not take is reported while the binding stays held.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")

local ROLLBACK = "Gesture action rollback did not commit for 'tap_3'"
local PENDING = "Gesture click cleanup remains pending for tap_3."

--- Opens the picker of tap_3 and hands its confirmation to `body`.
local function picker(setup, body)
	F.run({ setup = setup }, function(f)
		f.build()
		local row = F.slot_row(f.item.submenu, "tap_3")
		F.find(row.menu, "menu.gestures.change_action").fn()
		f.deferred[#f.deferred].work()
		body(f, f.pickers[1].picked)
	end)
end

local function finishes(f)
	local found = {}
	for _, call in ipairs(F.calls(f, "finish_click")) do
		helpers.assert_true(call[2] == f.token, "the exact binding token is released")
		found[#found + 1] = call[3]
	end
	return found
end

helpers.describe("gestures menu: action change holds the click binding", function()
	helpers.it("begins on the previous action, assigns held, saves, then releases as committed", function()
		picker(nil, function(f, pick)
			pick("lookup")
			helpers.assert_eq(F.calls(f, "begin_click"), { { "begin_click", "tap_3", "none" } })
			helpers.assert_eq(F.calls(f, "set_action"), { { "set_action", "tap_3", "lookup", true } })
			helpers.assert_eq(f.saves, 1)
			helpers.assert_eq(finishes(f), { true })
			helpers.assert_eq(#F.logged(f, PENDING), 0)
		end)
	end)

	helpers.it("holds nothing when the chosen action is already assigned", function()
		picker(nil, function(f, pick)
			pick("none")
			helpers.assert_eq(#F.calls(f, "begin_click"), 0)
			helpers.assert_eq(F.calls(f, "set_action"), { { "set_action", "tap_3", "none", false } })
			helpers.assert_eq(#finishes(f), 0)
			helpers.assert_eq(#F.logged(f, PENDING), 0)
		end)
	end)

	helpers.it("reports a cleanup still pending but keeps the committed action", function()
		picker(function(runtime) runtime.script.finish_click_binding_change = "false" end, function(f, pick)
			helpers.assert_true(pick("lookup") ~= false)
			helpers.assert_eq(#F.logged(f, PENDING), 1)
			helpers.assert_eq(f.runtime.actions.tap_3, "lookup")
			helpers.assert_true(f.updates > 0)
		end)
	end)

	for _, missing in ipairs({ "begin_click_binding_change", "finish_click_binding_change" }) do
		helpers.it("assigns nothing without " .. missing, function()
			picker(function(runtime) runtime[missing] = nil end, function(f, pick)
				helpers.assert_eq(pick("lookup"), false)
				helpers.assert_eq(#F.calls(f, "set_action"), 0)
				helpers.assert_eq(f.saves, 0)
				helpers.assert_eq(f.updates, 0)
			end)
		end)
	end

	helpers.it("assigns nothing when the binding cannot be held", function()
		picker(function(runtime) runtime.script.begin_click_binding_change = "false" end, function(f, pick)
			helpers.assert_eq(pick("lookup"), false)
			helpers.assert_eq(#F.calls(f, "set_action"), 0)
			helpers.assert_eq(f.saves, 0)
		end)
	end)
end)

helpers.describe("gestures menu: action change rollback", function()
	local function fail_save(set_modes, after, body)
		picker(nil, function(f, pick)
			f.save_mode = "false"
			f.runtime.script.set_action = set_modes
			if after then after(f) end
			helpers.assert_eq(pick("lookup"), false)
			body(f)
		end)
	end

	helpers.it("restores the previous action and releases the binding as not committed", function()
		fail_save(nil, nil, function(f)
			helpers.assert_eq(f.runtime.actions.tap_3, "none")
			local sets = F.calls(f, "set_action")
			helpers.assert_eq(sets[2], { "set_action", "tap_3", "none", true })
			helpers.assert_eq(finishes(f), { false })
			helpers.assert_eq(#F.logged(f, ROLLBACK), 0)
		end)
	end)

	for _, mode in ipairs({ "false", "nil", "throw" }) do
		helpers.it("releases the binding but reports a restoring setter that answers " .. mode, function()
			fail_save({ "true", mode }, nil, function(f)
				helpers.assert_eq(finishes(f), { false }, "the previous value was observed back")
				helpers.assert_eq(#F.logged(f, ROLLBACK), 1)
			end)
		end)
	end

	helpers.it("keeps the binding held when the previous action did not come back", function()
		fail_save({ "true", "ignore" }, nil, function(f)
			helpers.assert_eq(f.runtime.actions.tap_3, "lookup")
			helpers.assert_eq(#finishes(f), 0)
			helpers.assert_eq(#F.logged(f, ROLLBACK), 1)
		end)
	end)

	helpers.it("keeps the binding held when the restored action cannot be read", function()
		fail_save(nil, function(f) f.runtime.script.get_action = { "true", "throw" } end, function(f)
			helpers.assert_eq(#finishes(f), 0)
			helpers.assert_eq(#F.logged(f, ROLLBACK), 1)
		end)
	end)
end)
