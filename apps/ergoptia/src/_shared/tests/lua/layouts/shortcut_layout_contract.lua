--- _shared/tests/lua/layouts/shortcut_layout_contract.lua

--- ==============================================================================
--- MODULE: Shortcuts of Another Layout Contract
--- DESCRIPTION:
--- Replays shortcut_layout_vectors.json, which the Windows emulation replays too
--- (windows/tests/unit/layouts/engine/test_shortcut_layout.ahk), and pins the
--- [layout] shortcut_layout setting. Registered by the emulation contract, which
--- owns the compiled layouts and the press notation.
--- ==============================================================================

local ShortcutLayout = require("layouts.engine.emulation.shortcut_layout")
local Fixture = require("tests.lua.layouts.keylayout.keylayout_emulation_fixture")

local M = {}

--- The chord letter of each accented key.
local function accented_cases(helpers)
	helpers.it("resolves each accented letter to the pick, else to the layout's own letter", function()
		local letters = { grave = "è", acute = "é", star = "★" }
		local choices = { grave = { letter = "z" }, acute = {}, star = {} }
		helpers.assert_eq({ ShortcutLayout.accented_choices(choices, letters, { grave = "k", acute = "s" }) },
			{ { ["è"] = "z", ["é"] = "s" }, { ["è"] = true } }, "only the pick counts as picked")
		helpers.assert_eq({ ShortcutLayout.accented_choices(choices, letters) }, { { ["è"] = "z" }, { ["è"] = true } })
	end)

	helpers.it("refuses choices it cannot resolve", function()
		local needs, resolved = "The accented shortcuts need the choices and their letters.", "The accented shortcut grave has no resolved choice."
		local letters = { grave = "è" }
		local resolve = ShortcutLayout.accented_choices
		Fixture.assert_raises(helpers, needs, resolve, nil, letters)
		Fixture.assert_raises(helpers, needs, resolve, {}, nil)
		Fixture.assert_raises(helpers, "The layout's accented shortcut letters are a table.", resolve, { grave = {} }, letters, "s")
		Fixture.assert_raises(helpers, resolved, resolve, {}, letters)
		Fixture.assert_raises(helpers, resolved, resolve, { grave = { letter = 5 } }, letters)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param tools table { model(id), press(session, text), rows, json(path under _shared) }.
function M.register(helpers, tools)
	local Emulation = require("layouts.engine.composer.keylayout_emulation")

	helpers.describe("shortcuts of another layout (shared contract)", function()
		accented_cases(helpers)

		helpers.it("(shortcut-layout) sends the shortcuts of the chosen layout and types the same", function()
			local letters = { e_grave = "è", e_circ = "ê", e_acute = "é", a_grave = "à", star = "★" }
			local own = tools.json("layouts/data/ergopti_shortcut_letters.json").letters
			local reads = 0
			local function read()
				reads = reads + 1
				return tools.json("layouts/data/shortcut_layouts.json")
			end
			local corpus = tools.json("tests/corpus/layouts/shortcut_layout_vectors.json")
			for _, vector in ipairs(corpus.vectors) do
				local choices = {}
				for id in pairs(letters) do choices[id] = { letter = vector.picked and vector.picked[id] or nil } end
				local live = Emulation.new_session(tools.model(vector.layout), tools.rows)
				local accented, picked = ShortcutLayout.accented_choices(choices, letters,
					vector.layout:match("^ergopti") and own or nil)
				Emulation.configure(live, { base = true, alt_gr = true, layout = { emulate_number_row = true,
					emulate_top_row = true, emulate_home_row = true, emulate_bottom_row = true },
					number_row = "native", edges = false, accented = accented, accented_picked = picked,
					shortcut_cells = ShortcutLayout.cells(vector.choice, read) })
				local decision, text = tools.press(live, vector.press)
				if vector.types then
					helpers.assert_eq(decision, Emulation.TYPE, vector.id .. " types")
					helpers.assert_eq(text, vector.types, vector.id)
				else
					helpers.assert_eq(decision == Emulation.SHORTCUT and text or "", vector.sends, vector.id)
				end
			end
			reads = 0
			helpers.assert_nil(ShortcutLayout.cells("own", read), "the layout's own shortcuts replace nothing")
			helpers.assert_eq(reads, 0, "and read no table")
			helpers.assert_true(not pcall(ShortcutLayout.cells, "dvorak", read), "an unknown choice is refused")
			helpers.assert_true(not pcall(ShortcutLayout.cells, "qwerty", function() return {} end), "a table without it too")
		end)

		helpers.it("(shortcut-layout) the setting is read, defaults to the layout's own and refuses another value", function()
			local Settings = require("layouts.engine.emulation.settings")
			local default_for = require("menu.engine.manifest_reader").default_for
			helpers.assert_eq(Settings.resolve({}, default_for).shortcut_layout, "own", "the default")
			helpers.assert_eq(Settings.resolve({ layout = { shortcut_layout = "AZERTY" } }, default_for).shortcut_layout,
				"azerty", "the manifest's spelling")
			local reported = {}
			local settings = Settings.resolve({ layout = { shortcut_layout = "dvorak" } }, default_for,
				function(segments) reported[#reported + 1] = table.concat(segments, ".") end)
			helpers.assert_eq(settings.shortcut_layout, "own", "an unknown layout reads as the default")
			helpers.assert_eq(reported[1], "layout.shortcut_layout", "and is reported")
			local written, refused = nil, 0
			local logger = { error = function() refused = refused + 1 end }
			local function publish(values) written = values return true end
			helpers.assert_true(Settings.set_shortcut_layout("qwerty", publish, logger, "test"), "a choice is published")
			helpers.assert_eq(written["layout.shortcut_layout"], "qwerty", "at its path")
			helpers.assert_eq(Settings.set_shortcut_layout("dvorak", publish, logger, "test"), false, "another is refused")
			helpers.assert_eq(refused, 1, "and logged")
		end)
	end)
end

return M
