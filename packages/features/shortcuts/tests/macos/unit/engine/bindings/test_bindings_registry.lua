--- tests/unit/shortcuts/engine/bindings/test_bindings_registry.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Registry Entries
--- DESCRIPTION:
--- What each built-in shortcut is listed as, what its hotkey is handed to run,
--- and how enabling, disabling and reconciling it answers, a refused factory or
--- release included.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"

--- Lists the shortcuts as "id/label/enabled/bound".
local function listed(bindings)
	local out = {}
	for _, entry in ipairs(bindings.list_shortcuts()) do
		out[#out + 1] = table.concat({ entry.id, entry.label, tostring(entry.enabled), tostring(entry.bound) }, "/")
	end
	return table.concat(out, " ")
end

helpers.describe("shortcut registry: what is listed and handed to the hotkeys", function()
	helpers.it("lists both entries with their labels, neutral by default", function()
		Desk.with_bindings(nil, function(bindings)
			helpers.assert_eq(listed(bindings), "tap_keys/menu.shortcuts.header_tap_keys/false/false "
				.. WRAP .. "/shortcuts.label_wrap_text/false/false")
			helpers.assert_eq(bindings.is_enabled("unknown"), false)
		end)
	end)

	helpers.it("runs an assigned tap key through the action catalogue", function()
		Desk.with_bindings({ assigned = true }, function(bindings, desk)
			helpers.assert_eq(bindings.enable("tap_keys"), true)
			helpers.assert_true(rawequal(desk.loaded_with, desk.is_assignable),
				"the assignments are read with the catalogue's check")
			local admitted, decide = desk.live.tap_keys.args[1], desk.live.tap_keys.args[2]
			desk.tap_keycode = 50
			helpers.assert_nil(decide(27, 40))
			helpers.assert_eq(decide(50, 40)(), "copy@tap_key__40")
			helpers.assert_eq(admitted(), false, "the layer is not started")
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(admitted(), true)
			bindings.pause()
			helpers.assert_eq(admitted(), false)
		end)
	end)

	helpers.it("gives the wrap tap the live symbol pairs, or none", function()
		Desk.with_bindings(nil, function(bindings, desk)
			helpers.assert_eq(bindings.enable(WRAP), true)
			local pairs_of = desk.live[WRAP].args[1]
			helpers.assert_nil(pairs_of("("))
			helpers.assert_eq(bindings.set_wrap_pairs_getter(function(typed) return { typed } end), true)
			helpers.assert_eq(pairs_of("(")[1], "(")
			helpers.assert_eq(bindings.set_wrap_pairs_getter("not a function"), true)
			helpers.assert_nil(pairs_of("("))
		end)
	end)

	helpers.it("delivers to a bound hotkey only between a start and a pause or stop", function()
		for _, edge in ipairs({ "pause", "stop", "pause_hotkeys_only" }) do
			Desk.with_bindings(nil, function(bindings, desk)
				bindings.enable(WRAP)
				bindings.start()
				local admitted = desk.live[WRAP].args[2]
				helpers.assert_eq(admitted(), true)
				desk.answers[WRAP .. ".release"] = false
				bindings[edge]()
				helpers.assert_eq(admitted(), false, "a retained hotkey is inert after " .. edge)
			end)
		end
	end)
end)

helpers.describe("shortcut registry: enable and disable", function()
	helpers.it("refuses a name that is not a string, or unknown, and says which", function()
		Desk.with_bindings(nil, function(bindings, desk)
			helpers.assert_eq(bindings.enable(nil), false)
			helpers.assert_eq(bindings.disable(7), false)
			helpers.assert_eq(bindings.enable("ctrl_q"), false)
			helpers.assert_true(Desk.logged(desk.errors, "M.enable(): name must be a string"))
			helpers.assert_true(Desk.logged(desk.errors, "M.disable(): name must be a string"))
			helpers.assert_true(Desk.logged(desk.errors, "M.enable(): unknown hotkey 'ctrl_q'"))
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("binds once, and a second enable takes nothing more", function()
		Desk.with_bindings(nil, function(bindings, desk)
			helpers.assert_eq(bindings.enable(WRAP), true)
			helpers.assert_eq(bindings.enable(WRAP), true)
			helpers.assert_eq(#desk.handles, 1)
			helpers.assert_eq(bindings.is_bound(WRAP), true)
			helpers.assert_eq(bindings.disable(WRAP), true)
			helpers.assert_eq(bindings.is_bound(WRAP), false)
			helpers.assert_eq(bindings.is_enabled(WRAP), false)
		end)
	end)

	for _, answer in ipairs({ "nil", "refused", "raise", "a name", 7 }) do
		helpers.it("keeps the preference when the factory answers " .. tostring(answer), function()
			Desk.with_bindings(nil, function(bindings, desk)
				desk.answers[WRAP .. ".factory"] = answer
				helpers.assert_eq(bindings.enable(WRAP), false)
				helpers.assert_eq(bindings.is_bound(WRAP), false)
				helpers.assert_eq(bindings.is_enabled(WRAP), false, "a refused enable changes nothing")
				helpers.assert_true(Desk.logged(desk.errors, "M.enable(): factory for '" .. WRAP .. "' failed"))
				desk.answers[WRAP .. ".factory"] = nil
				helpers.assert_eq(bindings.stop(), true, "no acquisition stays counted as running")
				helpers.assert_eq(bindings.has_pause_debt(), false, "nothing is left to clean up")
			end)
		end)
	end

	for _, superseded_by in ipairs({ "pause", "stop" }) do
		helpers.it("gives back a hotkey acquired while the layer was told to " .. superseded_by, function()
			Desk.with_bindings(nil, function(bindings, desk)
				desk.hooks[WRAP .. ".factory"] = function() bindings[superseded_by]() end
				helpers.assert_eq(bindings.enable(WRAP), false)
				helpers.assert_eq(desk.handles[1].released, true)
				helpers.assert_eq(bindings.is_bound(WRAP), false)
				helpers.assert_eq(bindings.is_enabled(WRAP), false)
				helpers.assert_eq(Desk.logged(desk.errors, "M.enable()"), false, "a superseded enable is no fault")
			end)
		end)
	end

	helpers.it("keeps and names a superseded hotkey that will not release", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.hooks[WRAP .. ".factory"] = function() bindings.pause() end
			desk.answers[WRAP .. ".release"] = false
			helpers.assert_eq(bindings.enable(WRAP), false)
			helpers.assert_eq(bindings.is_bound(WRAP), true)
			helpers.assert_true(Desk.logged(desk.errors, "cleanup remains pending for '" .. WRAP .. "'"))
		end)
	end)

	helpers.it("records an enable behind a pause without taking a hotkey", function()
		Desk.with_bindings(nil, function(bindings, desk)
			bindings.pause()
			helpers.assert_eq(bindings.enable(WRAP), true)
			helpers.assert_eq(bindings.is_enabled(WRAP), true)
			helpers.assert_eq(#desk.handles, 0)
		end)
	end)
end)

helpers.describe("shortcut registry: releasing a hotkey", function()
	-- The tap keys and the wrap tap answer an exact release; anything else keeps them.
	for _, answer in ipairs({ false, "nil", "raise", "done" }) do
		for _, disable_only in ipairs({ false, true }) do
			local label = tostring(answer) .. (disable_only and " from disable()" or " from delete()")
			helpers.it("keeps the handle on " .. label .. " and names it", function()
				Desk.with_bindings({ disable_only = disable_only }, function(bindings, desk)
					bindings.enable(WRAP)
					desk.answers[WRAP .. ".release"] = answer
					helpers.assert_eq(bindings.disable(WRAP), false)
					helpers.assert_eq(bindings.is_bound(WRAP), true)
					helpers.assert_eq(bindings.is_enabled(WRAP), true)
					helpers.assert_true(Desk.logged(desk.errors, "Hotkey '" .. WRAP .. "' disable refused"))
					desk.answers[WRAP .. ".release"] = nil
					helpers.assert_eq(bindings.disable(WRAP), true)
					helpers.assert_eq(bindings.is_bound(WRAP), false)
				end)
			end)
		end
	end

	helpers.it("releases a handle that only offers disable()", function()
		Desk.with_bindings({ disable_only = true }, function(bindings, desk)
			bindings.enable(WRAP)
			helpers.assert_eq(bindings.stop(), true)
			helpers.assert_eq(desk.handles[1].released, true)
		end)
	end)
end)

helpers.describe("shortcut registry: tap-key assignments", function()
	helpers.it("an unassigned enable records the preference off", function()
		Desk.with_bindings(nil, function(bindings, desk)
			helpers.assert_eq(bindings.enable("tap_keys"), true)
			helpers.assert_eq(bindings.is_enabled("tap_keys"), false)
			helpers.assert_eq(#desk.handles, 0)
		end)
	end)

	helpers.it("reconciles to the assignments, started or not", function()
		Desk.with_bindings(nil, function(bindings, desk)
			desk.assigned = true
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(bindings.is_enabled("tap_keys"), true)
			helpers.assert_eq(#desk.handles, 0, "a stopped layer takes no input")
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.is_bound("tap_keys"), true)
			desk.assigned = false
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(bindings.is_bound("tap_keys"), false)
			desk.assigned = true
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(bindings.is_bound("tap_keys"), true)
		end)
	end)

	helpers.it("takes no input behind a pause, and reconciles nothing during a start", function()
		Desk.with_bindings({ assigned = true }, function(bindings, desk)
			bindings.start()
			bindings.pause()
			desk.handles = {}
			helpers.assert_eq(bindings.reconcile_tap_keys(), true)
			helpers.assert_eq(#desk.handles, 0)
			local nested, enabled
			desk.hooks["tap_keys.factory"] = function()
				nested = bindings.reconcile_tap_keys()
				enabled = bindings.enable("tap_keys")
			end
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(enabled, false)
			helpers.assert_true(Desk.logged(desk.errors, "a start transaction is pending"))
		end)
	end)

	helpers.it("turns the tap keys on at start only while a key is assigned", function()
		Desk.with_bindings({ assigned = true }, function(bindings, desk)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.is_bound("tap_keys"), true)
			helpers.assert_eq(bindings.is_bound(WRAP), false)
			bindings.stop()
			desk.assigned = false
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.is_bound("tap_keys"), false)
		end)
	end)
end)

return true
