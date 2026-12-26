--- tests/unit/keyboard/tap_hold/engine/test_engine_two_keyboards.lua

--- ==============================================================================
--- MODULE: Tap-Hold On Two Keyboards (Linux)
--- DESCRIPTION:
--- The same key held on two keyboards at once: each press owns its release and
--- its repeats, the modifier stays down until the last one lets go, and an event
--- from a keyboard that was replaced or taken away changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")

local UP, DOWN, REPEAT = 0, 1, 2
local CAPS, LALT, A, K = 58, 56, 30, 37

local function engine(keys, over)
	local options = { keys = keys, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		nav_layer = { [A] = { mods = {}, keys = { 105 } } },
		key_text = function() end, plan_text = function() end, one_shot_result = function() end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

local owners = { a = {}, b = {} }

--- The receipt of an event of keyboard `name`, with `over`'s fields replaced.
local function from(name, over)
	local receipt = { source = name, generation = 1, source_owner = owners[name], source_current = true }
	for field, value in pairs(over or {}) do receipt[field] = value end
	return receipt
end

--- One event as text: the rows sent ("29v 29^"), "pass" when it goes through
--- unchanged, and the tap after them.
local function send(e, code, value, at, receipt)
	local rows, tap = e:process(code, value, at, receipt)
	if rows == nil then return "pass" end
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.code .. ({ [UP] = "^", [DOWN] = "v", [REPEAT] = "r" })[row.value] end
	if tap then out[#out + 1] = tostring(tap) end
	return table.concat(out, " ")
end

--- Plays `steps` of { keyboard, code, value, at }, one text per event.
local function play(e, steps)
	local out = {}
	for _, step in ipairs(steps) do out[#out + 1] = send(e, step[2], step[3], step[4], from(step[1])) end
	return out
end

local HELD = { caps_lock = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = 0.2 } }
local LAYER = { left_alt = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = 0.2 } }

local function hold_cases()
	helpers.it("keeps the modifier down until the last keyboard lets go, and taps neither", function()
		local e = engine(HELD)
		helpers.assert_eq(play(e, { { "a", CAPS, DOWN, 1000 }, { "b", CAPS, DOWN, 1010 }, { "a", CAPS, UP, 1100 } }),
			{ "29v", "", "" })
		helpers.assert_eq(e.physical_down[CAPS], true)
		helpers.assert_eq(send(e, CAPS, UP, 1110, from("b")), "29^")
		helpers.assert_eq({ e.physical_down[CAPS], e.held[CAPS], next(e.key_refs) }, {})
	end)

	helpers.it("lets the second one go first with the same result", function()
		local e = engine(HELD)
		helpers.assert_eq(play(e, { { "a", CAPS, DOWN, 1000 }, { "b", CAPS, DOWN, 1010 }, { "b", CAPS, UP, 1100 },
			{ "a", CAPS, UP, 1110 } }), { "29v", "", "", "29^" })
		helpers.assert_eq(e.physical_down[CAPS], nil)
	end)

	helpers.it("ignores a second press, a stale receipt, and an edge it never saw go down", function()
		local e = engine(HELD)
		send(e, CAPS, DOWN, 1000, from("a"))
		for _, stale in ipairs({ from("a", { generation = 2 }), from("a", { source_owner = {} }),
			from("a", { source_current = false }) }) do
			helpers.assert_eq(send(e, CAPS, UP, 1100, stale), "")
		end
		helpers.assert_eq({ send(e, CAPS, DOWN, 1110, from("a")), send(e, CAPS, UP, 1120, from("b")) }, { "", "" })
		helpers.assert_true(e.held[CAPS] ~= nil, "the hold stands")
		helpers.assert_eq(send(e, CAPS, UP, 1130, from("a")), "29^ copy")
	end)

	helpers.it("does not tap after another keyboard joined the hold, even once it has left", function()
		local e = engine(HELD)
		play(e, { { "a", CAPS, DOWN, 1000 }, { "b", CAPS, DOWN, 1010 }, { "b", CAPS, UP, 1020 } })
		helpers.assert_eq(send(e, CAPS, UP, 1100, from("a")), "29^")
		helpers.assert_eq(send(e, CAPS, DOWN, 2000, from("a")), "29v")
		helpers.assert_eq(send(e, CAPS, UP, 2100, from("a")), "29^ copy", "the next press is its own")
	end)

	helpers.it("lets a second keyboard's layer key be what any key is on the layer, and keeps the layer", function()
		local e = engine(LAYER)
		helpers.assert_eq(play(e, { { "a", LALT, DOWN, 1000 }, { "b", LALT, DOWN, 1010 }, { "b", LALT, REPEAT, 1020 },
			{ "b", LALT, UP, 1100 } }), { "", "", "", "" }, "Left Alt typing Backspace is swallowed there")
		helpers.assert_eq({ e.layer_depth, send(e, A, DOWN, 1110, from("a")) }, { 1, "105v" })
		send(e, A, UP, 1120, from("a"))
		send(e, LALT, UP, 1130, from("a"))
		helpers.assert_eq({ e.layer_depth, send(e, A, DOWN, 1140, from("a")) }, { 0, "pass" })
		local caps = engine({ caps_lock = { tap_action = "copy", hold_layer = "nav" } })
		helpers.assert_eq(play(caps, { { "a", CAPS, DOWN, 1000 }, { "b", CAPS, DOWN, 1010 }, { "b", CAPS, UP, 1100 } }),
			{ "", "pass", "pass" })
		helpers.assert_eq({ caps.layer_depth, send(caps, CAPS, UP, 1110, from("a")) }, { 1, "" }, "a key was struck: no tap")
		helpers.assert_eq(caps.layer_depth, 0)
	end)

	helpers.it("reads the keys physically down from the hook's snapshot, else from each keyboard's own", function()
		local e = engine(HELD)
		send(e, A, DOWN, 1000, from("a", { physical_down = { [K] = true, [A] = false } }))
		helpers.assert_eq(e.physical_down, { [K] = true })
		local own = engine(HELD)
		play(own, { { "a", K, DOWN, 1000 }, { "b", K, DOWN, 1010 }, { "a", K, UP, 1020 } })
		helpers.assert_eq(own.physical_down[K], true)
		send(own, K, UP, 1030, from("b"))
		helpers.assert_eq(own.physical_down[K], nil)
	end)

	helpers.it("takes a receipt without a keyboard's name or generation as no receipt", function()
		for _, receipt in ipairs({ { source = "", generation = 1 }, { source = "a" }, { source = 3, generation = 1 } }) do
			local e = engine(HELD)
			helpers.assert_eq({ send(e, CAPS, DOWN, 1000, receipt), send(e, CAPS, UP, 1100, receipt) }, { "29v", "29^ copy" })
		end
		local e = engine(HELD)
		helpers.assert_eq(send(e, CAPS, DOWN, 1000, from("a", { source_owner = false, source_current = false })), "29v")
	end)
end

local function passed_cases()
	helpers.it("passes a plain key of each keyboard and keeps it down until the last release", function()
		local e = engine(LAYER)
		play(e, { { "a", LALT, DOWN, 1000 }, { "a", LALT, UP, 1500 } })
		local tab = { tab = { tap_action = "copy", hold_modifier = "alt", time_activation_seconds = 0.2 } }
		local keys = { left_alt = LAYER.left_alt, tab = tab.tab }
		local n = engine(keys)
		send(n, LALT, DOWN, 1000, from("a"))
		helpers.assert_eq(play(n, { { "a", 15, DOWN, 1100 }, { "b", 15, DOWN, 1110 } }), { "pass", "pass" })
		send(n, LALT, UP, 1200, from("a"))
		helpers.assert_eq(play(n, { { "a", 15, REPEAT, 1250 }, { "a", 15, DOWN, 1260 } }), { "pass", "" })
		helpers.assert_eq(send(n, 15, UP, 1300, from("a", { generation = 2 })), "")
		helpers.assert_eq(send(n, 15, UP, 1310, from("a")), "pass")
		helpers.assert_eq({ n.native_keys[15], n.passed_down[15] }, { true, true }, "the other keyboard still holds it")
		helpers.assert_eq(send(n, 15, REPEAT, 1320, from("a")), "", "its own repeat is over")
		helpers.assert_eq(send(n, 15, UP, 1330, from("b")), "pass")
		helpers.assert_eq({ n.native_keys[15], n.passed_down[15] }, {})
		helpers.assert_eq(send(n, 15, DOWN, 2000, from("a")), "56v", "the key is a tap-hold again")
	end)

	helpers.it("keeps a modifier passed for two keyboards known as held until both are up", function()
		local keys = { left_alt = LAYER.left_alt, left_ctrl = { tap_action = "copy", hold_modifier = "ctrl" } }
		local e = engine(keys)
		send(e, LALT, DOWN, 1000, from("a"))
		play(e, { { "a", 29, DOWN, 1100 }, { "b", 29, DOWN, 1110 }, { "a", 29, UP, 1200 } })
		helpers.assert_eq({ e.passed_down[29], e.modifiers_down[29] }, { true, true })
		send(e, 29, UP, 1210, from("b"))
		helpers.assert_eq({ e.passed_down[29], e.modifiers_down[29] }, {})
	end)

	helpers.it("shares a layer key between the keyboards that pressed it on the layer", function()
		local e = engine(LAYER)
		send(e, LALT, DOWN, 1000, from("a"))
		helpers.assert_eq(play(e, { { "a", A, DOWN, 1100 }, { "b", A, DOWN, 1110 }, { "b", A, DOWN, 1115 },
			{ "a", A, UP, 1120 }, { "b", A, UP, 1130 } }), { "105v", "", "", "", "105^" })
		helpers.assert_eq(e.layer_keys[A], nil)
		helpers.assert_eq(send(e, A, DOWN, 1200, from("a")), "105v", "a later press starts over")
		helpers.assert_eq(send(e, A, UP, 1210, from("b")), "", "a keyboard that did not press it")
		helpers.assert_eq(send(e, A, UP, 1220, from("a", { generation = 2 })), "")
		helpers.assert_eq(send(e, A, UP, 1230, from("a")), "105^")
	end)

	helpers.it("types the key itself for a keyboard that presses it once the layer is gone", function()
		local e = engine(LAYER)
		send(e, LALT, DOWN, 1000, from("a"))
		send(e, A, DOWN, 1100, from("a"))
		send(e, LALT, UP, 1200, from("a"))
		helpers.assert_eq(send(e, A, DOWN, 1300, from("b")), "pass")
		helpers.assert_eq(send(e, A, UP, 1310, from("b")), "pass")
		helpers.assert_eq(send(e, A, UP, 1320, from("a")), "105^")
	end)

	helpers.it("swallows a swallowed key and passes another for a second keyboard under the layer", function()
		local keys = { left_alt = LAYER.left_alt, caps_lock = { tap_action = "backspace", hold_modifier = "ctrl" },
			tab = { tap_action = "copy", hold_modifier = "alt", time_activation_seconds = 0.2 } }
		local e = engine(keys)
		send(e, 15, DOWN, 900, from("a"))
		send(e, LALT, DOWN, 1000, from("a"))
		helpers.assert_eq(send(e, 15, DOWN, 1100, from("b")), "pass")
		helpers.assert_eq(send(e, 15, UP, 1200, from("b")), "pass")
		helpers.assert_eq(send(e, 15, UP, 1210, from("a")), "56^")
	end)

	helpers.it("repeats an instant action for the keyboard that pressed it, once per keyboard", function()
		local e = engine({ caps_lock = { tap_action = "copy" } })
		helpers.assert_eq(play(e, { { "a", CAPS, DOWN, 1000 }, { "a", CAPS, DOWN, 1010 }, { "a", CAPS, REPEAT, 1100 },
			{ "b", CAPS, DOWN, 1110 } }), { "copy", "", "copy", "copy" })
		helpers.assert_eq(send(e, CAPS, REPEAT, 1120, from("a", { generation = 2 })), "")
		helpers.assert_eq(send(e, CAPS, UP, 1130, from("a")), "")
		helpers.assert_eq(e.instant_down[CAPS], true, "the other keyboard still holds it")
		helpers.assert_eq(send(e, CAPS, REPEAT, 1140, from("b")), "copy")
		send(e, CAPS, UP, 1150, from("b"))
		helpers.assert_eq(e.instant_down[CAPS], nil)
		helpers.assert_eq(send(e, CAPS, DOWN, 2000, from("a")), "copy")
	end)
end

helpers.describe("tap-hold on two keyboards: holds (engine-two-keyboards)", hold_cases)
helpers.describe("tap-hold on two keyboards: passed keys (engine-two-keyboards)", passed_cases)
