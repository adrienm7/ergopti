--- tests/unit/menu/shortcuts/test_bindable_slot_rows.lua

--- ==============================================================================
--- MODULE: Bindable Slots Of The Shortcuts Submenu — Unit Tests (Linux)
--- DESCRIPTION:
--- The keyboard slots, the number-row tap keys and the script chords: each row
--- names its slot and its action, a pick stores the action of that very slot,
--- and the restore and clear rows touch their own group only.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T = World.T


local RESTORE, CLEAR = T("common.restore_recommended"), T("common.clear_to_system")

-- One slot of each owner, as its binding, its picker reference and its write.
local OWNERS = {
	{ binding = "keyboard__primary_a", label = "Slot primary_a", bound = "copy", stored = "set keyboard primary_a cut",
		ref = { family = "shortcut", slot = "primary_a" } },
	{ binding = "tap__digit2", label = "Tap digit2", bound = "paste", stored = "set tap digit2 cut",
		ref = { family = "tap_key", id = "digit2" } },
	{ binding = "script__reload", label = T("sg_labels.reload"), bound = "reload_action", stored = "set script reload cut",
		ref = { family = "script", slot = "reload" } },
}

helpers.describe("bindable slots (Linux)", function()
	helpers.it("offers each slot's picker with its name, action and reference", function()
		World.open(nil, function(w)
			for _, owner in ipairs(OWNERS) do
				local slot = w.slots[owner.binding]
				helpers.assert_eq({ slot.label, slot.bound, slot.ref }, { owner.label, owner.bound, owner.ref }, owner.binding)
				helpers.assert_true(w.find("Choose " .. owner.binding, w.find(owner.label .. " → Action " .. owner.bound).menu) ~= nil)
			end
			helpers.assert_eq(w.slots.keyboard__primary_b.bound, "none", "an unassigned slot reads none")
		end)
	end)

	helpers.it("stores a pick in its own slot, with its value, and redraws", function()
		for _, owner in ipairs(OWNERS) do
			World.open(nil, function(w)
				w.took()
				helpers.assert_eq(w.click("Choose " .. owner.binding), true)
				helpers.assert_eq(w.took(), owner.stored)
				helpers.assert_eq({ w.assignment.binding, w.assignment.action, w.assignment.picked },
					{ owner.binding, "cut", "value" })
				helpers.assert_eq(w.assignment.ctx, w.ctx)
				helpers.assert_eq(w.assignment.gestures, w.modules["gestures.engine.manager"])
				helpers.assert_eq(w.redraws, 1)
			end)
		end
	end)

	helpers.it("redraws nothing for a refused pick, and needs no menu to store one", function()
		for _, owner in ipairs(OWNERS) do
			World.open(nil, function(w)
				w.assign_outcome = false
				helpers.assert_eq(w.click("Choose " .. owner.binding), false)
				helpers.assert_eq(w.redraws, 0)
				w.assign_outcome, w.ctx.on_menu_changed = nil, nil
				helpers.assert_eq(w.click("Choose " .. owner.binding), true)
			end)
		end
	end)

	helpers.it("redraws once a value typed later is stored", function()
		for _, owner in ipairs(OWNERS) do
			World.open(nil, function(w)
				w.assign_outcome = false
				w.click("Choose " .. owner.binding)
				w.assignment.on_done(false)
				helpers.assert_eq(w.redraws, 0, "a refused value changes nothing")
				w.assignment.on_done(true)
				helpers.assert_eq(w.redraws, 1)
				w.ctx.on_menu_changed = nil
				w.assignment.on_done(true)
			end)
		end
	end)
end)

