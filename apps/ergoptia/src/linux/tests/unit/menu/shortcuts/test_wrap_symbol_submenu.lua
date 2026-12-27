--- tests/unit/menu/shortcuts/test_wrap_symbol_submenu.lua

--- ==============================================================================
--- MODULE: Wrap-Symbol Submenu Edits — Unit Tests (Linux)
--- DESCRIPTION:
--- « Symboles encadrants »: check or uncheck every symbol, one family or one
--- symbol, restore the catalogue, add a custom pair and delete it. The menu is
--- drawn again only once a change is committed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T, H = World.T, World.H


local ENABLE, DISABLE = T("menu.shortcuts.wrap_symbols_check_all"), T("menu.shortcuts.wrap_symbols_uncheck_all")
local RESTORE, ADD = T("common.restore_recommended"), T("menu.shortcuts.wrap_symbols_add_custom")
local CUSTOM = H("menu.shortcuts.wrap_symbols_custom_header")
local DASH = "-  U+002D"

--- The rows of the wrap-symbol submenu, whatever count its title shows.
local function wrap_rows(w)
	local prefix = T("menu.shortcuts.wrap_symbols") .. " ("
	for _, row in ipairs(w.rows) do
		if row.title:sub(1, #prefix) == prefix then return row.menu, row.title end
	end
	return nil
end

--- The rows of one family.
local function family(w, key)
	for _, row in ipairs(wrap_rows(w)) do
		if row.title:sub(1, #T(key)) == T(key) then return row.menu, row end
	end
	return nil
end

--- The stored choices as text, in a stable order.
local function choices(w)
	local out = {}
	for _, pair in ipairs({ World.PAREN, World.QUOTE, World.DASH }) do
		out[#out + 1] = pair.left .. "=" .. tostring(w.manager.states[pair.left])
	end
	for _, pair in ipairs(w.manager.custom) do out[#out + 1] = pair.left .. pair.right end
	return table.concat(out, " ")
end

--- Opens a world holding two custom pairs.
local function with_custom(body)
	World.open({ setup = function(w)
		w.manager.custom = { { left = "<", right = ">" }, { left = "|", right = "|" } }
	end }, body)
end

helpers.describe("wrap-symbol submenu (Linux)", function()
	helpers.it("draws the controls, the families, the custom pairs then the add row", function()
		with_custom(function(w)
			local rows, title = wrap_rows(w)
			helpers.assert_eq(title, T("menu.shortcuts.wrap_symbols") .. " (4)", "two families' symbols on, two custom pairs")
			helpers.assert_eq(w.titles(rows), table.concat({ ENABLE, DISABLE, RESTORE, "-",
				T("wrap.brackets") .. " (2)  ( ) \"*", T("menu.shortcuts.wrap_symbols_title") .. " (0)  -", "-",
				CUSTOM .. "!", "< … >*", "|*", ADD }, "\n"))
			helpers.assert_eq(w.titles(family(w, "wrap.brackets")),
				table.concat({ ENABLE, DISABLE, "-", "( … )*", '"*' }, "\n"))
			helpers.assert_eq(w.titles(family(w, "menu.shortcuts.wrap_symbols_title")),
				table.concat({ ENABLE, DISABLE, "-", DASH }, "\n"))
			helpers.assert_eq(select(2, family(w, "menu.shortcuts.wrap_symbols_title")).checked, false)
			helpers.assert_eq(w.titles(w.find("< … >").menu), T("button.delete"))
		end)
	end)

	helpers.it("names each row by an entry a menu reference can hold", function()
		with_custom(function(w)
			local Entries = require("menu.engine.rows.row_entries")
			local encode = require("core.text.engine.utils_core").percent_encode
			for title, entry in pairs({ ["( … )"] = "(", ['"'] = '"', [DASH] = "-" }) do
				helpers.assert_eq(Entries.of(w.find(title, wrap_rows(w))), encode(entry), title)
				helpers.assert_eq(Entries.is_switch(w.find(title, wrap_rows(w))), true, title .. " is a switch")
			end
			helpers.assert_eq(Entries.of(w.find("< … >")), encode("<"))
			helpers.assert_eq(Entries.is_switch(w.find("< … >")), false, "a custom pair has no off state")
			helpers.assert_eq(Entries.of(select(2, family(w, "wrap.brackets"))), encode("wrap.brackets"))
			helpers.assert_eq(Entries.of(select(2, family(w, "menu.shortcuts.wrap_symbols_title"))),
				encode("menu.shortcuts.wrap_symbols_title"))
		end)
	end)
end)

helpers.describe("wrap-symbol choices (Linux)", function()
	helpers.it("checks, unchecks and restores through its global and family rows", function()
		local cases = {
			{ row = ENABLE, stored = '(=true "=true -=true <> ||' },
			{ row = DISABLE, stored = '(=false "=false -=false <> ||' },
			{ row = RESTORE, stored = '(=nil "=nil -=nil', from = true },
			{ row = ENABLE, key = "menu.shortcuts.wrap_symbols_title", stored = '(=nil "=nil -=true <> ||' },
			{ row = DISABLE, key = "wrap.brackets", stored = '(=false "=false -=nil <> ||' },
			{ row = "( … )", key = "wrap.brackets", stored = '(=false "=nil -=nil <> ||' },
			{ row = DASH, key = "menu.shortcuts.wrap_symbols_title", stored = '(=nil "=nil -=true <> ||' },
		}
		for _, case in ipairs(cases) do
			with_custom(function(w)
				if case.from then w.manager.states = { ["("] = false, ["-"] = true } end
				w.build()
				local rows = case.key and family(w, case.key) or wrap_rows(w)
				helpers.assert_eq(w.click(case.row, rows), true, case.row .. " reports its commit")
				helpers.assert_eq(choices(w), case.stored, case.row)
				helpers.assert_eq(w.redraws, 1, case.row .. " redraws the menu once")
			end)
		end
	end)

	helpers.it("switches a symbol from its stored state, not from the drawn one", function()
		World.open(nil, function(w)
			local paren = w.find("( … )")
			paren.fn()
			helpers.assert_eq(w.manager.states["("], false)
			paren.fn()
			helpers.assert_eq(w.manager.states["("], true, "the second click of the same menu switches it back")
			w.manager.states["("] = false
			w.build()
			helpers.assert_eq(w.find("( … )").checked, false)
			helpers.assert_eq(select(2, family(w, "wrap.brackets")).checked, false, "a family with one symbol off is unchecked")
			helpers.assert_eq(select(2, wrap_rows(w)), T("menu.shortcuts.wrap_symbols") .. " (1)")
		end)
	end)

	helpers.it("deletes the custom pair of its row and no other", function()
		with_custom(function(w)
			helpers.assert_eq(w.click(T("button.delete"), w.find("|", wrap_rows(w)).menu), true)
			helpers.assert_eq(choices(w), '(=nil "=nil -=nil <>')
			helpers.assert_eq(w.redraws, 1)
		end)
	end)

	helpers.it("refuses to delete a custom pair the list no longer holds there", function()
		for _, now in ipairs({ {}, { { left = "<", right = "]" } }, { { left = "[", right = ">" } } }) do
			with_custom(function(w)
				local delete = w.find("< … >").menu[1]
				w.manager.custom = now
				helpers.assert_eq(delete.fn(), false)
				helpers.assert_eq(#w.manager.custom, #now, "nothing is removed")
				helpers.assert_eq(w.redraws, 0)
			end)
		end
	end)
end)

helpers.describe("adding a wrap symbol (Linux)", function()
	helpers.it("adds a custom pair from two questions, the closing one optional", function()
		for typed, stored in pairs({ ["»"] = "«»", [""] = "««" }) do
			World.open(nil, function(w)
				helpers.assert_eq(w.click(ADD), true)
				local first = w.asked[1]
				helpers.assert_eq({ first.title, first.prompt, first.initial, first.hidden, first.accept },
					{ T("dialog.shortcuts.wrap_symbol_title"), T("dialog.shortcuts.wrap_symbol_prompt"), "", false, "symbol" })
				first.answer("«")
				local second = w.asked[2]
				helpers.assert_eq({ second.title, second.prompt, second.initial, second.hidden, second.accept },
					{ T("dialog.shortcuts.wrap_symbol_close_title"), T("dialog.shortcuts.wrap_symbol_close_prompt"), "", false,
						"symbol-or-empty" })
				helpers.assert_eq(w.redraws, 0, "nothing is stored before the second answer")
				helpers.assert_eq(second.answer(typed), true)
				helpers.assert_eq(choices(w), '(=nil "=nil -=nil ' .. stored)
				helpers.assert_eq(w.redraws, 1)
				second.answer("]")
				helpers.assert_eq(#w.manager.custom, 2, "a further pair is appended")
			end)
		end
	end)

	helpers.it("asks again after an answer that is not one symbol, and stops on Cancel", function()
		World.open(nil, function(w)
			w.click(ADD)
			for _, wrong in ipairs({ "ab", "" }) do
				local asked = #w.asked
				w.asked[asked].answer(wrong)
				helpers.assert_eq(w.errors[#w.errors],
					T("dialog.shortcuts.wrap_symbol_invalid") .. "|" .. T("dialog.shortcuts.wrap_symbol_title"))
				helpers.assert_eq(#w.asked, asked + 1, "the same question comes back")
				helpers.assert_eq({ w.asked[asked + 1].title, w.asked[asked + 1].prompt, w.asked[asked + 1].accept },
					{ w.asked[1].title, w.asked[1].prompt, "symbol" })
			end
			w.asked[3].answer("(")
			helpers.assert_eq(#w.asked, 4, "a symbol leads to the closing question")
			w.asked[4].answer("ab")
			helpers.assert_eq(w.asked[5].accept, "symbol-or-empty")
			w.asked[5].answer(nil)
			helpers.assert_eq({ #w.asked, #w.errors, #w.manager.custom, w.redraws }, { 5, 3, 0, 0 })
		end)
	end)

	helpers.it("reports a question that could not open", function()
		World.open(nil, function(w)
			w.prompt_opens = false
			helpers.assert_eq(w.click(ADD), false)
		end)
	end)
end)

helpers.describe("wrap symbols the store refuses (Linux)", function()
	helpers.it("leaves the menu as it is when the store refuses a change", function()
		World.open(nil, function(w)
			for _, answer in ipairs({ false, "later" }) do
				w.sc.commit_wrap_choices = function() return answer end
				helpers.assert_eq(w.click(ENABLE), false)
				helpers.assert_eq(w.redraws, 0)
			end
		end)
	end)

	helpers.it("stores a change without a menu to redraw", function()
		World.open(nil, function(w)
			w.ctx.on_menu_changed = nil
			helpers.assert_eq(w.click(ENABLE), true)
			helpers.assert_eq(w.manager.states["-"], true)
		end)
	end)

	helpers.it("grays every control when the manager cannot store the choices", function()
		World.open(nil, function(w)
			w.lines = {}
			w.sc.get_wrap_choices = function() return nil end
			w.build()
			helpers.assert_eq(w.logged("error"), "", "an unreadable store is not a missing one")
			for _, title in ipairs({ ENABLE, DISABLE, RESTORE, ADD, "( … )", DASH }) do
				helpers.assert_eq(w.find(title, wrap_rows(w)).disabled, true, title .. " is grayed")
			end
			helpers.assert_nil(w.find(DASH).fn)
			helpers.assert_eq(select(2, wrap_rows(w)), T("menu.shortcuts.wrap_symbols") .. " (2)", "the defaults are shown")
			local rows = w.providers.shortcuts_menu.wrap_symbols_menu()[1].items
			helpers.assert_eq(rows[1].action(), false, "a click that still arrives is refused")
			for _, key in ipairs({ "wrap_symbols_global_controls", "wrap_symbols_group_controls", "wrap_symbols_add_controls" }) do
				for command, run in pairs(w.commands[key]) do
					helpers.assert_eq(run(), false, command .. " refuses by itself, whatever drew its row")
				end
			end
			helpers.assert_eq({ #w.asked, w.redraws, next(w.manager.states) }, { 0, 0, nil })
		end)
	end)

	helpers.it("reports a manager without wrap choices and still draws what it can", function()
		for _, missing in ipairs({ "get_wrap_choices", "commit_wrap_choices", "get_wrap_groups" }) do
			World.open({ setup = function(w) w.sc[missing] = nil end }, function(w)
				helpers.assert_contains(w.logged("error"), "The shortcuts owner has no wrap-symbol choices", missing)
				helpers.assert_eq(w.find(T("wrap.brackets") .. " (2)  ( ) \"") ~= nil, missing ~= "get_wrap_groups")
				helpers.assert_eq(w.find(ADD) ~= nil, true)
				helpers.assert_eq(w.find(ADD).disabled, missing == "get_wrap_choices" or nil)
			end)
		end
	end)

	helpers.it("draws an empty submenu rather than half of one when a template is withdrawn", function()
		local none = function() return nil end
		local one = function() return { { label = "Alone", disabled = true } } end
		for key, rows in pairs({ wrap_symbols_global_controls = none, wrap_symbols_group_controls = none,
			wrap_symbols_custom_separator = none, wrap_symbols_custom_controls = none, wrap_symbols_add_controls = none,
			[1] = one }) do
			with_custom(function(w)
				w.templates[key == 1 and "wrap_symbols_add_controls" or key] = rows
				w.build()
				helpers.assert_eq(#wrap_rows(w), 0, tostring(key))
			end)
		end
	end)
end)
