--- tests/unit/layouts/ui/test_keyboard_slot_flows.lua

--- ==============================================================================
--- MODULE: Keyboard Slot Menu — Pickers, Parameter And Refusals
--- DESCRIPTION:
--- What the two pickers are handed, what a choice does to the slot, when the
--- menu is redrawn and when macOS's own shortcut is warned about.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.layouts.keyboard_slot_ports")

--- Opens the action picker of the bound slot secondary_a.
local function edit_slot(ui, world, ctx)
	world.bound.secondary_a = world.bound.secondary_a or "lookup"
	local rows = ui.provide_rows(ctx, nil)
	for _, row in ipairs(rows[1].items) do
		if row.label and row.label:find("Slot secondary_a", 1, true) then
			row.action()
			return world.pickers[#world.pickers]
		end
	end
	error("no row for the bound slot")
end

helpers.describe("keyboard slot menu: the pickers", function()
	helpers.it("lists headings by depth and actions without separators", function()
		Ports.with_menu(function(ui, world)
			helpers.assert_eq(ui.build_action_items(Ports.context(world).gestures), {
				{ type = "heading", level = 1, text = "Top" },
				{ type = "action", id = "lookup", label = "L:lookup" },
				{ type = "heading", level = 2, text = "Sub" },
				{ type = "action", id = "open_url", label = "open_url" },
			})
			helpers.assert_eq(world.errors, 0)
			helpers.assert_eq(ui.build_action_items({ get_sg_names = function() return { "x" } end }),
				{ { type = "action", id = "x", label = "x" } })
			for _, registry in ipairs({ false, {}, { get_sg_names = function() end } }) do
				helpers.assert_eq(ui.build_action_items(registry or nil), {})
			end
			helpers.assert_eq(world.errors, 3, "an empty catalogue is reported")
		end)
	end)

	helpers.it("hands the action picker the slot, its action and its parameter editors", function()
		Ports.with_menu(function(ui, world)
			local options = edit_slot(ui, world, Ports.context(world)).options
			helpers.assert_eq(options.presentation_id, "keyboard_slot_action")
			helpers.assert_eq(options.presentation_suffix, "Slot secondary_a")
			helpers.assert_eq(options.current, "lookup")
			helpers.assert_eq(world.editor_binding, "kb:secondary_a")
			helpers.assert_true(rawequal(world.editor_items, options.items))
			helpers.assert_eq(#options.items, 4)
			for field, value in pairs({ send_vocabulary = "v", parameter_strings = "s", prompt_choices = "p",
				default_count = "d", vision_choices = "i", language_choices = "l", edit_current_label = "e" }) do
				helpers.assert_eq(options[field], value, field)
			end
		end)
	end)

	helpers.it("offers the free slots by label, then their actions after a handoff", function()
		Ports.with_menu(function(ui, world)
			world.bound.secondary_a = "lookup"
			local rows = ui.provide_rows(Ports.context(world), nil)
			local add = rows[1].items[#rows[1].items]
			add.action()
			local first = world.pickers[1]
			helpers.assert_eq(first.options.presentation_id, "keyboard_slot_selection")
			helpers.assert_eq(first.options.current, "none")
			helpers.assert_eq(first.options.items,
				{ { type = "action", id = "secondary_b", label = "Slot secondary_b" } })
			first.confirm("none")
			first.confirm(false)
			helpers.assert_eq(#world.deferred, 0, "nothing chosen opens nothing")
			helpers.assert_eq(first.confirm("secondary_b"), true)
			helpers.assert_eq(#world.pickers, 1, "the second picker waits for the first to close")
			helpers.assert_eq(world.deferred[1].delay, 7)
			helpers.assert_eq(world.deferred[1].name, "menu_keyboard_slots.action_picker")
			Ports.run_deferred(world)
			helpers.assert_eq(world.pickers[2].options.presentation_suffix, "Slot secondary_b")
		end)
	end)

	helpers.it("opens no slot picker when every slot is taken", function()
		Ports.with_menu(function(ui, world)
			world.bound.secondary_a, world.bound.secondary_b = "lookup", "lookup"
			local rows = ui.provide_rows(Ports.context(world), nil)
			rows[1].items[#rows[1].items].action()
			helpers.assert_eq({ #world.pickers, world.warnings }, { 0, 1 })
		end)
	end)
end)

helpers.describe("keyboard slot menu: applying a choice", function()
	helpers.it("binds, redraws and warns, except for none and for a refused write", function()
		Ports.with_menu(function(ui, world)
			local picker = edit_slot(ui, world, Ports.context(world))
			picker.confirm(nil)
			helpers.assert_eq(#world.writes, 0, "a dismissed picker writes nothing")
			helpers.assert_eq(picker.confirm("select_line"), true)
			helpers.assert_eq(world.bound.secondary_a, "select_line")
			helpers.assert_eq(world.redraws, 1)
			helpers.assert_eq(#world.checked, 1)
			helpers.assert_eq(picker.confirm("none"), true)
			helpers.assert_eq(world.redraws, 2)
			helpers.assert_eq(#world.checked, 1, "an unbound chord conflicts with nothing")
			world.refuse_write = true
			helpers.assert_eq(picker.confirm("lookup"), false)
			helpers.assert_eq(world.redraws, 2)
			helpers.assert_eq(#world.checked, 1)
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("works without a redraw port or a parameter catalogue", function()
		Ports.with_menu(function(ui, world)
			local ctx = Ports.context(world)
			ctx.updateMenu, ctx.gestures.get_action_parameter_spec = nil, nil
			local picker = edit_slot(ui, world, ctx)
			helpers.assert_eq(picker.confirm("open_url"), true)
			helpers.assert_eq(world.bound.secondary_a, "open_url")
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)

	helpers.it("asks for a parameter after a handoff and redraws only when committed", function()
		for _, committed in ipairs({ true, false }) do
			Ports.with_menu(function(ui, world)
				local picker = edit_slot(ui, world, Ports.context(world))
				helpers.assert_eq(picker.confirm("open_url", "picked"), true)
				helpers.assert_eq(#world.writes, 0, "nothing is bound before the parameter")
				helpers.assert_eq(world.deferred[1].delay, 7)
				helpers.assert_eq(world.deferred[1].name, "menu_keyboard_slots.action_parameter")
				world.prompt_answer = committed
				helpers.assert_eq(Ports.run_deferred(world), committed)
				local prompt = world.prompt
				helpers.assert_eq({ prompt.binding, prompt.action, prompt.spec, prompt.picked, prompt.transaction },
					{ "kb:secondary_a", "open_url", "url", "picked", "commit" })
				helpers.assert_eq(world.redraws, committed and 1 or 0)
				helpers.assert_eq(#world.checked, committed and 1 or 0)
			end)
		end
	end)

	helpers.it("gives the parameter prompt the slot's own write, read and restore", function()
		Ports.with_menu(function(ui, world)
			local ctx = Ports.context(world)
			ctx.updateMenu = nil
			edit_slot(ui, world, ctx).confirm("open_url")
			world.prompt_answer = true
			Ports.run_deferred(world, 1)
			local mutation = world.prompt.mutation
			helpers.assert_eq(mutation.publishes_assignment, true)
			helpers.assert_eq(mutation.key, "secondary_a")
			helpers.assert_eq(mutation.section, require("settings.engine.keys").KEY.SHORTCUTS_KEYBOARD)
			helpers.assert_eq(mutation.read(), "lookup")
			helpers.assert_eq(mutation.apply("e1", "o1"), true)
			helpers.assert_eq(world.writes[1], { "secondary_a", "open_url", "e1", "o1" })
			helpers.assert_eq(mutation.restore("previous", "e2", "o2"), true)
			helpers.assert_eq(world.writes[2], { "secondary_a", "previous", "e2", "o2" })
			world.refuse_write = true
			helpers.assert_eq(mutation.apply(), false)
			helpers.assert_eq(mutation.restore("previous"), false)
		end)
	end)
end)

helpers.describe("keyboard slot menu: the input-source warning", function()
	helpers.it("names the slot, after a delay, and opens the settings on its button", function()
		Ports.with_menu(function(ui, world)
			world.conflicts = { "60" }
			helpers.assert_eq(ui.warn_if_input_source_conflict("secondary_a"), true)
			helpers.assert_eq(world.checked[1], { { "ctrl" }, "space:secondary_a" })
			helpers.assert_eq(#world.dialogs, 0)
			helpers.assert_eq(world.deferred[1].delay, 9)
			helpers.assert_eq(world.deferred[1].name, "menu_keyboard_slots.input_source_conflict")
			local i18n = require("core.i18n.engine.i18n")
			world.clicked = i18n.get("button.open_settings")
			Ports.run_deferred(world)
			local dialog = world.dialogs[1]
			helpers.assert_eq(dialog[1], i18n.get("dialog.keyboard_shortcut.input_source_conflict_title"))
			helpers.assert_eq(dialog[2],
				string.format(i18n.get("dialog.keyboard_shortcut.input_source_conflict_body"), "Slot secondary_a"))
			helpers.assert_eq({ dialog[3], dialog[4], dialog[5] },
				{ i18n.get("button.open_settings"), i18n.get("button.ok"), "warning" })
			helpers.assert_eq(world.opened, { "prefs:url" })
			helpers.assert_eq({ world.errors, world.warnings }, { 0, 1 })
		end)
	end)

	helpers.it("opens nothing for another button and reports a dialog that fails", function()
		Ports.with_menu(function(ui, world)
			world.conflicts = { "60", "61" }
			ui.warn_if_input_source_conflict("secondary_a")
			Ports.run_deferred(world)
			helpers.assert_eq(world.opened, {})
			helpers.assert_eq(world.errors, 0)
			world.dialog_raises = true
			Ports.run_deferred(world, 1)
			helpers.assert_eq(world.opened, {})
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("answers false for a slot with no chord and warns of nothing", function()
		Ports.with_menu(function(ui, world)
			helpers.assert_eq(ui.warn_if_input_source_conflict("unbindable"), false)
			helpers.assert_eq(#world.checked, 0)
		end)
	end)
end)
