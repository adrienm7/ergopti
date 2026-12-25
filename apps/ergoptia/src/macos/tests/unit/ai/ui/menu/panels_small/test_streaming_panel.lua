--- tests/unit/ai/ui/menu/panels_small/test_streaming_panel.lua

--- ==============================================================================
--- MODULE: Streaming Panel Behaviour
--- DESCRIPTION:
--- Pins the display submenu's rows and breaks, one at a time, each fact its
--- checkboxes and indentation choice prove against the live owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu.panels_small_fixture")

local INFO = "menu.llm.show_info_bar"
local TOKENS = "menu.llm.show_streaming"
local ALL = "menu.llm.show_all_at_once"
local INDENT = "menu.llm.indent_label"

local function build(world, overrides)
	return world.panel("streaming").build(world.ctx(overrides))
end

local function row_of(rows, prefix)
	return assert(Fixture.row(rows, prefix), prefix .. " is absent")
end

local function offset(rows, value)
	local prefix = value == 0 and "menu.llm.indent_none" or string.format("%+d ", value)
	return assert(Fixture.row(row_of(rows, INDENT).menu, prefix), "offset " .. value .. " is absent")
end

local function guarded(world, index)
	local options = world.transactions[index or 1]
	helpers.assert_eq(world.guards[options.publication_guard], { path = Fixture.CONFIG_PATH, content = "bytes-1" })
	local copy = {}
	for key, value in pairs(options) do if key ~= "publication_guard" then copy[key] = value end end
	return copy
end

--- Which rows are greyed, in the order info bar, token streaming, indentation.
local function greyed(rows)
	return {
		row_of(rows, INFO).disabled == true,
		row_of(rows, TOKENS).disabled == true,
		row_of(rows, INDENT).disabled == true,
	}
end

-- Each case: the broken fact, then which of info bar / tokens / indentation grey.
local BROKEN = {
	{ "a blocked engine", function(w) w.core.blocked = true end, { true, true, true } },
	{ "a disabled menu", function(_, ctx) ctx.is_disabled = true end, { true, true, true } },
	{ "no pause owner", function(_, ctx) ctx.is_paused = nil end, { true, true, true } },
	{ "no progressive owner", function(w) w.runtime.llm_streaming_multi = false end, { false, true, true } },
	{ "a runtime progressive drift", function(w) w.runtime.llm_streaming_multi = { value = false } end, { false, true, true } },
	{ "no info bar owner", function(w) w.runtime.llm_show_info_bar = false end, { true, false, false } },
	{ "a runtime info bar drift", function(w) w.runtime.llm_show_info_bar = { value = false } end, { true, false, false } },
	{ "a rewritten file", function(w) w.view_content = "bytes-2" end, { true, true, true } },
	{ "a saved master drift", function(w) w.canonical.llm_enabled = false end, { true, true, true } },
	{ "a saved streaming drift", function(w) w.canonical.llm_streaming = false end, { false, true, true } },
	{ "a saved progressive drift", function(w) w.canonical.llm_streaming_multi = false end, { false, true, true } },
	{ "a saved info bar drift", function(w) w.canonical.llm_show_info_bar = false end, { true, false, false } },
	{ "a saved backend drift", function(w) w.canonical.llm_backend = "mlx" end, { true, true, true } },
	{ "an engine master drift", function(w) w.core.enabled = false end, { true, true, true } },
	{ "an engine backend drift", function(w) w.core.backend = "mlx"; w.canonical.llm_backend = "mlx" end, { true, true, true } },
	{ "an engine streaming drift", function(w) w.core.streaming = false; w.canonical.llm_streaming = false end, { false, true, true } },
	{ "no indentation owner", function(w) w.runtime.llm_pred_indent = false end, { false, false, true } },
	{ "a runtime indentation drift", function(w) w.runtime.llm_pred_indent = { value = 3 } end, { false, false, true } },
	{ "no count owner", function(w) w.runtime.llm_num_predictions = false end, { false, false, true } },
	{ "a runtime count drift", function(w) w.runtime.llm_num_predictions = { value = 4 } end, { false, false, true } },
	{ "a saved indentation drift", function(w) w.canonical.llm_pred_indent = 3 end, { false, false, true } },
	{ "a saved count drift", function(w) w.canonical.llm_num_predictions = 4 end, { false, false, true } },
}

