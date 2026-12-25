--- tests/unit/layouts/ui/test_keyboard_slot_groups.lua

--- ==============================================================================
--- MODULE: Keyboard Slot Menu — The Group Rows
--- DESCRIPTION:
--- Each modifier group: its count, its built-in rows, its restore and clear, and
--- what a greyed section refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.layouts.keyboard_slot_ports")

--- The first clickable rows of a group: restore then clear.
local function scope_rows(group)
	local actions = {}
	for _, row in ipairs(group.items) do
		if row.action then actions[#actions + 1] = row end
	end
	return actions[1], actions[2]
end

helpers.describe("keyboard slot menu: group rows", function()
	helpers.it("counts the bound slots and keeps the built-in rows of its modifier", function()
		Ports.with_menu(function(ui, world)
			world.bound.secondary_a, world.bound.secondary_b = "lookup", "open_url"
			local fixed = { { label = "Built in" } }
			local rows = ui.provide_rows(Ports.context(world), nil, { secondary_ = fixed })
			local labels = require("menu.engine.labels")
			helpers.assert_eq(rows[1].label, "Group secondary_ (" .. labels.fmt_count(2) .. ")")
			helpers.assert_eq(rows[2].label, "Group alt_ (" .. labels.fmt_count(0) .. ")")
			helpers.assert_nil(rows[1].disabled)
			helpers.assert_eq(#rows[1].items, #rows[2].items + 4, "one built-in row, its separator, two slots")
			local found = {}
			for _, row in ipairs(rows[1].items) do
				if row.label == "Built in" then found.fixed = true end
				if row.label and row.label:find("Slot secondary_a", 1, true) then
					helpers.assert_contains(row.label, "L:lookup")
					helpers.assert_nil(row.disabled)
					found.first = true
				end
				if row.label and row.label:find("Slot secondary_b", 1, true) then
					helpers.assert_contains(row.label, "open_url", "an action without a label keeps its name")
					found.second = true
				end
			end
			helpers.assert_eq(found, { fixed = true, first = true, second = true })
			helpers.assert_eq(world.errors, 0)
		end)
	end)

	helpers.it("lists the raw action when the registry names none", function()
		Ports.with_menu(function(ui, world)
			world.bound.secondary_a = "lookup"
			local ctx = Ports.context(world)
			ctx.gestures = nil
			local rows = ui.provide_rows(ctx, nil)
			local labelled = false
			for _, row in ipairs(rows[1].items) do
				labelled = labelled or (row.label ~= nil and row.label:find("lookup", 1, true) ~= nil)
			end
			helpers.assert_true(labelled)
		end)
	end)

end)

helpers.describe("keyboard slot menu: the group's controls", function()
	helpers.it("narrows restore and clear to its own group and answers their result", function()
		Ports.with_menu(function(ui, world)
			local ctx = Ports.context(world)
			local applied, answer = {}, true
			ctx.apply_keyboard_group_scope = function(prefix, mode)
				applied[#applied + 1] = { prefix, mode }
				return answer
			end
			local restore, clear = scope_rows(ui.provide_rows(ctx, nil)[2])
			helpers.assert_eq(restore.action(), true)
			helpers.assert_eq(clear.action(), true)
			helpers.assert_eq(applied, { { "alt_", "recommended" }, { "alt_", "clear" } })
			answer = "yes"
			helpers.assert_eq(restore.action(), false, "only a true acknowledgement counts")
			ctx.apply_keyboard_group_scope = nil
			helpers.assert_eq(clear.action(), false)
		end)
	end)

	helpers.it("greys every row and refuses every action of a disabled section", function()
		Ports.with_menu(function(ui, world)
			world.bound.secondary_a = "lookup"
			local ctx = Ports.context(world)
			local applied = 0
			ctx.apply_keyboard_group_scope = function() applied = applied + 1; return true end
			local group = ui.provide_rows(ctx, true)[1]
			helpers.assert_eq(group.disabled, true)
			for _, row in ipairs(group.items) do
				if row.action then
					local answer = row.action()
					helpers.assert_eq(row.disabled, true, row.label)
					if not row.label:find("Slot ", 1, true) then helpers.assert_eq(answer, false, row.label) end
				end
			end
			helpers.assert_eq(applied, 0)
			helpers.assert_eq(#world.pickers, 1, "only the assigned row still opens its editor")
		end)
	end)

end)

helpers.describe("keyboard slot menu: every group and its editors", function()
	helpers.it("gives every modifier group one Add row for its own slots", function()
		for _, prefix in ipairs({ "alt_", "secondary_", "secondary_shift_", "primary_", "primary_shift_" }) do
			Ports.with_menu(function(ui, world)
				world.groups = { { prefix = prefix } }
				local rows = ui.provide_rows(Ports.context(world), nil)
				helpers.assert_eq(#rows, 1, prefix)
				rows[1].items[#rows[1].items].action()
				helpers.assert_eq(world.pickers[1].options.items[1].id, prefix .. "a")
			end)
		end
	end)

	helpers.it("lets another window open the editor of a bound slot", function()
		Ports.with_menu(function(ui, world)
			world.bound.secondary_b = "lookup"
			ui.provide_rows(Ports.context(world), nil)
			local editors = require("keyboard.engine.setting_editors")
			helpers.assert_eq(editors.open({ family = "shortcut", slot = "secondary_b" }), true)
			helpers.assert_eq(world.pickers[1].options.presentation_suffix, "Slot secondary_b")
		end)
	end)

	helpers.it("answers no rows at all when a declared frame is refused", function()
		Ports.with_menu(function(ui, world)
			local renderer = require("menu.engine.manifest_menu")
			local real = renderer.template_rows
			for _, broken in ipairs({ 1, 2 }) do
				local calls, before = 0, world.errors
				renderer.template_rows = function(...)
					calls = calls + 1
					local rows = real(...)
					if calls == broken then table.remove(rows) end
					return rows
				end
				local ok, rows = pcall(ui.provide_rows, Ports.context(world), nil)
				renderer.template_rows = real
				helpers.assert_true(ok, tostring(rows))
				helpers.assert_eq(rows, {}, "frame " .. broken)
				helpers.assert_eq(world.errors, before + 1)
			end
		end)
	end)
end)