helpers.describe("slot names and counts (Linux)", function()
	helpers.it("shows the value a configurable action holds, never a program's", function()
		local read = {}
		World.open({ setup = function(_, modules)
			local gestures = modules["gestures.engine.manager"]
			gestures.get_action_label = function(action) return "Action " .. action .. " [configurable]" end
			gestures.get_action_parameter = function(binding, action) read[action] = true; return binding .. "/" .. action end
			gestures.get_action_parameter_spec = function(action) return action == "paste" and "program" or "url" end
		end }, function(w)
			helpers.assert_true(w.find("Slot primary_a → Action copy [keyboard__primary_a/copy]") ~= nil)
			helpers.assert_true(w.find(T("sg_labels.reload") .. " → Action reload_action [script__reload/reload_action]") ~= nil)
			helpers.assert_true(w.find("Tap digit2 → Action paste [configurable]") ~= nil)
			helpers.assert_nil(read.paste, "a private command line is not even read for the menu")
		end)
		World.open({ setup = function(_, modules)
			local gestures = modules["gestures.engine.manager"]
			gestures.get_action_label = function(action) return "Action " .. action .. " [configurable]" end
			gestures.get_action_parameter = function(binding, action) return binding .. "/" .. action end
			gestures.get_action_parameter_spec = nil
		end }, function(w)
			helpers.assert_true(w.find("Tap digit2 → Action paste [tap__digit2/paste]") ~= nil, "a tap key's own value")
		end)
	end)

	helpers.it("names a tap key with the loaded layout, or without one", function()
		World.open(nil, function(w)
			helpers.assert_eq(w.tap_layout, w.modules["layouts.adapters.keyboard_layout"])
			helpers.assert_eq(w.tap_labels.get("a.key"), T("a.key"))
		end)
		World.open({ modules = { ["layouts.adapters.keyboard_layout"] = World.BROKEN } }, function(w)
			helpers.assert_nil(w.tap_layout)
			helpers.assert_true(w.find("Tap digit2 → Action paste") ~= nil, "the row stays")
		end)
	end)

	helpers.it("counts the assigned slots of a group and reports a group without any", function()
		World.open({ setup = function(_, modules)
			local keyboard = modules["shortcuts.engine.keyboard_shortcuts"]
			keyboard.SLOT_GROUPS = { { prefix = "a_" }, { prefix = "b_" }, { prefix = "c_" } }
			keyboard.available_slots = function(prefix) return prefix == "b_" and { "one", "two", "three" } or {} end
			keyboard.get_action = function(slot) return slot ~= "two" and "copy" or "none" end
		end }, function(w)
			helpers.assert_true(w.find("Group b_ (2)") ~= nil)
			helpers.assert_nil(w.find("Group a_ (0)"), "a group opening onto nothing is not drawn")
			helpers.assert_contains(w.logged("error"), "Keyboard slot group(s) a_, c_ not drawn")
			table.remove(w.modules["shortcuts.engine.keyboard_shortcuts"].SLOT_GROUPS, 1)
			w.build()
			helpers.assert_contains(w.logged("error"), "Keyboard slot group(s) c_ not drawn", "a single group is reported too")
		end)
	end)
end)

helpers.describe("the ★ slot's reason (Linux)", function()
	helpers.it("asks for the real state of the shortcuts, the pause and the capture", function()
		local gate = { blocks_text = function() return true end }
		local cases = {
			{ {}, { master = true, paused = false, inhibited = false } },
			{ { paused = true }, { master = true, paused = true, inhibited = false } },
			{ { is_paused = function() return true end }, { master = true, paused = true, inhibited = false } },
			{ { is_paused = function() return false end }, { master = true, paused = false, inhibited = false } },
			{ { is_paused = "yes", input_capture_gate = "closed" }, { master = true, paused = false, inhibited = false } },
			{ { input_capture_gate = gate }, { master = true, paused = false, inhibited = true } },
			{ { input_capture_gate = {} }, { master = true, paused = false, inhibited = false } },
			{ { input_capture_gate = { blocks_text = function() return false end } },
				{ master = true, paused = false, inhibited = false } },
		}
		for index, case in ipairs(cases) do
			World.open({ ctx = case[1] }, function(w)
				helpers.assert_eq(w.star_admission, case[2], "case " .. index)
				helpers.assert_true(w.find("Slot meta_star (no_key) → Action none") ~= nil)
				helpers.assert_true(w.find("Slot primary_b → Action none") ~= nil, "no other slot has a reason")
			end)
		end
		World.open(nil, function(w)
			w.manager.enabled = false
			w.build()
			helpers.assert_eq(w.star_admission.master, false)
		end)
	end)
end)

