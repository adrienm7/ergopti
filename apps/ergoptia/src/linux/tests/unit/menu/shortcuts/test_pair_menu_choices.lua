--- tests/unit/menu/shortcuts/test_pair_menu_choices.lua

--- ==============================================================================
--- MODULE: Choosing a Pair's Tap, Hold and Chord (Linux)
--- DESCRIPTION:
--- Each slot opens the shared picker on the values it accepts; a choice is
--- written once, with its parameter, and a refused one is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.menu.shortcuts.key_combinations_menu_fixture")
local PAIR, REVERSE = Fixture.PAIR, Fixture.REVERSE
local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }
local TAPS, HOLDS = "shortcuts.key_combination_taps", "shortcuts.key_combination_holds"
local CHORD = "mod_combos.config." .. PAIR

--- Opens one slot of « Caps + Tab »: 3 the tap, 4 the hold, 5 the chord.
local function open(world, slot) return Fixture.click(Fixture.children(Fixture.pair(world, "Caps", "Tab"))[slot]) end

--- The action ids a picker offers, its group header included.
local function offered(items)
	local ids = {}
	for index, item in ipairs(items) do ids[index] = item.id or item.type end
	return ids
end

--- Asserts one accepted write: its rows, one redraw and no message.
local function assert_written(world, answer, rows)
	helpers.assert_eq(answer, true)
	helpers.assert_eq(world.writes, { { "edit", rows } })
	helpers.assert_eq({ world.redrawn, #world.errors }, { 1, 0 })
end

--- Asserts one refused choice: no write, no redraw and one message.
local function assert_refused(world, answer, label)
	helpers.assert_eq(answer, false, label)
	helpers.assert_eq(world.writes, {}, label)
	helpers.assert_eq(world.redrawn, 0, label)
	helpers.assert_eq(world.errors, { FAILURE }, label)
end

helpers.describe("choosing a pair's action", function()
	helpers.it("offers each slot the actions it accepts, on its current one", function()
		Fixture.with(nil, function(world)
			helpers.assert_eq(open(world, 3), "picker opened")
			helpers.assert_eq({ world.picker.label, world.picker.current, world.picker.binding }, { "Caps + Tab", "copy", "combination__" .. PAIR })
			helpers.assert_eq(offered(world.picker.items), { "header", "copy", "open_url", "one_shot_shift" })
			helpers.assert_eq(open(world, 5), "picker opened")
			helpers.assert_eq({ world.picker.label, world.picker.current, world.picker.binding }, { "Caps + Tab", "paste", "combination__" .. PAIR })
			helpers.assert_eq(offered(world.picker.items), { "header", "copy", "open_url" }, "no chord runs the one-shot Shift")
			helpers.assert_eq({ #world.writes, #world.errors }, { 0, 0 }, "opening writes nothing")
		end)
	end)
	helpers.it("writes the chosen tap and the chosen chord", function()
		Fixture.with(nil, function(world)
			open(world, 3)
			assert_written(world, world.picker.confirm("one_shot_shift"), { { section = TAPS, key = PAIR, value = "one_shot_shift" } })
		end)
		Fixture.with(nil, function(world)
			open(world, 5)
			assert_written(world, world.picker.confirm("copy"), { { section = CHORD, key = "combo", value = "copy" } })
		end)
	end)
	helpers.it("edits the one chord of two symmetric pairs from either of them", function()
		Fixture.with({ text = "[mod_combos]\nsymmetric = true\n" .. Fixture.TEXT }, function(world)
			local slots = Fixture.children(Fixture.pair(world, "Tab", "Caps"))
			Fixture.click(slots[5])
			helpers.assert_eq({ world.picker.label, world.picker.current, world.picker.binding }, { "Tab + Caps", "paste", "combination__" .. PAIR })
			Fixture.click(slots[3])
			helpers.assert_eq({ world.picker.current, world.picker.binding }, { "none", "combination__" .. REVERSE })
		end)
	end)
	helpers.it("refuses an action the slot does not accept", function()
		for _, case in ipairs({ { 3, "mission_control" }, { 5, "mission_control" }, { 5, "one_shot_shift" } }) do
			Fixture.with(nil, function(world)
				open(world, case[1])
				assert_refused(world, world.picker.confirm(case[2]), case[2])
			end)
		end
	end)
	helpers.it("refuses a choice once the file has changed, or cannot be checked", function()
		for _, slot in ipairs({ 3, 4, 5 }) do
			local value = slot == 4 and "ctrl" or "copy"
			Fixture.with(nil, function(world)
				open(world, slot)
				world.state.bytes = "# note\n" .. world.state.bytes
				assert_refused(world, world.picker.confirm(value), "slot " .. slot)
			end)
			Fixture.with(nil, function(world)
				open(world, slot)
				world.parameters_current = false
				assert_refused(world, world.picker.confirm(value), "slot " .. slot .. ", a stale parameter")
			end)
		end
	end)
	helpers.it("reports a refused write and does not redraw", function()
		for _, refusal in ipairs({ false, "written" }) do
			Fixture.with(nil, function(world)
				world.accepts = refusal
				open(world, 3)
				helpers.assert_eq(world.picker.confirm("copy"), false)
				helpers.assert_eq({ world.redrawn, world.errors }, { 0, { FAILURE } })
			end)
		end
	end)
	helpers.it("works for a host that has nothing to redraw", function()
		Fixture.with(nil, function(world)
			world.ctx.on_menu_changed = nil
			open(world, 3)
			helpers.assert_eq(world.picker.confirm("copy"), true)
		end)
	end)
end)

helpers.describe("choosing an action with a parameter", function()
	local URL = { section = "gesture_parameters", key = "combination__" .. PAIR .. "__open_url", value = "https://x" }
	helpers.it("writes the parameter the picker already has", function()
		Fixture.with(nil, function(world)
			open(world, 3)
			assert_written(world, world.picker.confirm("open_url", "https://x"), { { section = TAPS, key = PAIR, value = "open_url" }, URL })
			helpers.assert_nil(world.parameter, "nothing more is asked")
		end)
	end)
	helpers.it("asks for it otherwise, and writes both together", function()
		Fixture.with(nil, function(world)
			open(world, 5)
			helpers.assert_eq(world.picker.confirm("open_url"), "parameter asked")
			helpers.assert_eq(world.writes, {}, "nothing is written before the answer")
			local ctx, actions, binding, action, spec, complete = unpack(world.parameter)
			helpers.assert_true(ctx == world.ctx and actions == world.ctx.gestures)
			helpers.assert_eq({ binding, action, spec }, { "combination__" .. PAIR, "open_url", { kind = "url" } })
			assert_written(world, complete("https://x"), { { section = CHORD, key = "combo", value = "open_url" }, URL })
		end)
	end)
	helpers.it("changes nothing on a canceled question, without a message", function()
		Fixture.with(nil, function(world)
			open(world, 3)
			world.picker.confirm("open_url")
			helpers.assert_eq(world.parameter[6](nil), false)
			helpers.assert_eq({ #world.writes, #world.errors, world.redrawn }, { 0, 0, 0 })
		end)
	end)
	helpers.it("refuses an invalid parameter, or one that cannot be stored", function()
		Fixture.with(nil, function(world)
			open(world, 3)
			assert_refused(world, world.picker.confirm("open_url", "not a link"), "invalid")
		end)
		Fixture.with(nil, function(world)
			world.no_update = true
			open(world, 3)
			assert_refused(world, world.picker.confirm("open_url", "https://x"), "not stored")
		end)
	end)
end)

helpers.describe("choosing a pair's hold", function()
	helpers.it("offers the hold options on the current one, and writes the choice", function()
		Fixture.with(nil, function(world)
			helpers.assert_eq(open(world, 4), "hold picker opened")
			helpers.assert_eq({ world.picker.label, world.picker.current }, { "Caps + Tab", "shift" })
			helpers.assert_eq(offered(world.picker.items), { "ctrl", "ctrl+shift", "shift", "nav" })
			helpers.assert_eq(world.picker.items[1].label, "key_name.ctrl")
			assert_written(world, world.picker.confirm("nav"), { { section = HOLDS, key = PAIR, value = "nav" } })
		end)
		Fixture.with(nil, function(world)
			open(world, 4)
			assert_written(world, world.picker.confirm("none"), { { section = HOLDS, key = PAIR, value = "none" } })
		end)
		Fixture.with(nil, function(world)
			Fixture.click(Fixture.children(Fixture.pair(world, "Tab", "Caps"))[4])
			helpers.assert_eq(world.picker.current, "none")
		end)
	end)
	helpers.it("refuses what is no hold option, or one the pairs do not take", function()
		for _, case in ipairs({ { "copy" }, { nil }, { true }, { "alt" } }) do
			Fixture.with({ prepare = function(world)
				local holds = world.ctx.tap_holds.hold_options()
				holds[#holds + 1] = { id = "alt", kind = "modifier", i18n = "" }
			end }, function(world)
				open(world, 4)
				assert_refused(world, world.picker.confirm(case[1]), tostring(case[1]))
			end)
		end
	end)
	helpers.it("is refused where no hold picker exists", function()
		Fixture.with(nil, function(world)
			world.ui.open_hold_picker = nil
			assert_refused(world, open(world, 4), "no picker")
		end)
	end)
end)

helpers.describe("the editors offered to the keyboard map", function()
	helpers.it("open the same pickers as the rows", function()
		Fixture.with(nil, function(world)
			local Editors = require("keyboard.engine.setting_editors")
			for slot, current in pairs({ tap = "copy", hold = "shift", chord = "paste" }) do
				world.picker = nil
				helpers.assert_eq(Editors.open({ family = "pair", first = "caps_lock", second = "tab", slot = slot }), true, slot)
				helpers.assert_eq({ world.picker.label, world.picker.current }, { "Caps + Tab", current }, slot)
			end
		end)
		Fixture.with({ undeclared = true }, function()
			local Editors = require("keyboard.engine.setting_editors")
			local ref = { family = "pair", first = "caps_lock", second = "tab", slot = "tap" }
			helpers.assert_eq(Editors.has(ref), true)
			ref.slot = "chord"
			helpers.assert_eq(Editors.has(ref), false, "no chord editor where no chord exists")
		end)
	end)
end)
