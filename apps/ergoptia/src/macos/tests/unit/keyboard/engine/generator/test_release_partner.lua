--- tests/unit/keyboard/engine/generator/test_release_partner.lua

--- ==============================================================================
--- MODULE: Two Keys Released Together In Generated Karabiner Rules
--- DESCRIPTION:
--- Left Control and left Shift let go together run a shortcut (ADR 013). The
--- rules of both keys, with their taps, are played through the pinned Karabiner
--- model: whichever goes down or up first, neither types its tap; alone, each
--- still does; a letter under both is read under both.
--- ==============================================================================

local helpers = require("tests.helpers")
local Model = require("tests.support.karabiner_model")
local TOKEN = "0123456789abcdef0123456789abcdef"
local SHIFT, CONTROL = "left_shift", "left_control"

local Generator
helpers.with_fresh_modules({ "keyboard.engine.runtime.generator", "core.fs.adapters.file_system", "core.logger.engine.logger" }, function()
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
end)
local FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields

local function action(id, key) return { id = id, label = id, karabiner_to = key and { { key_code = key } } or {} } end
local ACTIONS = { action("none"), action("copy", "1"), action("cut", "2"), action("paste", "3"), action("paste_plain", "4"),
	action("shift", SHIFT), action("ctrl", CONTROL) }

--- The model on the rules of the two keys.
--- @param dances boolean Whether each key also has a second tap, as shipped.
--- @param pairs_bound table|nil The pairs bound to their release.
local function engine_of(dances, pairs_bound)
	local config = { [SHIFT] = { tap = "copy", hold = "shift" }, [CONTROL] = { tap = "paste", hold = "ctrl" } }
	if dances then config[SHIFT][FIELDS.taps[2]], config[CONTROL][FIELDS.taps[2]] = "cut", "paste_plain" end
	local definitions = {}
	for index, key in ipairs({ SHIFT, CONTROL }) do
		definitions[index] = { id = key, label = key, from = { key_code = key, modifiers = { optional = { "any" } } } }
	end
	local built, err = Generator.build_karabiner_json({ tap_hold_config = config, mod_combos_config = {},
		tap_hold_timeout_ms = 200, simultaneous_threshold_ms = 100, combo_symmetric = false,
		lone_modifier_tap_max_ms = 500, release_pairs = pairs_bound }, ACTIONS, definitions, {}, {},
		helpers.driver_root() .. "keyboard/data/", TOKEN)
	helpers.assert_nil(err)
	return Model.new(built.profiles[1].complex_modifications.rules, { variables = { [Generator.mode_variable_name(TOKEN)] = 1 } })
end

--- The digits and letters an application reads, with their flags.
local function typed(engine)
	local out = {}
	for _, event in ipairs(engine:emissions()) do
		if event.key_code and event.key_code:match("^[%da-z]$") then
			local flags = {}
			for flag in pairs(event.flags) do flags[#flags + 1] = flag end
			table.sort(flags)
			out[#out + 1] = event.key_code .. (#flags > 0 and "+" .. table.concat(flags, "+") or "")
		end
	end
	return table.concat(out, " ")
end

--- Plays { at, "down"|"up", key } on the model, then lets every timer run out.
local function play(engine, events)
	local now = events[1][1]
	for _, event in ipairs(events) do
		engine:advance(event[1] - now)
		now = event[1]
		-- Every press here is shorter than a lone tap: Karabiner may run to_if_alone.
		engine[event[2]](engine, event[3], event[2] == "up" or nil)
	end
	engine:advance(2000)
	return typed(engine)
end

local PAIR = { { "left_ctrl", "left_shift" } }

helpers.describe("release partner: the Karabiner rules (release-chord)", function()
	for name, dances in pairs({ ["single taps"] = false, ["tap dances"] = true }) do
		helpers.it("(release-chord) no order of the two keys types a tap, with " .. name, function()
			for _, order in ipairs({ { SHIFT, CONTROL, SHIFT, CONTROL }, { SHIFT, CONTROL, CONTROL, SHIFT },
				{ CONTROL, SHIFT, CONTROL, SHIFT }, { CONTROL, SHIFT, SHIFT, CONTROL } }) do
				helpers.assert_eq(play(engine_of(dances, PAIR), { { 0, "down", order[1] }, { 30, "down", order[2] },
					{ 100, "up", order[3] }, { 130, "up", order[4] } }), "", table.concat(order, " "))
			end
		end)

		helpers.it("(release-chord) each key alone still taps, also right after the chord, with " .. name, function()
			local engine = engine_of(dances, PAIR)
			play(engine, { { 0, "down", SHIFT }, { 30, "down", CONTROL }, { 100, "up", SHIFT }, { 130, "up", CONTROL } })
			helpers.assert_eq(play(engine, { { 3000, "down", CONTROL }, { 3090, "up", CONTROL } }), "3")
			helpers.assert_eq(play(engine, { { 6000, "down", SHIFT }, { 6090, "up", SHIFT } }), "3 1")
		end)

		helpers.it("(release-chord) a letter under both is read under both, with " .. name, function()
			helpers.assert_eq(play(engine_of(dances, PAIR), { { 0, "down", CONTROL }, { 30, "down", SHIFT },
				{ 60, "down", "t" }, { 90, "up", "t" }, { 120, "up", SHIFT }, { 150, "up", CONTROL } }),
				"t+left_control+left_shift")
		end)
	end

	helpers.it("(release-chord) with no pair bound the rules are the ones built before", function()
		local with_none = engine_of(true, {})
		helpers.assert_eq(play(with_none, { { 0, "down", SHIFT }, { 90, "up", SHIFT } }), "1")
		helpers.assert_eq(play(engine_of(true, nil), { { 0, "down", SHIFT }, { 30, "down", CONTROL },
			{ 100, "up", CONTROL }, { 130, "up", SHIFT } }), "3+left_shift", "a Control under Shift taps as it did")
	end)
end)
