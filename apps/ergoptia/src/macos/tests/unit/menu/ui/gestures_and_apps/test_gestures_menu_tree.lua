--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_tree.lua

--- ==============================================================================
--- MODULE: Gestures menu tree
--- DESCRIPTION:
--- What the Gestures submenu shows: the parent row, the switch, the system
--- gesture status and one row per slot, grayed and ticked from the runtime.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")

local TRANSLATED = {
	["common.label_value"] = "{1} = {2}",
	["menu.gestures.mode_current"] = "Mode: %s",
	["menu.gestures.sensitivity_current"] = "Step: %s",
	["gestures.system.conflicts_caption"] = "Conflicts: %s",
}

local function translated(extra)
	return { setup = function(runtime, f)
		f.translations = TRANSLATED
		if extra then extra(runtime, f) end
	end }
end

local function slot(f, id)
	local row = F.slot_row(f.item.submenu, id)
	helpers.assert_true(row ~= nil, "no row for slot " .. id)
	return row
end

helpers.describe("gestures menu: default state and admission", function()
	for _, stored in ipairs({ true, false }) do
		helpers.it("takes its default switch from the engine (" .. tostring(stored) .. ")", function()
			F.run({ setup = function(runtime) runtime.DEFAULT_STATE = { gestures = stored, other = 1 } end }, function(f)
				helpers.assert_eq(f.menu.DEFAULT_STATE, { gestures = stored })
			end)
		end)
	end

	helpers.it("builds no menu without a gesture runtime", function()
		F.run({ context = function(ctx) ctx.gestures = nil end }, function(f)
			helpers.assert_nil(f.build())
		end)
	end)

	helpers.it("builds no menu when the parent row is not declared for this driver", function()
		F.run({}, function(f)
			local asked
			package.loaded["menu.engine.manifest_menu"] = {
				group_receiver = function(menu, id) asked = { menu, id }; return nil end,
			}
			package.loaded["gestures.ui.menu.gestures"] = nil
			helpers.assert_nil(require("gestures.ui.menu.gestures").build(f.ctx))
			helpers.assert_eq(asked, { "top_level", "gestures" })
		end)
	end)

	helpers.it("ticks the parent row and the switch only while gestures are on", function()
		for _, on in ipairs({ true, false }) do
			F.run({ state = { gestures = on } }, function(f)
				f.build()
				helpers.assert_eq(f.item.label, "menu.gestures.title")
				helpers.assert_eq(f.item.checked == true, on)
				local switch = F.find(f.item.submenu, "menu.gestures.enable")
				helpers.assert_eq(switch.checked == true, on)
			end)
		end
	end)

	helpers.it("ticks nothing for a stored value that is not a switch", function()
		F.run({ state = { gestures = "yes" } }, function(f)
			f.build()
			helpers.assert_true(F.find(f.item.submenu, "menu.gestures.enable").checked ~= true)
			helpers.assert_true(f.item.checked ~= false, "the parent row keeps the stored value's truth")
		end)
	end)

	helpers.it("rebuilds the menu when the system gestures change", function()
		F.run({}, function(f)
			f.build()
			local listeners = F.calls(f, "listener")
			helpers.assert_eq(#listeners, 1)
			helpers.assert_true(listeners[1][2] == f.ctx.updateMenu)
		end)
	end)

	helpers.it("registers no listener without a menu updater", function()
		F.run({ context = function(ctx) ctx.updateMenu = nil end }, function(f)
			f.build()
			helpers.assert_eq(#F.calls(f, "listener"), 0)
		end)
	end)

	helpers.it("builds against a runtime that offers no system listener", function()
		F.run({ setup = function(runtime) runtime.set_system_gestures_listener = nil end }, function(f)
			helpers.assert_true(f.build() ~= nil)
		end)
	end)
end)

helpers.describe("gestures menu: slot groups", function()
	helpers.it("lists one row per manifest slot, grouped by finger count", function()
		F.run({}, function(f)
			f.build()
			local headings, per_group = {}, {}
			for _, row in ipairs(f.item.submenu) do
				local fingers = row.title:match("header_fingers_(%d)")
				if fingers then headings[#headings + 1] = fingers end
				local count = row.title:match("^gesture%.slots%.[a-z]+_(%d)")
				if count then
					helpers.assert_eq(count, headings[#headings], row.title)
					per_group[count] = (per_group[count] or 0) + 1
				end
			end
			helpers.assert_eq(headings, { "2", "3", "4", "5" })
			helpers.assert_eq(per_group, { ["2"] = 9, ["3"] = 9, ["4"] = 9, ["5"] = 9 })
		end)
	end)

	helpers.it("builds empty slot groups when the manifest declares none", function()
		for _, root in ipairs({ false, {}, { gesture_slots = {} } }) do
			F.run({}, function(f)
				require("menu.engine.manifest_menu").get_root = function() return root or nil end
				f.build()
				helpers.assert_nil(F.slot_row(f.item.submenu, "tap_3"))
				helpers.assert_true(F.find(f.item.submenu, "menu.gestures.enable") ~= nil)
			end)
		end
	end)

	for _, section in ipairs({ "gesture_sensitivity_head", "gesture_swipe_slot_menu", "gesture_change_action" }) do
		helpers.it("drops the rows whose declared frame " .. section .. " cannot render", function()
			F.run({}, function(f)
				local renderer = require("menu.engine.manifest_menu")
				local render = renderer.template_rows
				renderer.template_rows = function(key, ...)
					if key == section then return nil end
					return render(key, ...)
				end
				f.build()
				local dropped = section == "gesture_change_action" and "tap_3" or "swipe_3_left"
				helpers.assert_nil(F.slot_row(f.item.submenu, dropped))
				if section ~= "gesture_change_action" then slot(f, "tap_3") end
			end)
		end)
	end
end)

helpers.describe("gestures menu: tap slots and the swipe frames", function()
	helpers.it("reports nothing about a missing mode frame when only taps are listed", function()
		F.run({}, function(f)
			local renderer = require("menu.engine.manifest_menu")
			local render = renderer.template_rows
			renderer.template_rows = function(key, ...)
				if key == "gesture_slot_mode_commands" then return render("absent_frame", ...) end
				return render(key, ...)
			end
			renderer.get_root = function() return { gesture_slots = { ["3"] = { "tap_3" } } } end
			f.build()
			slot(f, "tap_3")
			helpers.assert_eq(f.logs, {})
		end)
	end)
end)

helpers.describe("gestures menu: slot rows", function()
	helpers.it("names each slot with its action", function()
		F.run(translated(function(runtime) runtime.actions.tap_3 = "lookup" end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = label:lookup")
			helpers.assert_nil(slot(f, "tap_3").disabled)
		end)
	end)

	helpers.it("falls back to the action id, then to none, without a label source", function()
		F.run(translated(function(runtime)
			runtime.get_action_label = nil
			runtime.actions.tap_3 = "lookup"
		end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = lookup")
			helpers.assert_eq(slot(f, "tap_4").title, "gesture.slots.tap_4 = none")
		end)
		F.run(translated(function(runtime)
			runtime.get_action = nil
			runtime.get_action_label = nil
		end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = none")
		end)
	end)
end)

helpers.describe("gestures menu: slot parameters", function()
	helpers.it("writes the bound parameter into a parameterized action label", function()
		F.run(translated(function(runtime)
			runtime.get_action_label = function() return "Open [url]" end
			runtime.actions.tap_3 = "open_url"
			runtime.specs.open_url = "url"
			runtime.parameters.tap_3__open_url = "https://a.example"
		end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = Open [https://a.example]")
			helpers.assert_eq(slot(f, "tap_4").title, "gesture.slots.tap_4 = Open [url]")
		end)
	end)

	helpers.it("never writes a program into its label", function()
		F.run(translated(function(runtime)
			runtime.get_action_label = function() return "Run [program]" end
			runtime.actions.tap_3 = "run_program"
			runtime.specs.run_program = "program"
			runtime.parameters.tap_3__run_program = "/bin/secret"
		end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = Run [program]")
		end)
	end)

	helpers.it("never writes a stored command into its label", function()
		F.run(translated(function(runtime)
			runtime.get_action_label = function() return "Run [command]" end
			runtime.actions.tap_3 = "run_command"
			runtime.specs.run_command = "command"
			runtime.parameters.tap_3__run_command = "curl https://secret.example"
		end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = Run [command]")
		end)
	end)

	helpers.it("writes the parameter of a runtime that names no parameter kinds", function()
		F.run(translated(function(runtime)
			runtime.get_action_label = function() return "Open [url]" end
			runtime.get_action_parameter_spec = nil
			runtime.get_action_parameter = function(id) return id == "tap_3" and "x" or "" end
		end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = Open [x]")
		end)
	end)

	helpers.it("keeps the label marker of a runtime that stores no parameters", function()
		F.run(translated(function(runtime)
			runtime.get_action_label = function() return "Open [url]" end
			runtime.get_action_parameter = nil
		end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = Open [url]")
		end)
	end)
end)

helpers.describe("gestures menu: greyed slot rows", function()
	for state, key in pairs({ taken = "menu.gestures.slot_taken_by_macos",
		unverified = "menu.gestures.slot_unverified_macos" }) do
		helpers.it("grays a slot macOS holds (" .. state .. ") and says why", function()
			F.run(translated(function(runtime) runtime.slot_states.tap_3 = state end), function(f)
				f.build()
				helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = label:none — " .. key)
				helpers.assert_eq(slot(f, "tap_3").disabled, true)
				helpers.assert_eq(slot(f, "tap_4").title, "gesture.slots.tap_4 = label:none")
				helpers.assert_nil(slot(f, "tap_4").disabled)
			end)
		end)
	end

	helpers.it("treats every slot as free when the runtime reports no system state", function()
		F.run(translated(function(runtime) runtime.system_slot_state = nil end), function(f)
			f.build()
			helpers.assert_eq(slot(f, "tap_3").title, "gesture.slots.tap_3 = label:none")
			helpers.assert_nil(slot(f, "tap_3").disabled)
		end)
	end)

	helpers.it("grays every slot while gestures are off", function()
		F.run({ state = { gestures = false } }, function(f)
			f.build()
			for _, id in ipairs({ "tap_3", "swipe_3_left" }) do
				local row = slot(f, id)
				helpers.assert_eq(row.disabled, true, id)
				-- The slot grays itself: the category's own reason is not repeated on it.
				helpers.assert_eq(row.title, "gesture.slots." .. id .. ": label:none", id)
			end
		end)
	end)

	helpers.it("offers the picker of an active slot, tap or swipe", function()
		F.run({}, function(f)
			f.build()
			for _, id in ipairs({ "tap_3", "swipe_3_left" }) do
				helpers.assert_nil(F.find(F.slot_row(f.item.submenu, id).menu, "menu.gestures.change_action").disabled, id)
			end
			helpers.assert_eq(#F.slot_row(f.item.submenu, "tap_3").menu, 1, "a tap has no mode or step")
		end)
	end)
end)
