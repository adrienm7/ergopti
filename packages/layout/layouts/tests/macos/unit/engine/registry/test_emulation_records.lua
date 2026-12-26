--- tests/unit/layouts/engine/registry/test_emulation_records.lua

--- ==============================================================================
--- MODULE: Layout Emulation: a Layout Source's Records on macOS
--- DESCRIPTION:
--- The presses a layout source's own table answers: which output rides the
--- event and which are posted after it, in the order they were typed, what a
--- held modifier adds to the keys under it, and the two keys macOS reports in
--- its own way, right Option (flagsChanged) and Caps Lock (Karabiner's relay).
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.emulation_fixture")
local press, release = Fixture.press, Fixture.release

-- macOS key codes; KC_LAYER holds the fixture's « roya » layer.
local KC_A, KC_Z, KC_E, KC_DEAD, KC_LAYER, KC_B = 0, 6, 14, 33, 10, 11
local KC_SPACE, KC_TAB, KC_BACKSLASH, KC_F1, KC_HOME, KC_END, KC_PAGE_DOWN = 49, 48, 42, 122, 115, 119, 121
local KC_RIGHT_OPTION, KC_RELAY, KC_Y = 61, 81, 16
-- The key the shipped Ergopti layout sends a chord's z from.
local KC_Q = 12

--- Runs a case with the fixture's table, changed by `edit`.
local function with_records(options, body, edit)
	options.table = Fixture.emulation_table(options.neo and "neo2_emulation" or "emulation")
	if edit then edit(options.table) end
	Fixture.run(options, body)
end

local function event_cases()
	helpers.it("ends the layout's dead key before a record's text and drops it before a record's key", function()
		with_records({}, function(emulation)
			press(emulation, KC_DEAD)
			press(emulation, KC_LAYER)
			local consumed, e = press(emulation, KC_A)
			helpers.assert_eq({ consumed, e.unicode }, { false, "^α" })
			release(emulation, KC_LAYER)
			press(emulation, KC_DEAD)
			local _, chord = press(emulation, KC_A, { ctrl = true })
			helpers.assert_eq({ chord.keycode, chord.unicode, chord.flags }, { KC_B, nil, { ctrl = true } })
			helpers.assert_eq(select(2, press(emulation, KC_E)).unicode, "e", "no accent is left")
		end)
	end)

	helpers.it("clears the Option flag of a record's text and keeps the others", function()
		with_records({}, function(emulation)
			local consumed, e = press(emulation, KC_B, { alt = true, shift = true })
			helpers.assert_eq({ consumed, e.unicode, e.flags }, { false, "ß", { shift = true } })
		end, function(layout)
			table.insert(layout.layers, 1, { id = "option", native = false, keys = { KeyB = { text = "ß" } },
				selectors = { { required = { "alt" }, optional = { "shift" } } } })
		end)
	end)

	helpers.it("reads each modifier flag of the event, Caps Lock included", function()
		for flag, id in pairs({ shift = "shift", ctrl = "control", alt = "alt", cmd = "meta", capslock = "caps_lock" }) do
			with_records({}, function(emulation)
				helpers.assert_eq(select(2, press(emulation, KC_Z, { [flag] = true })).unicode, "«", flag)
				helpers.assert_eq(select(2, press(emulation, KC_Z, { [flag] = "held" })).unicode ~= "«", true, flag)
			end, function(layout)
				table.insert(layout.layers, 1, { id = "one", native = false, keys = { KeyZ = { text = "«" } },
					selectors = { { required = { id }, optional = {} } } })
			end)
		end
	end)

	helpers.it("deletes a press a record disables, and one whose key this keyboard lacks, with an error", function()
		with_records({}, function(emulation, record, lines)
			helpers.assert_eq(press(emulation, KC_PAGE_DOWN), true)
			helpers.assert_eq(Scope.count(lines, "error"), 0)
			helpers.assert_eq(press(emulation, KC_HOME), true)
			helpers.assert_eq({ Scope.count(lines, "error"), #record.posts }, { 1, 0 })
		end, function(layout) layout.remaps[1].to = "NoSuchKey" end)
	end)

	helpers.it("types a repeated key again and a held tap once", function()
		with_records({}, function(emulation, record)
			local again = { autorepeat = true }
			helpers.assert_eq(select(2, press(emulation, KC_A, {}, nil, again)).unicode, "a")
			press(emulation, KC_SPACE)
			helpers.assert_eq({ press(emulation, KC_SPACE, {}, nil, again) == true, #record.posts }, { true, 0 })
		end)
	end)

	helpers.it("sends a record's right Option as Option", function()
		with_records({}, function(emulation)
			helpers.assert_eq(select(2, press(emulation, KC_A, { ctrl = true })).flags, { alt = true })
		end, function(layout) layout.shortcuts[1].send_modifiers = { "alt_right" } end)
	end)

	helpers.it("releases a rewritten key on the key it was pressed on, once", function()
		with_records({}, function(emulation, record)
			local deleted, down = press(emulation, KC_HOME, { shift = true })
			helpers.assert_eq({ deleted, down.keycode, down.flags }, { false, KC_END, { shift = true } })
			local consumed, up = release(emulation, KC_HOME)
			helpers.assert_eq({ consumed, up.keycode }, { false, KC_END })
			helpers.assert_nil(select(2, release(emulation, KC_HOME)).keycode)
			helpers.assert_eq(release(emulation, 200), false, "a key the registry does not name")
			helpers.assert_eq(#record.posts, 0, "a release that types nothing posts nothing")
		end)
	end)
end

local function order_cases()
	--- Presses Space, then another key before its threshold; the outputs posted together.
	local function after_space(key_code, flags, keys)
		local posted, consumed, e
		with_records({ keys = keys or {}, ergopti_text = keys ~= nil }, function(emulation, record)
			press(emulation, KC_SPACE)
			record.now = 100
			consumed, e = press(emulation, key_code, flags)
			helpers.assert_true(#record.posts <= 1, "posted together")
			posted = record.posts[1]
		end)
		return posted, consumed, e
	end
	local SPACE = { type = "text", text = " " }

	helpers.it("posts the settled tap, then whatever the press itself does, and deletes the press", function()
		for label, case in pairs({
			["a text"] = { KC_E, {}, nil, { type = "text", text = "e" } },
			["a system key"] = { KC_F1, { cmd = true }, nil, { type = "key", key_code = KC_F1, flags = { cmd = true } } },
			["a chord"] = { KC_Q, { ctrl = true }, { z = 16 }, { type = "key", key_code = 16, flags = { ctrl = true } } },
			["a chord without a key"] = { KC_Q, { ctrl = true }, {}, { type = "key", key_code = KC_Q, flags = { ctrl = true } } },
			["a Ctrl+Option chord"] = { KC_Q, { ctrl = true, alt = true }, {},
				{ type = "key", key_code = KC_Q, flags = { ctrl = true } } },
			["a record's key"] = { KC_HOME, {}, nil, { type = "key", key_code = KC_END, flags = {} } },
		}) do
			local posted, consumed, e = after_space(case[1], case[2], case[3])
			helpers.assert_eq(posted, { SPACE, case[4] }, label)
			helpers.assert_eq({ consumed, e.unicode, e.keycode, e.flag_writes }, { true, nil, nil, 0 }, label)
		end
	end)

	helpers.it("types the layout's pending accent before the tap that ends it", function()
		with_records({}, function(emulation, record)
			press(emulation, KC_DEAD)
			press(emulation, KC_SPACE)
			record.now = 100
			helpers.assert_eq(press(emulation, KC_E), true)
			helpers.assert_eq(record.posts, { { { type = "text", text = "^ " }, { type = "text", text = "e" } } })
		end)
	end)

	helpers.it("types the tap of a key whose release never came before its next press", function()
		with_records({}, function(emulation, record)
			press(emulation, KC_SPACE)
			record.now = 100
			helpers.assert_eq(press(emulation, KC_SPACE), true)
			helpers.assert_eq(record.posts, { { SPACE } })
			record.now = 150
			helpers.assert_eq(release(emulation, KC_SPACE), true)
			helpers.assert_eq(record.posts, { { SPACE }, { SPACE } }, "the second press is a press of its own")
			press(emulation, KC_LAYER)
			press(emulation, KC_LAYER)
			helpers.assert_eq(#record.posts, 2, "a modifier pressed again has nothing to type")
			helpers.assert_eq(select(2, press(emulation, KC_A)).unicode, "α")
		end)
	end)
end

local function held_modifier_cases()
	helpers.it("adds a tap-hold's modifier to the keys under it until it is released", function()
		with_records({ keys = { z = 16 }, ergopti_text = true }, function(emulation, record)
			press(emulation, KC_BACKSLASH)
			record.now = 150
			local _, chord = press(emulation, KC_Q, { shift = true })
			helpers.assert_eq({ chord.keycode, chord.flags }, { 16, { shift = true, ctrl = true } })
			local _, system = press(emulation, KC_F1, { fn = true })
			helpers.assert_eq({ system.keycode, system.flags }, { nil, { fn = true, ctrl = true } })
			local _, record_key = press(emulation, KC_A)
			helpers.assert_eq({ record_key.keycode, record_key.flags }, { KC_B, { ctrl = true } }, "the records see it held too")
			release(emulation, KC_BACKSLASH)
			helpers.assert_eq(select(2, press(emulation, KC_F1)).flag_writes, 0)
		end)
	end)

	helpers.it("lets go of every held modifier on a reset and on a reload", function()
		for _, forget in ipairs({ "reset", "reload" }) do
			with_records({}, function(emulation, record)
				press(emulation, KC_TAB)
				record.now = 300
				helpers.assert_eq(select(2, press(emulation, KC_A)).unicode, "A")
				press(emulation, KC_LAYER)
				emulation[forget]()
				helpers.assert_eq(select(2, press(emulation, KC_A)).unicode, "a", forget)
				helpers.assert_eq(select(2, press(emulation, KC_F1)).flag_writes, 0, forget)
			end)
		end
	end)
end

--- Right Option's flagsChanged edge.
local function option_edge(emulation, down, key_code)
	local e = Fixture.event(down and { alt = true } or {})
	e.right = down
	return emulation.flags_changed(e, key_code or KC_RIGHT_OPTION)
end

local function right_option_cases()
	helpers.it("takes right Option's edges only for a layout holding a modifier there", function()
		with_records({}, function(emulation) helpers.assert_eq(option_edge(emulation, true), false) end)
		Fixture.run({}, function(emulation) helpers.assert_eq(option_edge(emulation, true), false) end)
		with_records({ neo = true }, function(emulation)
			helpers.assert_eq(option_edge(emulation, true, 58), false, "left Option is macOS's")
			helpers.assert_eq(option_edge(emulation, false), false, "a release of nothing held")
			helpers.assert_eq({ option_edge(emulation, true), option_edge(emulation, true) }, { true, true })
			helpers.assert_eq({ option_edge(emulation, false), option_edge(emulation, false) }, { true, false })
		end)
	end)

	helpers.it("leaves a press under a pause to macOS and still ends a held one", function()
		with_records({ neo = true }, function(emulation, record)
			record.paused = true
			helpers.assert_eq({ option_edge(emulation, true), option_edge(emulation, false) }, { false, false })
			record.paused = false
			option_edge(emulation, true)
			record.paused = true
			helpers.assert_eq(option_edge(emulation, false), true)
			record.paused = false
			helpers.assert_true(select(2, press(emulation, KC_Y)).unicode ~= "¡", "the layer ended")
		end)
	end)

	helpers.it("clears the Option flag of the keys under it alone, on their release too", function()
		with_records({ neo = true }, function(emulation)
			local _, before = release(emulation, KC_F1, { alt = true })
			helpers.assert_eq(before.flags, { alt = true }, "not held: Option is the user's")
			option_edge(emulation, true)
			helpers.assert_eq(select(2, release(emulation, KC_F1, { alt = true, shift = true })).flags, { shift = true })
			helpers.assert_eq(select(2, release(emulation, KC_F1, { shift = true })).flag_writes, 0)
			helpers.assert_eq(select(2, release(emulation, 200, { alt = true })).flags, { alt = true }, "a key it does not know")
			helpers.assert_eq(select(2, press(emulation, KC_F1, { alt = true, cmd = true })).flags, { cmd = true })
			local e = Fixture.event({ alt = true })
			e.left = true
			emulation.key_up(e, KC_F1)
			helpers.assert_eq(e.flags, { alt = true }, "the left Option held too")
		end)
	end)
end

local function caps_lock_cases()
	--- Runs a case over Neo with Karabiner's relay answering `relayed`.
	local function with_relay(relayed, body)
		with_records({ neo = true }, function(emulation, record)
			emulation.set_caps_lock_relay({ relayed = function() return relayed end, changed = function() end })
			body(emulation, record)
		end)
	end

	helpers.it("deletes a relayed press under a pause without holding it, and still ends a held one", function()
		with_relay(true, function(emulation, record)
			record.paused = true
			helpers.assert_eq({ press(emulation, KC_RELAY) == true, release(emulation, KC_RELAY) == true }, { true, true })
			press(emulation, KC_RELAY)
			record.paused = false
			helpers.assert_true(select(2, press(emulation, KC_Y)).unicode ~= "!", "a paused press holds nothing")
			press(emulation, KC_RELAY)
			record.paused = true
			helpers.assert_eq(press(emulation, KC_RELAY, {}, nil, { autorepeat = true }), true, "its repeats")
			helpers.assert_eq(release(emulation, KC_RELAY), true)
			record.paused = false
			helpers.assert_true(select(2, press(emulation, KC_Y)).unicode ~= "!")
		end)
	end)

	helpers.it("takes keypad = for Caps Lock only while the integration says it relays", function()
		for _, relayed in ipairs({ false, "yes" }) do
			with_relay(relayed, function(emulation)
				press(emulation, KC_RELAY)
				helpers.assert_true(select(2, press(emulation, KC_Y)).unicode ~= "!")
			end)
		end
		with_relay(true, function(emulation)
			press(emulation, KC_RELAY)
			helpers.assert_eq(select(2, press(emulation, KC_Y)).unicode, "!")
		end)
	end)
end

helpers.describe("layout emulation records (macOS): on the event itself", event_cases)
helpers.describe("layout emulation records (macOS): posted in typing order", order_cases)
helpers.describe("layout emulation records (macOS): a tap-hold's modifier", held_modifier_cases)
helpers.describe("layout emulation records (macOS): right Option", right_option_cases)
helpers.describe("layout emulation records (macOS): Caps Lock relayed by Karabiner", caps_lock_cases)
