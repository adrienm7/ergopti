--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_slot_space.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Slot Space
--- DESCRIPTION:
--- Which slots the menu offers, the chord and the label of each, and what the
--- user is told when the shared key catalogue cannot be read: no slot is made
--- up and one line says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local function ids(list)
	local out = {}
	for i, entry in ipairs(list) do out[i] = entry.id end
	return out
end

local function by_id(list, id)
	for _, entry in ipairs(list) do
		if entry.id == id then return entry end
	end
end





-- ================================
-- ================================
-- ======= 1/ Offered slots =======
-- ================================
-- ================================

helpers.describe("keyboard shortcut slots: the groups", function()
	helpers.it("offers every catalogue key of a group, and the ★ key in the Ctrl group only", function()
		desk.run(nil, function(subject)
			local ctrl = ids(subject.available_slots("secondary_"))
			helpers.assert_eq({ table.unpack(ctrl, 1, 5) },
				{ "secondary_a", "secondary_b", "secondary_space", "secondary_quote", "secondary_odd_one" })
			helpers.assert_eq(ctrl[#ctrl], "secondary_star")
			for _, prefix in ipairs({ "secondary_shift_", "alt_", "primary_", "primary_shift_" }) do
				for _, id in ipairs(ids(subject.available_slots(prefix))) do
					helpers.assert_true(id ~= "secondary_star", prefix)
					helpers.assert_eq(id:sub(1, #prefix), prefix)
				end
			end
			local rows = subject.available_slots("alt_")
			helpers.assert_eq(by_id(rows, "alt_a").label, "A")
			helpers.assert_eq(by_id(rows, "alt_quote").label, "quote", "a key without a label shows its id")
		end)
	end)

	helpers.it("names an unknown group and offers nothing for it", function()
		desk.run(nil, function(subject, ctx)
			for _, prefix in ipairs({ "nope_", "secondary_a" }) do
				helpers.assert_eq(subject.available_slots(prefix), {})
				helpers.assert_true(desk.logged(ctx,
					"error: available_slots(): '" .. prefix .. "' is not a slot prefix."))
			end
		end)
	end)

	helpers.it("gives each slot its own modifiers and key", function()
		desk.run(nil, function(subject)
			for slot, expected in pairs({
				secondary_a = { { "ctrl" }, "a" },
				secondary_shift_a = { { "ctrl", "shift" }, "a" },
				primary_shift_space = { { "cmd", "shift" }, "space" },
				alt_b = { { "alt" }, "b" },
				secondary_star = { { "ctrl" } },
			}) do
				local mods, key = subject.get_slot_chord(slot)
				helpers.assert_eq(mods, expected[1], slot)
				helpers.assert_eq(key, expected[2], slot)
			end
			helpers.assert_eq({ subject.get_slot_chord("unknown_a") }, {})
			helpers.assert_eq({ subject.get_slot_chord(nil) }, {})
			helpers.assert_eq({ subject.get_slot_chord(12) }, {})
		end)
	end)

	helpers.it("lists only the assigned slots of a group, in catalogue order", function()
		local store = { secondary_b = "copy", secondary_a = "paste", secondary_space = "none", alt_a = "cut" }
		desk.run({ store = store }, function(subject)
			local rows = subject.assigned_slots("secondary_")
			helpers.assert_eq(ids(rows), { "secondary_a", "secondary_b", "secondary_star" })
			helpers.assert_eq(rows[1].action, "paste")
			helpers.assert_eq(rows[1].label, "A", "the picker row carries the key's catalogue label")
			helpers.assert_eq(subject.get_action("secondary_space"), "none")
			helpers.assert_eq(subject.get_action("secondary_odd_one"), "none")
		end)
	end)
end)





-- =========================
-- =========================
-- ======= 2/ Labels =======
-- =========================
-- =========================

local function glyphs()
	local KeyNames = require("platform.input.keycodes.key_names")
	return KeyNames.macos_symbol("ctrl"), KeyNames.macos_symbol("shift"), KeyNames.macos_symbol("cmd")
end

helpers.describe("keyboard shortcut slots: labels", function()
	helpers.it("writes modifiers as glyphs, then the key", function()
		desk.run(nil, function(subject)
			local ctrl, shift, cmd = glyphs()
			helpers.assert_eq(subject.get_slot_label("secondary_a"), ctrl .. " A")
			helpers.assert_eq(subject.get_slot_label("secondary_shift_a"), ctrl .. " " .. shift .. " A")
			helpers.assert_eq(subject.get_slot_label("primary_odd_one"), cmd .. " Odd",
				"the catalogue label of the key")
			helpers.assert_eq(subject.get_slot_label("primary_quote"), cmd .. " '", "a named key shows its own name")
			helpers.assert_eq(subject.get_slot_label("primary_zed"), cmd .. " Zed", "a key outside the catalogue")
			helpers.assert_eq(subject.get_slot_label("no_prefix_here"), "no_prefix_here")
		end)
	end)

	helpers.it("shows a named key under its translated name", function()
		desk.run(nil, function(subject)
			local label = subject.get_slot_label("secondary_space")
			local ctrl = glyphs()
			helpers.assert_eq(label:sub(1, #ctrl + 1), ctrl .. " ")
			helpers.assert_true(label ~= ctrl .. " Space", "translated, not the catalogue label: " .. label)
		end)
	end)

	helpers.it("shows the ★ key, with the reason while it is unavailable", function()
		desk.run(nil, function(subject, ctx)
			local ctrl = glyphs()
			helpers.assert_eq(subject.get_slot_label("secondary_star"), ctrl .. " ★")
			helpers.assert_eq(subject.configure_star_slot({ paused = function() return false end,
				inhibited = function() return false end }), true)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.get_slot_label("secondary_star"), ctrl .. " ★", "no reason, no note")
			ctx.star_reason = "not_typed"
			local label = subject.get_slot_label("secondary_star")
			desk.contains(label, ctrl .. " ★ (")
			desk.contains(label, "star_slot_reason.not_typed")
		end)
	end)
end)

helpers.describe("keyboard shortcut slots: labels, continued", function()
	helpers.it("labels a physical key by its modifiers and position", function()
		desk.run(nil, function(subject)
			local ctrl, shift, cmd = glyphs()
			local label = subject.get_slot_label("physical_ctrl_shift_super_KeyJ")
			local KeyNames = require("platform.input.keycodes.key_names")
			local name = KeyNames.physical_label("KeyJ", "macos", require("core.i18n.engine.i18n").get)
			helpers.assert_eq(label, table.concat({ ctrl, shift, cmd, name }, " "))
		end)
	end)

	helpers.it("heads each group with its modifiers' own names", function()
		desk.run(nil, function(subject)
			local KeyNames = require("platform.input.keycodes.key_names")
			local get = require("core.i18n.engine.i18n").get
			for _, group in ipairs(subject.SLOT_GROUPS) do
				local modifiers = subject.get_slot_chord(group.prefix .. "a")
				helpers.assert_eq(subject.get_keyboard_group_modifiers_label(group),
					KeyNames.modifiers_label(modifiers, "macos", get), group.prefix)
				helpers.assert_eq(subject.get_keyboard_group_label(group),
					KeyNames.fill(group.group_key, KeyNames.modifiers_heading(modifiers, "macos", get), get))
			end
		end)
	end)

	helpers.it("keys each group's menu rows by its modifiers", function()
		desk.run(nil, function(subject)
			local rows = {}
			for _, group in ipairs(subject.SLOT_GROUPS) do
				rows[#rows + 1] = { group.prefix, group.group_key, group.add_key }
			end
			local function row(prefix, name)
				return { prefix, "menu.shortcuts." .. name .. "_group", "menu.shortcuts." .. name .. "_add" }
			end
			helpers.assert_eq(rows, { row("alt_", "alt"), row("secondary_", "ctrl"),
				row("secondary_shift_", "ctrl_shift"), row("primary_", "cmd"), row("primary_shift_", "cmd_shift"),
				row("primary_secondary_", "cmd_ctrl") })
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ An unreadable catalogue =======
-- ==========================================
-- ==========================================

helpers.describe("keyboard shortcut slots: an unreadable catalogue", function()
	for label, raw in pairs({ missing = false, garbled = "{ not json", scalar = "7", keyless = '{"keys":3}' }) do
		helpers.it("offers nothing and says so once when the catalogue is " .. label, function()
			desk.run({ catalogue_raw = raw }, function(subject, ctx)
				local first = pcall(subject.available_slots, "alt_")
				local second, detail = pcall(subject.available_slots, "alt_")
				helpers.assert_eq({ first, second }, { false, false })
				desk.contains(tostring(detail), "keyboard modifier catalogue unavailable")
				helpers.assert_eq(desk.problems(ctx), { "error: Shared key catalogue unreadable at "
					.. "shortcuts/data/actions/modifier_chords.json — no slots can be offered." })
				helpers.assert_eq(ctx.catalogue_reads, 1, "a failed read is not repeated on every menu rebuild")
				local owned, why = pcall(subject.set_action, "alt_a", "copy")
				helpers.assert_eq({ owned, why }, { true, false })
			end)
		end)
	end

	for message, edit in pairs({
		["keyboard modifier catalogue lacks macOS metadata"] = function(c) c.platforms.macos = nil end,
		["keyboard modifier catalogue lacks the native modifiers"] = function(c)
			c.platforms.macos.modifiers = nil
		end,
		["native modifier alias unavailable"] = function(c) c.platforms.macos.modifiers[1].hammerspoon = nil end,
		["ordinary modifier is not owned"] = function(c) table.remove(c.platforms.macos.modifiers, 1) end,
	}) do
		helpers.it("names the defect: " .. message, function()
			desk.run({ edit_catalogue = edit }, function(subject)
				local ok, detail = pcall(subject.available_slots, "alt_")
				helpers.assert_eq(ok, false)
				desk.contains(tostring(detail), message)
			end)
		end)
	end
end)

return true