helpers.describe("restore and clear rows (Linux)", function()
	-- Where the rows are drawn and the scope each one names.
	local PLACES = {
		{ scope = "nil", rows = function(w) return w.rows end },
		{ scope = "keyboard_group:primary_", rows = function(w) return w.find("Group primary_ (1)").menu end },
		{ scope = "script_chords", rows = function(w) return w.find(T("menu.shortcuts.script_shortcuts") .. " (1)").menu end },
	}

	helpers.it("apply their mode to their own scope and redraw once it is stored", function()
		for _, place in ipairs(PLACES) do
			World.open(nil, function(w)
				w.took()
				helpers.assert_eq(w.click(RESTORE, place.rows(w)), true)
				helpers.assert_eq(w.took(), "scope recommended " .. place.scope)
				helpers.assert_eq(w.click(CLEAR, place.rows(w)), true)
				helpers.assert_eq(w.took(), "scope clear " .. place.scope)
				helpers.assert_eq(w.redraws, 2)
				w.scope_outcome = false
				helpers.assert_eq(w.click(CLEAR, place.rows(w)), false, "a refusal is reported")
				helpers.assert_eq(w.redraws, 2, "and leaves the menu as it is")
				w.scope_outcome, w.ctx.on_menu_changed = nil, nil
				helpers.assert_eq(w.click(RESTORE, place.rows(w)), true, "without a menu to redraw")
			end)
		end
	end)

	helpers.it("lead a group that takes keys, and are absent from one that does not", function()
		World.open(nil, function(w)
			helpers.assert_eq(w.titles(w.find("Group primary_ (1)").menu),
				table.concat({ RESTORE, CLEAR, "-", "Slot primary_a → Action copy", "Slot primary_b → Action none" }, "\n"))
			helpers.assert_eq(w.titles(w.find("Group meta_ (0)").menu), "Slot meta_star (no_key) → Action none")
		end)
	end)

	helpers.it("are withdrawn together when the manifest declares only some of them", function()
		for _, rows in ipairs({ function() return nil end, function() return { { label = RESTORE }, { label = CLEAR } } end }) do
			World.open({ templates = { keyboard_group_scope_controls = rows } }, function(w)
				helpers.assert_eq(w.titles(w.find("Group primary_ (1)").menu),
					"Slot primary_a → Action copy\nSlot primary_b → Action none")
				helpers.assert_contains(w.logged("error"), "Keyboard group 'primary_' scope rows refused by the manifest.")
			end)
		end
	end)
end)

helpers.describe("slots whose engine cannot load (Linux)", function()
	helpers.it("lose their rows, say why and leave the rest of the submenu", function()
		local cases = {
			{ "shortcuts.engine.keyboard_shortcuts", "Group primary_ (1)", "Keyboard slots unavailable" },
			{ "gestures.engine.manager", "Group primary_ (1)", "Keyboard slots unavailable" },
			{ "shortcuts.engine.tap_keys", "Tap digit2 → Action paste", "Tap keys unavailable" },
			{ "gestures.engine.manager", "Tap digit2 → Action paste", "Tap keys unavailable" },
			{ "gestures.engine.manager", T("menu.shortcuts.script_shortcuts") .. " (1)", "Script chords unavailable" },
		}
		for _, case in ipairs(cases) do
			World.open({ modules = { [case[1]] = World.BROKEN } }, function(w)
				helpers.assert_nil(w.find(case[2]), case[2] .. " without " .. case[1])
				helpers.assert_contains(w.logged("error"), "shortcuts.ui.menu.shortcuts|" .. case[3])
				helpers.assert_nil(w.logged("error"):find("raised", 1, true), "refused, not crashed")
				helpers.assert_true(w.find(T("menu.shortcuts.chatgpt_url_item")) ~= nil)
				for _, list in ipairs({ "keyboard_slots", "tap_keys" }) do
					helpers.assert_eq(type(w.providers.shortcuts_menu[list]()), "table", list .. " answers a list, even an empty one")
				end
			end)
		end
	end)
end)
