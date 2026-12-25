--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_information.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Information Row
--- DESCRIPTION:
--- Proves the information row, the latencies measured over a chain of requests,
--- and the width reserved for the longest row that can still come.
---
--- WHY:
--- The panel's width is fixed before the last timing is known; a text reserved
--- too narrow is clipped only at the end of a slow request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local with_owner = Scenarios.with_owner
local text_of = Scenarios.text_of
local INFO = { name = "Main", size = 9 }
local CENTER = { alignment = "center" }
local show = Scenarios.paint

helpers.describe("prediction tooltip blocks: the information row", function()
	helpers.it("names the model alone until a timing is known, and nothing without either", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" } }, { info = "Model" })
			helpers.assert_eq(world.drawn.info_st.pieces, { { "Model", { font = INFO, color = world.config.colors.info_bar, paragraphStyle = CENTER } } })
			for _, info in ipairs({ "", 3, false }) do
				show(owner, { { nw = "a" } }, { info = info or nil })
				helpers.assert_nil(world.drawn.info_st)
			end
		end)
	end)

	helpers.it("set_timing writes the known timings in the row's own style, or clears it", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" } }, { info = "Model" })
			for _, case in ipairs({
				{ 1500, 2340, "Model — ⏱ 1.50 s — 2.34 s" }, { 1500, nil, "Model — ⏱ 1.50 s" },
				{ nil, 23400, "Model — ⏱ 23.40 s" }, { 0, 0, "Model" }, { -1, -1, "Model" }, { 1, 0.5, "Model — ⏱ 0.00 s — 0.00 s" },
				{ "1500", "2340", "Model" }, { nil, nil, "Model" },
			}) do
				helpers.assert_eq(owner.set_timing(case[1], case[2]), true)
				helpers.assert_eq({ world.partial.n, world.partial[1] }, { 2, 6 })
				helpers.assert_eq(world.partial[2].pieces, { { case[3], { font = INFO, color = world.config.colors.info_bar, paragraphStyle = CENTER } } })
			end
			for _, info in ipairs({ "", false }) do
				show(owner, { { nw = "a" } }, { info = info or nil })
				helpers.assert_eq(owner.set_timing(1500, nil), true)
				helpers.assert_eq(text_of(world.partial[2]), "⏱ 1.50 s")
			end
			helpers.assert_eq(owner.set_timing(nil, nil), true)
			helpers.assert_eq(world.partial, table.pack(6, nil))
		end)
	end)

	helpers.it("set_timing answers whether the native row changed", function()
		with_owner(function(owner, world)
			for _, timing in ipairs({ 1500, false }) do
				for _, answer in ipairs({ false, 1 }) do
					world.answers.set_element_text = answer
					helpers.assert_eq(owner.set_timing(timing or nil), false)
				end
				world.hooks.set_element_text = function() error("dead canvas") end
				helpers.assert_eq(owner.set_timing(timing or nil), false)
				helpers.assert_eq(#world.logged("error"), 1)
				world.hooks.set_element_text = nil
			end
		end)
	end)
end)