helpers.describe("streaming panel display rows", function()
	helpers.it("draws the live values in declaration order", function()
		Fixture.run(function(world)
			local rows = build(world)
			local order = {}
			for _, row in ipairs(rows) do order[#order + 1] = row.title:match("^[^:( ]+") end
			helpers.assert_eq(order, { INFO, TOKENS, ALL, "-", INDENT })
			helpers.assert_eq(greyed(rows), { false, false, false })
			helpers.assert_eq(row_of(rows, ALL).disabled, nil)
			helpers.assert_eq(row_of(rows, INFO).checked, true)
			helpers.assert_eq(row_of(rows, TOKENS).checked, true)
			helpers.assert_eq(row_of(rows, ALL).checked, false)
			helpers.assert_eq(offset(rows, 2).checked, true)
			helpers.assert_eq(offset(rows, 1).checked, false)
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("unticks each box for the opposite stored value", function()
		Fixture.run(function(world)
			world.set("llm_show_info_bar", false)
			world.set("llm_streaming", false)
			world.set("llm_streaming_multi", false)
			local rows = build(world)
			helpers.assert_eq(row_of(rows, INFO).checked, false)
			helpers.assert_eq(row_of(rows, TOKENS).checked, false)
			helpers.assert_eq(row_of(rows, ALL).checked, true)
		end)
	end)

	helpers.it("offers token streaming for the local native backends only", function()
		Fixture.run(function(world)
			world.set("llm_backend", "mlx")
			local rows = build(world)
			helpers.assert_eq(row_of(rows, TOKENS).disabled, nil)
			helpers.assert_eq(row_of(rows, TOKENS).checked, true)
			world.set("llm_backend", "anthropic")
			rows = build(world)
			helpers.assert_eq(row_of(rows, TOKENS).disabled, true)
			helpers.assert_eq(row_of(rows, TOKENS).checked, false)
		end)
	end)

	helpers.it("needs two predictions and a live master to group them", function()
		Fixture.run(function(world)
			local held = row_of(build(world), ALL)
			world.set("llm_num_predictions", 1)
			helpers.assert_eq(row_of(build(world), ALL).disabled, true)
			helpers.assert_eq(held.fn(), false)
			world.set("llm_num_predictions", 2)
			helpers.assert_eq(row_of(build(world), ALL).disabled, nil)
			helpers.assert_eq(row_of(build(world, { is_disabled = true }), ALL).disabled, true)
			world.set("llm_enabled", false)
			helpers.assert_eq(row_of(build(world), ALL).disabled, true)
			helpers.assert_eq(world.transactions, {})
		end)
	end)

end)

helpers.describe("streaming panel readiness", function()
	for _, case in ipairs(BROKEN) do
		helpers.it("greys exactly the rows that depend on " .. case[1], function()
			Fixture.run(function(world)
				local ctx = world.ctx()
				case[2](world, ctx)
				local rows = world.panel("streaming").build(ctx)
				helpers.assert_eq(greyed(rows), case[3])
				helpers.assert_eq(world.log, {})
			end)
		end)
	end

	helpers.it("greys every checked row when the file has no readable view", function()
		Fixture.run(function(world)
			world.on_view = function(_, _, content) return nil, content end
			helpers.assert_eq(greyed(build(world)), { true, true, true })
		end)
	end)

	-- The third view of a build is the indentation row's own confirmation.
	for _, case in ipairs({
		{ "vanished", function(_, content) return nil, content end },
		{ "was rewritten", function(canonical) return canonical, "bytes-2" end },
	}) do
		helpers.it("greys only the indentation when the file " .. case[1] .. " between its two reads", function()
			Fixture.run(function(world)
				world.on_view = function(view, canonical, content)
					if view == 3 then return case[2](canonical, content) end
					return canonical, content
				end
				helpers.assert_eq(greyed(build(world)), { false, false, true })
			end)
		end)
	end

	helpers.it("reads unsaved values as the shipped defaults", function()
		Fixture.run(function(world)
			for _, key in ipairs({ "llm_enabled", "llm_streaming", "llm_streaming_multi",
					"llm_show_info_bar", "llm_pred_indent", "llm_num_predictions" }) do
				world.defaults[key] = world.state[key]
				world.canonical[key] = nil
			end
			world.canonical.llm_backend = nil
			local rows = build(world)
			helpers.assert_eq(greyed(rows), { false, false, false })
		end)
	end)

	helpers.it("counts the setting generations into each revision", function()
		Fixture.run(function(world)
			world.core.generation = 1
			world.runtime_generation = 4
			helpers.assert_eq(greyed(build(world)), { false, false, false })
		end)
	end)
end)

local CLICKS = {
	{ "info bar", function(rows) return row_of(rows, INFO).fn() end, "llm_show_info_bar" },
	{ "token streaming", function(rows) return row_of(rows, TOKENS).fn() end, "llm_streaming_multi" },
	{ "grouped display", function(rows) return row_of(rows, ALL).fn() end, "llm_streaming_multi" },
	{ "indentation", function(rows) return offset(rows, 4).fn() end, "llm_streaming_multi" },
}

helpers.describe("streaming panel clicks", function()
	helpers.it("publishes each admitted click under a guard on the live source", function()
		Fixture.run(function(world)
			local rows = build(world)
			helpers.assert_eq(row_of(rows, INFO).fn(), "committed")
			helpers.assert_eq(row_of(rows, TOKENS).fn(), "committed")
			helpers.assert_eq(row_of(rows, ALL).fn(), "committed")
			offset(rows, -3).fn()
			helpers.assert_eq(#world.transactions, 4)
			helpers.assert_eq(guarded(world, 1),
				{ key = "llm_show_info_bar", value = false, runtime_fn = "set_llm_show_info_bar", publish_setting = false })
			helpers.assert_eq(guarded(world, 2),
				{ key = "llm_streaming", value = false, runtime_fn = "set_llm_streaming", publish_setting = false })
			helpers.assert_eq(guarded(world, 3),
				{ key = "llm_streaming_multi", value = false, runtime_fn = "set_llm_streaming_multi", publish_setting = false })
			helpers.assert_eq(guarded(world, 4),
				{ key = "llm_pred_indent", value = -3, runtime_fn = "set_llm_pred_indent", publish_setting = true })
		end)
	end)

end)

helpers.describe("streaming panel retired clicks", function()
	for _, click in ipairs(CLICKS) do
		local retirements = {
			{ "a rewritten file", function(w) w.content = "bytes-2" end },
			{ "a new engine generation", function(w) w.core.generation = 6 end },
			{ "a new setting generation", function(w) w.runtime[click[3]] = { generation = 3 } end },
			{ "a new setting owner", function(w) w.runtime[click[3]] = { owner = {} } end },
			{ "a new backend", function(w) w.set("llm_backend", "mlx") end },
			{ "a blocked engine", function(w) w.core.blocked = true end },
		}
		for _, case in ipairs(retirements) do
			helpers.it("refuses a held " .. click[1] .. " click after " .. case[1], function()
				Fixture.run(function(world)
					local rows = build(world)
					case[2](world)
					helpers.assert_eq(click[2](rows), false)
					helpers.assert_eq(world.transactions, {})
				end)
			end)
		end
	end

	helpers.it("refuses a held grouped click after the progressive value flipped", function()
		Fixture.run(function(world)
			local rows = build(world)
			world.set("llm_streaming_multi", false)
			helpers.assert_eq(row_of(rows, ALL).fn(), false)
			helpers.assert_eq(world.transactions, {})
		end)
	end)

	helpers.it("refuses a grouped click drawn while the master was off", function()
		Fixture.run(function(world)
			world.set("llm_enabled", false)
			local rows = build(world)
			world.set("llm_enabled", true)
			helpers.assert_eq(row_of(rows, ALL).fn(), false)
			helpers.assert_eq(world.transactions, {})
		end)
	end)

	helpers.it("refuses a grouped click drawn while blocked, after the block cleared", function()
		Fixture.run(function(world)
			world.core.blocked = true
			local rows = build(world)
			world.core.blocked = false
			helpers.assert_eq(row_of(rows, ALL).fn(), false)
			helpers.assert_eq(world.transactions, {})
		end)
	end)

	for _, case in ipairs({
		{ "drawn", nil, false },
		{ "clicked", false, nil },
	}) do
		helpers.it("refuses a grouped click with no pause answer when " .. case[1], function()
			Fixture.run(function(world)
				world.paused = case[2]
				local rows = build(world)
				world.paused = case[3]
				helpers.assert_eq(row_of(rows, ALL).fn(), false)
				helpers.assert_eq(world.transactions, {})
			end)
		end)
	end
end)
