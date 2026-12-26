--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_picker.lua

--- ==============================================================================
--- MODULE: Gestures menu action picker
--- DESCRIPTION:
--- What the change-action row hands the shared picker: the title, the current
--- action, the headings and actions, the editor fields, and what a confirmed
--- choice does with a macOS conflict.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")

local Timings = require("core.timing.engine.timings")

--- Builds the menu, clicks the change-action row of `slot` and opens the picker.
local function open(setup, body, slot)
	F.run({ setup = setup }, function(f)
		f.build()
		local row = F.slot_row(f.item.submenu, slot or "tap_3")
		local receipt = F.find(row.menu, "menu.gestures.change_action").fn()
		helpers.assert_true(receipt ~= false)
		local scheduled = f.deferred[#f.deferred]
		scheduled.work()
		body(f, f.pickers[#f.pickers], scheduled)
	end)
end

helpers.describe("gestures menu: opening the picker", function()
	helpers.it("waits for the menu to close before opening", function()
		open(nil, function(f, _, scheduled)
			helpers.assert_eq(scheduled.name, "menu_gestures.action_chooser")
			helpers.assert_eq(scheduled.delay, Timings.sec("ui", "ui_handoff_ms"))
			helpers.assert_eq(#f.pickers, 1)
		end)
	end)

	helpers.it("answers false when the opening cannot be scheduled", function()
		F.run({}, function(f)
			f.build()
			f.refuse_deferred = true
			local row = F.slot_row(f.item.submenu, "swipe_3_left")
			helpers.assert_eq(F.find(row.menu, "menu.gestures.change_action").fn(), false)
			helpers.assert_eq(#f.pickers, 0)
		end)
	end)

	helpers.it("lets another window open the same picker for that slot", function()
		F.run({}, function(f)
			f.build()
			local editors = require("keyboard.engine.setting_editors")
			helpers.assert_true(editors.open({ family = "gesture", slot = "swipe_4_up" }))
			helpers.assert_eq(f.pickers[1].spec.title, "gesture.slots.swipe_4_up")
		end)
	end)

	helpers.it("titles it with the slot and shows the current action", function()
		open(function(runtime) runtime.actions.tap_3 = "lookup" end, function(f, picker)
			helpers.assert_eq(picker.spec.title, "gesture.slots.tap_3")
			helpers.assert_eq(picker.spec.current, "lookup")
			helpers.assert_eq(f.fields[1].slot, "tap_3")
			helpers.assert_true(f.fields[1].gestures == f.runtime)
			helpers.assert_true(f.fields[1].items == picker.spec.items)
		end)
	end)

	helpers.it("shows none for a runtime that cannot tell the current action", function()
		open(function(runtime) runtime.get_action = nil end, function(_, picker)
			helpers.assert_eq(picker.spec.current, "none")
		end)
	end)

	helpers.it("hands the editor fields to the picker", function()
		open(nil, function(_, picker)
			local spec = picker.spec
			helpers.assert_eq({ spec.send_vocabulary, spec.parameter_strings, spec.prompt_choices, spec.default_count,
				spec.vision_choices, spec.language_choices, spec.edit_current_label },
				{ "vocabulary", "strings", "choices", 3, "vision", "languages", "edit" })
		end)
	end)
end)

helpers.describe("gestures menu: the picker items", function()
	helpers.it("lists headings by level and actions by label, without separators or none", function()
		open(function(runtime)
			runtime.names = { "#Top", "none", "-", "lookup", "##Sub", "--", "copy", "###Deep" }
		end, function(_, picker)
			helpers.assert_eq(picker.spec.items, {
				{ type = "heading", level = 1, text = "Top" },
				{ type = "action", id = "lookup", label = "label:lookup" },
				{ type = "heading", level = 2, text = "Sub" },
				{ type = "action", id = "copy", label = "label:copy" },
				{ type = "heading", level = 3, text = "Deep" },
			})
		end)
	end)

	helpers.it("labels an action with its id when the runtime has no label for it", function()
		open(function(runtime)
			runtime.get_action_label = function() return nil end
		end, function(_, picker)
			helpers.assert_eq(picker.spec.items, { { type = "action", id = "lookup", label = "lookup" } })
		end)
		open(function(runtime) runtime.get_action_label = nil end, function(_, picker)
			helpers.assert_eq(picker.spec.items, { { type = "action", id = "lookup", label = "lookup" } })
		end)
	end)

	helpers.it("falls back to the static names without a name source", function()
		for _, source in ipairs({ false, function() return nil end }) do
			open(function(runtime) runtime.get_sg_names = source or nil end, function(_, picker)
				helpers.assert_eq(picker.spec.items, { { type = "action", id = "static_name", label = "label:static_name" } })
			end)
		end
	end)

	helpers.it("offers no item when no name list exists", function()
		open(function(runtime) runtime.get_sg_names, runtime.SG_NAMES = nil, nil end, function(_, picker)
			helpers.assert_eq(picker.spec.items, {})
		end)
	end)
end)

helpers.describe("gestures menu: confirming a plain action", function()
	helpers.it("shows the conflict the runtime reports and keeps the picker's answer open", function()
		local conflict = { key = "tap_3" }
		open(function(runtime) runtime.conflict = conflict end, function(f, picker)
			helpers.assert_nil(picker.picked("lookup"))
			helpers.assert_eq(F.calls(f, "on_action_changed"), { { "on_action_changed", "tap_3", "lookup" } })
			helpers.assert_eq(#f.notices, 1)
			helpers.assert_true(f.notices[1] == conflict)
			helpers.assert_eq(f.updates, 2, "once for the commit, once after the conflict check")
		end)
	end)

	for _, answer in ipairs({ "nil", "string", "true" }) do
		helpers.it("shows no notice for a " .. answer .. " conflict answer", function()
			local value = ({ string = "busy", ["true"] = true })[answer]
			open(function(runtime) runtime.conflict = value end, function(f, picker)
				picker.picked("lookup")
				helpers.assert_eq(#f.notices, 0)
				helpers.assert_eq(f.saves, 1)
			end)
		end)
	end

	helpers.it("commits without a conflict checker", function()
		open(function(runtime) runtime.on_action_changed = nil end, function(f, picker)
			helpers.assert_nil(picker.picked("lookup"))
			helpers.assert_eq(f.runtime.actions.tap_3, "lookup")
			helpers.assert_eq(f.updates, 2)
			helpers.assert_eq(#f.notices, 0)
		end)
	end)

	helpers.it("keeps the picker open when the choice does not commit", function()
		open(nil, function(f, picker)
			f.save_mode = "false"
			helpers.assert_eq(picker.picked("lookup"), false)
			helpers.assert_eq(f.updates, 0)
			helpers.assert_eq(#F.calls(f, "on_action_changed"), 0)
			helpers.assert_eq(#f.notices, 0)
		end)
	end)

	helpers.it("commits directly for a runtime that names no parameter kinds", function()
		open(function(runtime) runtime.get_action_parameter_spec = nil end, function(f, picker)
			picker.picked("lookup")
			helpers.assert_eq(f.runtime.actions.tap_3, "lookup")
			helpers.assert_eq(#f.prompts, 0)
		end)
	end)
end)