helpers.describe("prediction tooltip blocks: the information row (2)", function()
	helpers.it("measures the first text once a chain, and the last one when it completes", function()
		with_owner(function(owner, world)
			helpers.assert_eq(owner.set_chain_start(1000), true)
			world.epoch = 1001.5
			show(owner, { { nw = "a" } }, { info = "Model", session = "s" })
			helpers.assert_eq(world.latencies, { { "tooltip_llm", "prediction.display", 1500, 900 }, { "tooltip.show_predictions", 77 } })
			helpers.assert_eq(text_of(world.drawn.info_st), "Model — ⏱ 1.50 s")
			world.epoch = 1002.25
			show(owner, { { nw = "ab" } }, { info = "Model", session = "s" })
			helpers.assert_eq(text_of(world.drawn.info_st), "Model — ⏱ 1.50 s", "the first text's time does not move")
			helpers.assert_eq(#world.latencies, 3)
			world.epoch = 1009
			helpers.assert_eq(owner.mark_chain_complete(), true)
			helpers.assert_eq(text_of(world.partial[2]), "Model — ⏱ 1.50 s — 2.25 s", "the end is the last text, not the call")
			show(owner, { { nw = "ab" } }, { info = "Model", session = "s" })
			helpers.assert_eq(text_of(world.drawn.info_st), "Model — ⏱ 1.50 s — 2.25 s")
			owner.hide()
			helpers.assert_eq(owner.set_chain_start(1010), true)
			world.epoch = 1010.5
			show(owner, { { nw = "a" } }, { info = "Model" })
			helpers.assert_eq(text_of(world.drawn.info_st), "Model — ⏱ 0.50 s", "a new chain forgets the previous timings")
			world.partial = nil
			world.answers.set_element_text = false
			helpers.assert_eq(owner.mark_chain_complete(), false)
		end)
	end)

	helpers.it("writes the start, the first text and the end of a chain", function()
		with_owner(function(owner, world)
			local function written()
				local records = world.logged("debug")
				return { table.unpack(records[1], 1, records[1].n) }
			end
			owner.mark_chain_complete()
			helpers.assert_eq(written(), {})
			owner.set_chain_start(1000)
			helpers.assert_eq(written(), { 1000 })
			world.epoch = 1001.5
			show(owner, { { nw = "a" } }, { session = "s" })
			helpers.assert_eq(written(), { 1500 })
			world.epoch = 1002.25
			show(owner, { { nw = "ab" } }, { session = "s" })
			world.logged("debug")
			owner.mark_chain_complete()
			helpers.assert_eq(written(), { 1500, 2250 })
		end)
	end)

	helpers.it("times a chain that ended before any text, and none that never started", function()
		with_owner(function(owner, world)
			helpers.assert_eq(select("#", owner.mark_chain_complete()), 0)
			helpers.assert_nil(world.partial)
			show(owner, { { nw = "a" } })
			helpers.assert_eq(#world.latencies, 1, "no chain, no latency to judge")
			owner.set_chain_start(1000)
			world.epoch = 1003
			helpers.assert_eq(owner.mark_chain_complete(), true)
			helpers.assert_eq(text_of(world.partial[2]), "⏱ 3.00 s — 3.00 s")
		end)
	end)

	helpers.it("refuses a chain start that is no number and keeps the chain", function()
		with_owner(function(owner, world)
			owner.set_chain_start(1000)
			helpers.assert_eq(select("#", owner.set_chain_start("1001")), 0)
			helpers.assert_eq(world.logged("error")[1][1], "string")
			world.epoch = 1002
			show(owner, { { nw = "a" } })
			helpers.assert_eq(text_of(world.drawn.info_st), "⏱ 2.00 s")
		end)
	end)
end)

helpers.describe("prediction tooltip blocks: the reserved width", function()
	-- The longest line of the row: "Model — ⏱ 999.00 s — 999.00 s".
	local SIZED_INFO = #"Model — ⏱ 999.00 s — 999.00 s" * 10

	--- Shows one row whose three texts have known lengths and answers the width.
	local function width(world, owner, word, info, prepare)
		if prepare then prepare(world) end
		helpers.assert_eq(show(owner, { { nw = word } }, { info = info, shortcut = "none" }), true)
		return world.drawn_state.fixed_width
	end

	--- The footer's width for one row.
	local function hint_width(world) return #text_of(world.drawn.hint_st) * 10 end

	helpers.it("keeps the lines' width when the joined footer fits in it", function()
		with_owner(function(owner, world)
			world.config.layout.llm_max_content_width = 90000
			local word = ("w"):rep(200)
			-- Both renderings measured together: "> " + word, a break, "~" + word.
			helpers.assert_eq(width(world, owner, word, "Model"), (2 + 200 + 1 + 1 + 200) * 10)
		end)
	end)

	helpers.it("takes the widest footer text, timings included, when the joined one does not fit", function()
		with_owner(function(owner, world)
			local got = width(world, owner, "a", "Model")
			helpers.assert_eq(got, math.max(hint_width(world), SIZED_INFO))
			helpers.assert_eq(got > 60, true)
			local long = ("Model"):rep(30)
			helpers.assert_eq(width(world, owner, "a", long), (#long - 5) * 10 + SIZED_INFO)
		end)
	end)

	helpers.it("compares the joined footer with the lines to the point", function()
		with_owner(function(owner, world)
			world.config.layout.llm_max_content_width = 90000
			show(owner, { { nw = "a" } }, { info = "Model", shortcut = "none" })
			-- hint, " | ", then the sized information.
			local joined = hint_width(world) + 30 + SIZED_INFO
			local word = ("w"):rep((joined / 10 - 4) // 2)
			local lines = (2 * #word + 4) * 10
			helpers.assert_eq(joined - lines <= 10, true)
			local widest = math.max(hint_width(world), SIZED_INFO)
			local got = width(world, owner, word, "Model")
			helpers.assert_eq(got, math.max(lines, widest))
			helpers.assert_eq(got, lines)
		end)
	end)

	helpers.it("reserves the timings alone when no model is named", function()
		with_owner(function(owner, world)
			local got = width(world, owner, "a", nil)
			helpers.assert_eq(got, math.max(hint_width(world), #"⏱ 999.00 s — 999.00 s" * 10))
		end)
	end)

	helpers.it("measures the known timings when they are longer than the reserved ones", function()
		with_owner(function(owner, world)
			world.epoch = 10000000
			owner.set_chain_start(0)
			local got = width(world, owner, "a", ("Model"):rep(30))
			helpers.assert_eq(got, #(("Model"):rep(30) .. " — ⏱ 10000000.00 s — 999.00 s") * 10)
			owner.mark_chain_complete()
			got = width(world, owner, "a", ("Model"):rep(30))
			helpers.assert_eq(got, #(("Model"):rep(30) .. " — ⏱ 10000000.00 s — 10000000.00 s") * 10)
		end)
	end)

	helpers.it("measures each text of a frame once", function()
		with_owner(function(owner, world)
			show(owner, { { nw = "a" } }, { info = "Model", shortcut = "" })
			-- Lines and chords for the sizing and for the drawing, hint, information, the two joined.
			helpers.assert_eq(world.measured, 7)
		end)
	end)
end)

return true
