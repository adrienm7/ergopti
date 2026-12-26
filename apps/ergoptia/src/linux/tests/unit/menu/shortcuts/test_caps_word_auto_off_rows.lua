--- tests/unit/menu/shortcuts/test_caps_word_auto_off_rows.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Rows — Unit Tests (Linux)
--- DESCRIPTION:
--- « CapsWord : désactivation automatique »: the delay, the delimiters, the key
--- kinds and the pointer kinds show what is stored, and a click stores the
--- opposite, redraws, or says that it could not be saved.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T, H = World.T, World.H


local TITLE = T("menu.caps_word.title") .. " (4)"

--- The rows of the group.
local function group(w) return assert(w.find(TITLE), "the CapsWord group is drawn").menu end

helpers.describe("CapsWord auto-off rows (Linux)", function()
	helpers.it("show the stored delay, delimiters, key kinds and pointer kinds", function()
		World.open(nil, function(w)
			local rows = group(w)
			helpers.assert_contains(rows[1].title, "5 " .. T("menu.caps_word.idle_timeout_unit"))
			local below = {}
			for index = 2, #rows do below[#below + 1] = rows[index] end
			helpers.assert_eq(w.titles(below), table.concat({ "-", H("menu.caps_word.terminators_header") .. "!",
				T("end.space") .. "*", "-", T("end.minus"), "-", H("menu.caps_word.keys_header") .. "!",
				T("kind.arrows") .. "*", T("kind.escape"), "-", H("menu.caps_word.pointer_header") .. "!",
				T("kind.left") .. "*", T("kind.scroll"), T("kind.tilt") .. " — " .. T("kind.no_tilt") .. "!" }, "\n"))
			local tilt = rows[#rows]
			helpers.assert_eq({ tilt.checked, tilt.tooltip }, { false, T("kind.no_tilt") }, "an unseen kind is never ticked")
			helpers.assert_nil(tilt.fn)
			helpers.assert_eq(w.took(), "refresh", "a hand edit of the file is read at each build")
		end)
	end)

	helpers.it("store the opposite of what each row shows, and redraw", function()
		local cases = { [T("end.space")] = "terminator space false", [T("end.minus")] = "terminator minus true",
			[T("kind.arrows")] = "key kind arrows false", [T("kind.escape")] = "key kind escape true",
			[T("kind.left")] = "pointer left_click false", [T("kind.scroll")] = "pointer scroll true",
			["10 " .. T("menu.caps_word.idle_timeout_unit")] = "idle 10" }
		for title, stored in pairs(cases) do
			World.open(nil, function(w)
				w.took()
				w.click(title, group(w))
				helpers.assert_eq(w.took(), stored)
				helpers.assert_eq({ w.redraws, #w.errors }, { 1, 0 }, title)
			end)
		end
	end)

	helpers.it("answer whether the change was stored", function()
		World.open(nil, function(w)
			local click = w.find(T("end.minus"), group(w)).fn
			helpers.assert_eq(click(), true)
			w.caps_outcome = nil
			helpers.assert_eq(click(), false)
			helpers.assert_eq(w.errors, { T("save.failed") .. "|" .. T("common.error_title") })
			helpers.assert_eq(w.redraws, 1, "a refused change redraws nothing")
			w.caps_outcome, w.ctx.on_menu_changed = true, nil
			helpers.assert_eq(click(), true, "without a menu to redraw")
			for title, setter in pairs({ [T("kind.arrows")] = "set_key_kind", [T("kind.left")] = "set_pointer" }) do
				helpers.assert_eq(w.find(title, group(w)).fn(), true, setter)
			end
			helpers.assert_eq(w.contexts.caps_word_auto_off_group.commands.caps_word_idle_timeout(3), true)
		end)
	end)

	helpers.it("lose their separators, not their delimiters, when the boundary is withdrawn", function()
		World.open({ templates = { hotstrings_parameter_boundary = function() return nil end } }, function(w)
			local rows = w.providers.caps_word_auto_off_group.caps_word_terminators()
			helpers.assert_eq(w.titles(rows), T("end.space") .. "*\n" .. T("end.minus"))
		end)
	end)

	helpers.it("are absent, with the reason logged, when a CapsWord engine cannot load", function()
		for _, name in ipairs({ "shortcuts.engine.caps_word_auto_off", "keyboard.engine.caps_word_auto_off" }) do
			World.open({ modules = { [name] = World.BROKEN } }, function(w)
				helpers.assert_nil(w.groups.shortcuts_menu.caps_word_auto_off(), name)
				helpers.assert_contains(w.logged("error"), "CapsWord auto-off settings unavailable")
			end)
		end
	end)
end)
