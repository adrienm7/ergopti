--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_lines.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Lines
--- DESCRIPTION:
--- Proves what the prediction tooltip hands to the renderer for its lines: each
--- piece and its style, the shortcut column beside them, and the footer's keys.
---
--- WHY:
--- The column repeats each line unseen so that a chord sits on its row; a piece
--- styled apart from its line moves the chord. Texts are ten points a byte here,
--- twelve in bold, so each width is a sum the reader can redo.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local with_owner = Scenarios.with_owner
local accepted = Scenarios.accepted
local text_of = Scenarios.text_of
local MAIN = { name = "Main", size = 14 }
local BOLD = { name = "Bold", size = 14 }
local HINT = { name = "Main", size = 11 }
local GAP = { name = "Main", size = 4 }
local ITALIC = { name = "Main", size = 14, traits = { italic = true } }
local CENTER = { alignment = "center" }
local RIGHT = { alignment = "right" }
local CUT = { lineBreak = "truncateTail" }
local show = Scenarios.paint

local CORRECTED = { chunks = { { type = "equal", text = "ab" }, { type = "insert", text = "cd" } }, nw = "ef", has_corrections = true }

helpers.describe("prediction tooltip blocks: the lines", function()
	helpers.it("colours the selected line by role and greys the others, with their corrections in bold", function()
		with_owner(function(owner, world)
			local C = world.config.colors
			helpers.assert_eq(show(owner, { CORRECTED, CORRECTED }, { shortcut = "none" }), true)
			helpers.assert_eq(world.drawn.preds.pieces, {
				{ "> ", { font = MAIN, color = C.cursor } },
				{ "ab", { font = MAIN, color = C.unsel_gray } }, { "cd", { font = MAIN, color = C.corr_sel } },
				{ " ef", { font = MAIN, color = C.nw_sel } },
				{ "\n", { font = GAP, color = C.invis } },
				{ "~", { font = MAIN, color = C.invis } },
				{ "ab", { font = MAIN, color = C.unsel_gray } }, { "cd", { font = BOLD, color = C.unsel_gray } },
				{ " ef", { font = BOLD, color = C.unsel_gray } },
			})
			helpers.assert_eq({ world.drawn.labels_st, world.drawn.line_limit }, {})
			helpers.assert_eq(world.drawn.SP, " ")
		end)
	end)

	helpers.it("reserves the width of the bold form a line takes when it is not selected", function()
		with_owner(function(owner, world)
			show(owner, { CORRECTED }, { shortcut = "none" })
			-- "> abcd ef" upright, a break, then "~ab" upright and "cd ef" in bold, 12 points a byte.
			helpers.assert_eq(world.drawn.preds_w, 90 + 10 + 30 + 60)
		end)
	end)

	helpers.it("writes each shown frame with its counts, and none for a refused one", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" }, { nw = "b" } }, { reserved = 3 })
			local records = world.logged("debug")
			helpers.assert_eq({ records[#records][1], records[#records][2] }, { 2, 3 })
			show(owner, { { nw = "a" } }, { enabled = false })
			helpers.assert_eq(world.logged("debug"), {})
		end)
	end)

	helpers.it("draws a waiting slot and an empty prediction in italics", function()
		with_owner(function(owner, world)
			local C = world.config.colors
			show(owner, { { nw = "" } }, { shortcut = "none", reserved = 2 })
			helpers.assert_eq(world.drawn.preds.pieces, {
				{ "> ", { font = MAIN, color = C.cursor } }, { "…", { font = ITALIC, color = C.unsel_gray } },
				{ "\n", { font = GAP, color = C.invis } },
				{ "~", { font = MAIN, color = C.invis } }, { "slot", { font = ITALIC, color = C.loading } },
			})
		end)
	end)

	helpers.it("selects no waiting slot, and keeps a slot for each prediction received", function()
		with_owner(function(owner, world)
			show(owner, {}, { reserved = 2 })
			helpers.assert_eq(text_of(world.drawn.preds), "~slot\n~slot")
			helpers.assert_eq(owner.is_visible(), true)
			show(owner, { { nw = "a" }, { nw = "b" }, { nw = "c" } }, { reserved = 2 })
			helpers.assert_eq(text_of(world.drawn.preds), "> a\n~b\n~c")
			show(owner, "predictions", { reserved = "2" })
			helpers.assert_eq(text_of(world.drawn.preds), "~slot\n~slot")
			show(owner, { { nw = "a" } }, { reserved = 0 })
			helpers.assert_eq(text_of(world.drawn.preds), "> a")
			show(owner, { { nw = "a" }, { nw = "b" }, { nw = "c" } }, { reserved = 1 })
			helpers.assert_eq(world.drawn_state.reserved_count, 1)
			show(owner, { { nw = "a" } }, { reserved = 1.5, index = 1 })
			helpers.assert_eq(world.drawn_state.reserved_count, 1)
		end)
	end)
end)

helpers.describe("prediction tooltip blocks: the lines (2)", function()
	helpers.it("indents by the setting", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" }, { nw = "b" } }, { indent = 2, index = 2 })
			helpers.assert_eq(text_of(world.drawn.preds), "~a\n  > b")
			show(owner, { { nw = "a" }, { nw = "b" } })
			helpers.assert_eq(text_of(world.drawn.preds), "> a\n~b")
		end)
	end)

	helpers.it("draws nothing for a disabled call, and hides when there is nothing to show", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" } })
			world.take()
			helpers.assert_eq(show(owner, { { nw = "b" } }, { enabled = false }), false)
			helpers.assert_eq({ #world.take(), owner.is_visible() }, { 0, true })
			for _, case in ipairs({ { {}, nil }, { {}, 0 }, { nil, nil } }) do
				show(owner, { { nw = "a" } })
				world.take()
				helpers.assert_eq(show(owner, case[1], { reserved = case[2] }), false)
				helpers.assert_eq({ world.take(), owner.is_visible() }, { { "hide" }, false })
			end
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("an empty answer of a lost or foreign request hides nothing", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" } }, { session = "mine" })
			world.take()
			show(owner, {}, { session = "other", guard = function() return true end })
			show(owner, {}, { session = "mine", guard = function() return false end })
			helpers.assert_eq({ #world.take(), owner.is_visible() }, { 0, true })
			world.logs = {}
			show(owner, {}, { session = "mine", guard = function() return true end })
			helpers.assert_eq({ owner.is_visible(), #world.logged("debug") }, { false, 1 })
		end)
	end)

	helpers.it("reports a missing canvas and shows nothing", function()
		with_owner(function(owner, world)
			world.renderer.canvas = nil
			helpers.assert_eq(show(owner, { { nw = "a" } }), false)
			local errors = world.logged("error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq(errors[1].message:match(":%d+: (.*)%.$"), "the prediction tooltip canvas is unavailable")
			helpers.assert_eq(world.take(), { "hide" })
		end)
	end)

	helpers.it("builds a selected line for the diff of an accepted text, or its fallback", function()
		with_owner(function(owner, world)
			local C = world.config.colors
			helpers.assert_eq(owner.make_diff_styled(CORRECTED.chunks, "ef", "fallback").pieces, {
				{ "ab", { font = MAIN, color = C.unsel_gray } }, { "cd", { font = MAIN, color = C.corr_sel } },
				{ " ef", { font = MAIN, color = C.nw_sel } },
			})
			helpers.assert_eq(text_of(owner.make_diff_styled("chunks", 12, "fallback")), "12")
			helpers.assert_eq(owner.make_diff_styled({}, nil, "fallback").pieces, { { "fallback", nil } })
			helpers.assert_eq(text_of(owner.make_diff_styled(nil, "", 7)), "7")
			world.config.fonts = nil
			helpers.assert_eq(text_of(owner.make_diff_styled(CORRECTED.chunks, "ef", "fallback")), "fallback")
		end)
	end)
end)

helpers.describe("prediction tooltip blocks: the shortcut column", function()
	helpers.it("repeats each line unseen before its chord, right-aligned", function()
		with_owner(function(owner, world)
			local C = world.config.colors
			show(owner, { { nw = "a" } }, { shortcut = "alt+ctrl", reserved = 2 })
			local unseen = { font = MAIN, color = C.invis, paragraphStyle = RIGHT }
			helpers.assert_eq(world.drawn.labels_st.pieces, {
				{ "> ", unseen }, { "a", unseen }, { "CTRL+ALT+1", { font = HINT, color = C.cmd_dim, paragraphStyle = RIGHT } },
				{ "\n", { font = GAP, color = C.invis } },
				{ "~", unseen }, { "slot", { font = ITALIC, color = C.invis, paragraphStyle = RIGHT } },
			})
		end)
	end)

	helpers.it("shows Alt by default, a digit alone for an empty chord, and nothing when off", function()
		for _, case in ipairs({ { nil, "> aALT+1\n~bALT+2" }, { "", "> a1\n~b2" }, { "\226\128\139", "> a1\n~b2" }, { "none", nil } }) do
			with_owner(function(owner, world)
				show(owner, { { nw = "a" }, { nw = "b" } }, { shortcut = case[1] })
				helpers.assert_eq(text_of(world.drawn.labels_st), case[2])
			end)
		end
	end)

	helpers.it("widens the panel by the widest chord behind its gap, within the limit", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" }, { nw = "b" } }, { shortcut = "ctrl" })
			-- Lines: "> a", "~a", "~b", "> b" and three breaks; chords: "CTRL+1", a break, "CTRL+2".
			helpers.assert_eq({ world.drawn.preds_w, world.drawn.line_limit }, { 130 + 16 + 130, nil })
			local word = ("w"):rep(60)
			show(owner, { { nw = word } }, { shortcut = "" })
			-- The two renderings of the line are measured as one text: 62 + 1 + 61 bytes.
			helpers.assert_eq(world.drawn.preds_w, 800)
			helpers.assert_eq(world.drawn.line_limit, 800 - 16 - 10)
			helpers.assert_eq(world.drawn_state.fixed_width, 800)
		end)
	end)

	helpers.it("cuts the lines, and leaves the chord alone in its column, once they are too long", function()
		with_owner(function(owner, world)
			local C = world.config.colors
			show(owner, { { nw = ("w"):rep(90) } }, { shortcut = "" })
			helpers.assert_eq(world.drawn.preds.pieces[1], { "> ", { font = MAIN, color = C.cursor, paragraphStyle = CUT } })
			helpers.assert_eq(world.drawn.preds.pieces[2][2].paragraphStyle, CUT)
			helpers.assert_eq(text_of(world.drawn.labels_st), "> 1")
		end)
		with_owner(function(owner, world)
			show(owner, { { nw = "" } }, { shortcut = "", reserved = 60 })
			helpers.assert_eq(world.drawn.line_limit ~= nil, true)
			helpers.assert_eq(world.drawn.preds.pieces[2][2].paragraphStyle, CUT)
		end)
	end)
end)

helpers.describe("prediction tooltip blocks: the footer", function()
	helpers.it("names the accept key alone for one row, and both ways to move for several", function()
		with_owner(function(owner, world)
			local ui = world.config.llm_ui
			ui.hint_nav_left_keys, ui.hint_nav_right_keys = "left_shift+tab", "right_shift+tab"
			local names = require("platform.input.keycodes.key_names")
			local get = require("core.i18n.engine.i18n").get
			local tab = names.combo_label("tab", "macos", get)
			local left = names.combo_label("left_shift+tab", "macos", get)
			local right = names.combo_label("right_shift+tab", "macos", get)
			local style = { font = HINT, color = world.config.colors.hint, paragraphStyle = CENTER }
			show(owner, { { nw = "a" } })
			helpers.assert_eq(world.drawn.hint_st.pieces, { { "<llm.tooltip.hint_accept_single " .. tab .. ">", style } })
			show(owner, { { nw = "a" }, { nw = "b" } }, { nav_mods = { "none" } })
			helpers.assert_eq(world.drawn.hint_st.pieces, { { left .. " < <llm.tooltip.hint_accept_center " .. tab .. "> > " .. right, style } })
			for _, case in ipairs({ { nil, "" }, { "", "" }, { "X", "X + " } }) do
				helpers.assert_eq(owner.footer_hints(ui, case[1]), {
					accept_single = "<llm.tooltip.hint_accept_single " .. tab .. ">",
					accept_center = "<llm.tooltip.hint_accept_center " .. tab .. ">",
					left = "<llm.tooltip.hint_or:" .. left .. "," .. case[2] .. "UP>",
					right = "<llm.tooltip.hint_or:" .. right .. "," .. case[2] .. "DOWN>",
				})
			end
		end)
	end)

	helpers.it("spells the navigation modifiers with their glyphs, and skips one that names no key", function()
		for _, case in ipairs({
			{ {}, "" }, { nil, "" }, { "cmd", "" }, { { "none" }, "none" }, { { { "none" } }, "none" },
			{ { "cmd" }, "⌘" }, { { "ctrl", { "alt", 3 }, 4 }, "⌃⌥" }, { { "none", "cmd" }, "⌘", 1 },
			{ { "fn", "cmd" }, "<key_name.fn>⌘" }, { { "bogus", "shift" }, "⇧", 1 },
		}) do
			with_owner(function(owner, world)
				show(owner, { { nw = "a" }, { nw = "b" } }, { nav_mods = case[1] })
				helpers.assert_eq(world.drawn_state.nav_mod_str, case[2])
				local warnings = world.logged("warn")
				helpers.assert_eq(#warnings, case[3] or 0)
				if case[3] then helpers.assert_eq(warnings[1][1], case[2] == "⇧" and "bogus" or "none") end
			end)
		end
	end)
end)

return true
