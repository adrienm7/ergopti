--- tests/unit/menu/ui/shortcuts/test_menu_wrap_symbols.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu — Wrapping Symbols
--- DESCRIPTION:
--- « Symboles encadrants » of shortcuts/ui/menu/shortcuts.lua: the families and
--- their ticks and counts, the user's own pairs, the two prompts that add one,
--- and the pairs the typing tap reads while a change is being saved.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.menu_desk")

local case, logged = Desk.case, Desk.logged

local OK, CANCEL = "T:button.ok", "T:button.cancel"

--- The wrap rows of a fresh build: the toggle, then the symbols submenu.
local function provide(world)
	Desk.build(world)
	return Desk.root(world).providers.wrap_symbols_menu()
end

--- The symbols submenu: its frame row.
local function submenu(world)
	local rows = provide(world)
	return rows[#rows]
end

--- The first row holding this text in its label.
local function find(rows, text)
	for _, row in ipairs(rows) do
		if row.label and row.label:find(text, 1, true) then return row end
	end
	return nil
end

--- Clicks « add » with these prompt answers.
local function add(world, answers)
	world.answers = answers
	return find(submenu(world).items, "wrap_symbols_add_custom").action()
end

helpers.describe("the wrapping symbols submenu", function()
	case("counts the symbols that wrap, on the frame and on each family", function(world)
		world.state.wrap_symbol_states = { ["("] = false }
		world.state.custom_wrap_symbols = { { left = "<", right = ">" }, { left = "" }, "junk", { right = "x" },
			{ left = "~" } }
		local frame = submenu(world)
		helpers.assert_eq(frame.label, "T:menu.shortcuts.wrap_symbols (4)")
		helpers.assert_nil(frame.disabled)
		local brackets = find(frame.items, "group.brackets")
		helpers.assert_eq(brackets.label, "T:group.brackets (1)  ( ) [ ]")
		helpers.assert_nil(brackets.checked)
		helpers.assert_nil(brackets.items[4].checked)
		helpers.assert_eq(brackets.items[5].checked, true)
		local plain = find(frame.items, "wrap_symbols_title")
		helpers.assert_eq(plain.label, "T:menu.shortcuts.wrap_symbols_title (1)  *")
		helpers.assert_eq(plain.checked, true)
	end)

	case("grays the frame while Shortcuts is off", function(world)
		world.state.shortcuts = false
		helpers.assert_eq(submenu(world).disabled, true)
	end)

	case("lists each pair of the user once, ticked, with its own delete row", function(world)
		world.state.custom_wrap_symbols = { { left = "<", right = ">" }, { left = "~", right = "" },
			{ left = "=", right = 3 }, "junk", { left = "" }, { left = "#", right = "#" } }
		local items = submenu(world).items
		local labels, header = {}, nil
		for index, row in ipairs(items) do
			if row.label == "S:menu.shortcuts.wrap_symbols_custom_header" then header = index end
			if header and index > header then labels[#labels + 1] = row.label end
		end
		helpers.assert_eq(labels, { "< … >", "~", "=", "#", "T:menu.shortcuts.wrap_symbols_add_custom" })
		helpers.assert_eq(items[header - 1], { separator = true }, "the section is set apart")
		local pair = find(items, "< … >")
		helpers.assert_eq(pair.checked, true)
		helpers.assert_eq(pair.items[1].label, "T:button.delete")
		helpers.assert_eq(pair.items[1].action(), true)
		helpers.assert_eq(world.state.custom_wrap_symbols[1].left, "~")
		helpers.assert_eq(world.saves, 1)
		helpers.assert_eq(world.updates, 1)
	end)

	case("deletes the last pair of the list", function(world)
		world.state.custom_wrap_symbols = { { left = "<", right = ">" }, { left = "~" } }
		helpers.assert_eq(find(submenu(world).items, "~").items[1].action(), true)
		helpers.assert_eq(world.state.custom_wrap_symbols, { { left = "<", right = ">" } })
	end)

	case("refuses to delete a pair that is already gone, without a log", function(world)
		world.state.custom_wrap_symbols = { { left = "<", right = ">" } }
		local row = find(submenu(world).items, "< … >")
		world.state.custom_wrap_symbols = {}
		helpers.assert_eq(row.items[1].action(), false)
		helpers.assert_eq(world.saves, 0)
		helpers.assert_eq(#world.logged, 0, "a canceled change is no error")
	end)
end)

helpers.describe("the wrapping symbols submenu (2)", function()
	case("ticks and unchecks every symbol, one family, or one symbol", function(world)
		local function states() return world.state.wrap_symbol_states end
		local items = submenu(world).items
		helpers.assert_eq(find(items, "uncheck_all").action(), true)
		helpers.assert_eq(states(), { ["("] = false, ["["] = false, ["*"] = false })
		helpers.assert_eq(find(items, "wrap_symbols_check_all").action(), true)
		helpers.assert_eq(states(), { ["("] = true, ["["] = true, ["*"] = true })
		local family = find(items, "group.brackets").items
		helpers.assert_eq(family[2].action(), true)
		helpers.assert_eq(states(), { ["("] = false, ["["] = false, ["*"] = true })
		helpers.assert_eq(family[1].action(), true)
		helpers.assert_eq(states(), { ["("] = true, ["["] = true, ["*"] = true })
		helpers.assert_eq(family[4].action(), true)
		helpers.assert_eq(states()["("], false)
		helpers.assert_eq(family[4].action(), true)
		helpers.assert_eq(states()["("], true)
		world.state.custom_wrap_symbols = { { left = "<", right = ">" } }
		helpers.assert_eq(find(items, "restore_recommended").action(), true)
		helpers.assert_eq(states(), {})
		helpers.assert_eq(world.state.custom_wrap_symbols, {})
	end)

	case("keeps the previous pairs and says why when the save refuses", function(world)
		world.save_answer = false
		helpers.assert_eq(find(submenu(world).items, "uncheck_all").action(), false)
		helpers.assert_eq(world.state.wrap_symbol_states, {})
		helpers.assert_eq(world.updates, 0)
		helpers.assert_true(logged(world, "error", "Wrap preference mutation did not commit: preference save refused"))
	end)

	case("grays every change while one is being saved", function(world)
		local during
		world.ctx.save_prefs = function()
			local items = submenu(world).items
			during = { find(items, "uncheck_all").disabled, find(items, "add_custom").disabled }
			return true
		end
		local items = submenu(world).items
		helpers.assert_nil(find(items, "uncheck_all").disabled)
		helpers.assert_eq(find(items, "uncheck_all").action(), true)
		helpers.assert_eq(during, { true, true })
	end)

	case("hands the typing tap the saved pairs until the new ones are acknowledged", function(world)
		provide(world)
		local tap = submenu(world) and world.wrap_getter
		helpers.assert_eq(tap("("), { "(", {}, {} })
		world.state.custom_wrap_symbols = { { left = "<", right = ">" } }
		local during
		world.ctx.save_prefs = function()
			during = world.wrap_getter("(")
			return true
		end
		helpers.assert_eq(find(submenu(world).items, "uncheck_all").action(), true)
		helpers.assert_eq(during[2], {}, "the unsaved choice is not typed with")
		helpers.assert_eq(during[3], { { left = "<", right = ">" } })
		helpers.assert_eq(world.wrap_getter("(")[2]["("], false)
		world.state.wrap_symbol_states, world.state.custom_wrap_symbols = nil, nil
		helpers.assert_eq(world.wrap_getter("x"), { "x", {}, {} })
	end)

	case("draws the submenu without a getter owner or stored tables", function(world)
		world.shortcuts.set_wrap_pairs_getter = nil
		world.state.wrap_symbol_states, world.state.custom_wrap_symbols = "bad", nil
		helpers.assert_eq(submenu(world).label, "T:menu.shortcuts.wrap_symbols (3)")
	end)
end)

helpers.describe("the wrapping symbols submenu (3)", function()
	for _, frame in ipairs({ "wrap_symbols_global_controls", "wrap_symbols_group_controls",
		"wrap_symbols_custom_separator", "wrap_symbols_custom_controls", "wrap_symbols_add_controls" }) do
		case("draws no partial submenu without " .. frame, function(world)
			world.state.custom_wrap_symbols = { { left = "<", right = ">" } }
			world.missing_frame = frame
			helpers.assert_eq(submenu(world).items, {})
		end)
	end

	case("draws no wrap rows without their frame", function(world)
		world.missing_frame = "shortcut_wrap_frame"
		helpers.assert_nil(provide(world))
	end)
end)

helpers.describe("adding a wrapping pair", function()
	case("asks for both symbols and saves the pair", function(world)
		helpers.assert_eq(add(world, { { OK, "<" }, { OK, ">" } }), true)
		helpers.assert_eq(world.state.custom_wrap_symbols, { { left = "<", right = ">" } })
		helpers.assert_eq(world.prompts[1], { kind = "symbol", "T:dialog.shortcuts.wrap_symbol_title",
			"T:dialog.shortcuts.wrap_symbol_prompt", false, OK, CANCEL })
		helpers.assert_eq(world.prompts[2], { kind = "symbol", "T:dialog.shortcuts.wrap_symbol_close_title",
			"T:dialog.shortcuts.wrap_symbol_close_prompt", true, OK, CANCEL })
	end)

	case("closes with the opening symbol when the closing one is left empty", function(world)
		helpers.assert_eq(add(world, { { OK, "~" }, { OK, "" } }), true)
		helpers.assert_eq(world.state.custom_wrap_symbols, { { left = "~", right = "~" } })
	end)

	case("asks again after a symbol of more than one character", function(world)
		helpers.assert_eq(add(world, { { OK, "ab" }, { OK, "<" }, { OK, "cd" }, { OK, ">" } }), true)
		helpers.assert_eq(world.state.custom_wrap_symbols, { { left = "<", right = ">" } })
		helpers.assert_eq(world.alerts, {
			{ "T:dialog.shortcuts.wrap_symbol_title", "T:dialog.shortcuts.wrap_symbol_invalid", "T:button.retry" },
			{ "T:dialog.shortcuts.wrap_symbol_close_title", "T:dialog.shortcuts.wrap_symbol_invalid",
				"T:button.retry" },
		})
	end)

	case("takes no empty opening symbol", function(world)
		helpers.assert_eq(add(world, { { OK, "" }, { CANCEL } }), false)
		helpers.assert_eq(#world.alerts, 1)
		helpers.assert_eq(#world.prompts, 2)
	end)

	for name, stopped in pairs({
		["the first prompt is canceled"] = { shown = 1, { CANCEL, "<" }, { OK, ">" } },
		["the first prompt gives no text"] = { shown = 1, { OK }, { OK, ">" } },
		["the second prompt is canceled"] = { shown = 2, { OK, "<" }, { CANCEL, ">" } },
		["the second prompt gives no text"] = { shown = 2, { OK, "<" }, { OK } },
	}) do
		case("adds nothing when " .. name, function(world)
			helpers.assert_eq(add(world, { table.unpack(stopped) }), false)
			helpers.assert_eq(#world.prompts, stopped.shown)
			helpers.assert_eq(world.state.custom_wrap_symbols, {})
			helpers.assert_eq(world.saves, 0)
		end)
	end

	case("says which prompt failed", function(world)
		helpers.assert_eq(add(world, { { raise = "no window" } }), false)
		helpers.assert_true(logged(world, "error", "The wrap symbol prompt failed: no window."))
		helpers.assert_eq(add(world, { { OK, "<" }, { raise = "gone" } }), false)
		helpers.assert_true(logged(world, "error", "The closing wrap symbol prompt failed: gone."))
		helpers.assert_eq(world.saves, 0)
	end)
end)
