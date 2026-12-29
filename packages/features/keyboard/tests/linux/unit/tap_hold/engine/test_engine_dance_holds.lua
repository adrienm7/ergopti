--- tests/unit/keyboard/tap_hold/engine/test_engine_dance_holds.lua

--- ==============================================================================
--- MODULE: Tap-Dance Keys in the Engine (Linux)
--- DESCRIPTION:
--- Every way a dance key holds and lets go: what each count holds, the masks of
--- Alt and Super, two keyboards, an interruption, a release of everything and a
--- pair borrowing the hold. A key left down here stays down on the desktop.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")

local A, B = { source = "a", generation = 1 }, { source = "b", generation = 1 }
local TERM = 0.2

local function fields() return require("tap_hold.engine.loader").tap_dance_fields() end

local function engine(keys, over)
	local options = { keys = keys, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		tap_dance_fields = fields(), nav_layer = require("tests.support.nav_layer_fixture").recommended() }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

local function spell(rows)
	if rows == nil then return "pass" end
	local out = {}
	for _, row in ipairs(rows) do
		if row.tap then out[#out + 1] = row.tap .. "<" .. tostring(row.binding) .. ">"
		else out[#out + 1] = row.code .. (row.value == 1 and "v" or row.value == 0 and "^" or "r") .. (row.owner and "@" .. row.owner or "") end
	end
	return table.concat(out, " ")
end

--- Spells each step's rows: { code, value, ms, receipt } or { "t", ms }.
local function play(e, steps)
	local out = {}
	for _, step in ipairs(steps) do
		if step[1] == "t" then out[#out + 1] = "t(" .. spell(e:tick(step[2])) .. ")"
		else out[#out + 1] = "(" .. spell((e:process(step[1], step[2], step[3], step[4]))) .. ")" end
	end
	return table.concat(out)
end

local function dance(over)
	local key = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = TERM, tap_action_2 = "cut" }
	for name, value in pairs(over or {}) do key[name] = value end
	return key
end

local function building_cases()
	helpers.it("takes the loader's field names or none", function()
		helpers.assert_eq(Engine.new({ keys = { caps_lock = dance() }, tap_min_ms = 50, lone_tap_max_ms = 0,
			one_shot_timeout_ms = 2000 }).dances, nil)
		local whole = fields()
		for index, broken in ipairs({ false, 3, { taps = 3 }, { holds = 3 }, { max_count = "5" }, { at_once = 3 } }) do
			local names = broken
			if type(broken) == "table" then
				names = {}
				for key, value in pairs(whole) do names[key] = value end
				for key, value in pairs(broken) do names[key] = value end
			end
			local ok, err = pcall(engine, { caps_lock = dance() }, { tap_dance_fields = names })
			helpers.assert_true(not ok and tostring(err):find(
				"tap_dance_fields must be the loader's { taps, holds, max_count, at_once }", 1, true) ~= nil, index .. " " .. tostring(err))
		end
	end)

	helpers.it("builds a dance only for an enabled key with a slot", function()
		helpers.assert_eq(engine({ caps_lock = dance({ enabled = false }), tab = { tap_action = "copy" },
			nope = dance(), escape = 3 }).dances, nil)
		local built = engine({ caps_lock = dance(), backspace = { tap_action = "", tap_action_2 = "cut" } }).dances
		helpers.assert_eq({ built[58].binding, built[58].eager, built[58].native_under_modifier, built[14].native_under_modifier,
			built[58].shape.term_ms, built[14].shape.term_ms, built[14].shape.at_once },
			{ "tap_hold__caps_lock", true, false, true, 200, 0, true })
		helpers.assert_eq(engine({ tab = dance() }, { roll_keys = { "tab" } }).dances[15].eager, false)
	end)
end

local function hold_cases()
	helpers.it("masks a Super or Alt let go alone, after a tap, a hold or a brush", function()
		local win = engine({ win = dance({ hold_modifier = "win" }) })
		helpers.assert_eq(play(win, { { 125, 1, 1000 }, { 125, 0, 1100 }, { "t", 1500 } }),
			"(125v)(194v 194^ 125^ copy<tap_hold__win>)t()")
		helpers.assert_eq(play(win, { { 125, 1, 3000 }, { "t", 3300 }, { 125, 0, 3400 } }), "(125v)t()(194v 194^ 125^)")
		helpers.assert_eq(play(win, { { 125, 1, 5000 }, { 125, 0, 5010 }, { "t", 5500 } }), "(125v)(194v 194^ 125^)t()")
		local alt = engine({ left_alt = dance({ hold_modifier = "alt", hold_after_taps_1 = "alt" }) })
		helpers.assert_eq(play(alt, { { 56, 1, 1000 }, { "t", 1300 }, { 56, 0, 1400 } }), "(56v)t()(194v 194^ 56^)")
		helpers.assert_eq(play(alt, { { 56, 1, 3000 }, { 30, 1, 3010 }, { 30, 0, 3020 }, { 56, 0, 3400 } }),
			"(56v)(pass)(pass)(56^)", "a chord under it opens no menu to mask")
	end)

	helpers.it("types the tap of a key pressed alone only inside the lone window", function()
		local lone = engine({ left_shift = dance({ hold_modifier = "shift" }) }, { lone_tap_max_ms = 600 })
		helpers.assert_eq(play(lone, { { 42, 1, 1000 }, { "t", 1300 }, { 42, 0, 1500 }, { "t", 2500 } }),
			"(42v)t()(42^ copy<tap_hold__left_shift>)t()")
		helpers.assert_eq(play(lone, { { 42, 1, 4000 }, { "t", 4300 }, { 42, 0, 4700 }, { "t", 5500 } }), "(42v)t()(42^)t()")
		helpers.assert_eq(play(lone, { { 42, 1, 7000 }, { 42, 0, 7020 }, { "t", 7500 } }), "(42v)(42^)t()")
	end)

	helpers.it("types the tap that waited before a press heard ahead of its late tick takes the modifier", function()
		local late = engine({ caps_lock = dance({ tap_action = "enter", hold_after_taps_1 = "paste" }) })
		helpers.assert_eq(play(late, { { 58, 1, 1000 }, { 58, 0, 1060 }, { 58, 1, 1400 } }),
			"(29v)(29^)(28v 28^ 29v)")
		helpers.assert_eq(play(late, { { 30, 1, 1430 }, { 30, 0, 1450 }, { 58, 0, 1500 }, { "t", 2000 } }),
			"(pass)(pass)(29^)t()", "the key struck under it is Ctrl+key")
	end)

	helpers.it("runs an action held once, and holds a layer of a later count until its release", function()
		local action = engine({ caps_lock = dance({ tap_action = "enter", hold_after_taps_1 = "paste" }) })
		helpers.assert_eq(play(action, { { 58, 1, 1000 }, { 58, 0, 1060 }, { 58, 1, 1100 }, { "t", 1400 }, { 58, 0, 1450 }, { "t", 2000 } }),
			"(29v)(29^)()t(paste<tap_hold__caps_lock>)()t()")
		local layered = engine({ caps_lock = dance({ tap_action = "enter", hold_after_taps_2 = "nav" }) })
		helpers.assert_eq(play(layered, { { 58, 1, 3000 }, { 58, 0, 3060 }, { 58, 1, 3090 }, { 58, 0, 3150 }, { 58, 1, 3180 },
			{ "t", 3400 } }), "(29v)(29^)()()()t()")
		helpers.assert_eq(layered.layer_depth, 1)
		helpers.assert_eq(play(layered, { { 36, 1, 3500 }, { 36, 0, 3520 }, { 58, 0, 3600 }, { "t", 4000 } }),
			"(29v 105v)(105^ 29^)()t()")
		helpers.assert_eq(layered.layer_depth, 0)
	end)

	helpers.it("holds the layer the key itself holds, and resets the layer's repeat count", function()
		local e = engine({ left_alt = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = TERM,
			tap_action_2 = "cut" } })
		helpers.assert_eq(play(e, { { 56, 1, 1000 }, { "t", 1300 } }), "()t()")
		helpers.assert_eq(e.layer_depth, 1)
		e.repeat_count = 4
		helpers.assert_eq(play(e, { { 56, 0, 1600 }, { "t", 2000 } }), "()t()")
		helpers.assert_eq({ e.layer_depth, e.repeat_count }, { 0, 1 })
	end)

	helpers.it("holds a combination, the same one at two counts read as one hold", function()
		local e = engine({ caps_lock = dance({ hold_modifier = "ctrl+shift", tap_action = "paste", tap_action_2 = "cut",
			hold_after_taps_1 = "shift+ctrl" }) })
		local same = engine({ caps_lock = dance({ tap_action = "paste", hold_after_taps_1 = "shift" }) })
		helpers.assert_eq(e.dances[58].shape.holds[1], e.dances[58].shape.holds[2])
		helpers.assert_true(same.dances[58].shape.holds[1] ~= same.dances[58].shape.holds[2])
		helpers.assert_eq(e.dances[58].shape.holds[1], "mods:29+42")
		local others = engine({ caps_lock = dance({ hold_after_taps_1 = "nav", hold_after_taps_2 = "paste" }) }).dances[58]
		helpers.assert_eq({ others.shape.holds[2], others.shape.holds[3] }, { "layer:nav", "action:paste" })
		helpers.assert_eq(play(e, { { 58, 1, 1000 }, { "t", 1300 }, { 58, 0, 1400 } }), "(29v 42v)t()(42^ 29^)")
	end)
end

local function tap_cases()
	helpers.it("types nothing for none, arms a one-shot, and drops a refused action", function()
		local ports = { key_text = function() end, plan_text = function() end, one_shot_result = function() end }
		local e = engine({ caps_lock = dance({ tap_action_2 = "none", tap_action_3 = "one_shot_shift" }) }, ports)
		helpers.assert_eq(play(e, { { 58, 1, 3000 }, { 58, 0, 3060 }, { 58, 1, 3090 }, { 58, 0, 3150 }, { "t", 3500 } }),
			"(29v)(29^)()()t()")
		helpers.assert_eq(e.one_shot_until, nil)
		play(e, { { 58, 1, 5000 }, { 58, 0, 5060 }, { 58, 1, 5090 }, { 58, 0, 5150 }, { 58, 1, 5180 }, { 58, 0, 5240 }, { "t", 5600 } })
		helpers.assert_eq(e.one_shot_until, 7180)
		local asked = {}
		ports.tap_blocked = function(tap) asked[#asked + 1] = tap return true end
		local blocked = engine({ caps_lock = dance({ tap_action = "copy", tap_action_2 = "none" }) }, ports)
		helpers.assert_eq(play(blocked, { { 58, 1, 1000 }, { 58, 0, 1060 }, { "t", 1500 } }), "(29v)(29^)t(58v@58 58^@58)")
		helpers.assert_eq(asked, { "copy" })
		for _, tap in ipairs({ "tab", "" }) do
			local plain = engine({ caps_lock = { tap_action = tap, time_activation_seconds = TERM, tap_action_2 = "cut" } },
				{ tap_blocked = function() error("a key of its own is never asked") end })
			local code = tap == "tab" and 15 or 58
			helpers.assert_eq(play(plain, { { 58, 1, 1000 }, { 58, 0, 1060 }, { "t", 1500 } }),
				"()()t(" .. code .. "v@58 " .. code .. "^@58)", tap)
		end
	end)

	helpers.it("runs the waiting tap before another dance key, a plain key, a click or a release chord", function()
		local two = engine({ caps_lock = dance({ tap_action = "paste" }), tab = dance({ tap_action = "paste" }) })
		helpers.assert_eq(play(two, { { 58, 1, 1000 }, { 58, 0, 1100 }, { 15, 1, 1120 } }),
			"(29v)(29^)(paste<tap_hold__caps_lock> 29v)")
		two:release_all()
		local plain = engine({ caps_lock = dance({ tap_action = "paste" }) })
		helpers.assert_eq(play(plain, { { 58, 1, 1000 }, { 58, 0, 1100 }, { 30, 1, 1120 } }),
			"(29v)(29^)(paste<tap_hold__caps_lock> 30v)", "the tap leaves before the key that ended it")
		helpers.assert_eq(play(plain, { { 30, 0, 1140 }, { "t", 1600 }, { 58, 1, 3000 }, { 58, 0, 3100 } }), "(pass)t()(29v)(29^)")
		plain:activity()
		helpers.assert_eq(play(plain, { { "t", 3120 } }), "t(paste<tap_hold__caps_lock>)")
		helpers.assert_eq({ plain.dance_active, plain.dance_interrupted }, {})
	end)
end

local function keyboard_cases()
	helpers.it("is one press on two keyboards, ended by the last to let go", function()
		local e = engine({ left_ctrl = dance() })
		helpers.assert_eq(play(e, { { 29, 1, 1000, A }, { 29, 1, 1010, B }, { 29, 1, 1020, B }, { 29, 0, 1100, A },
			{ 29, 0, 1110, B }, { "t", 1500 } }), "(29v)()()()(29^)t()")
	end)

	helpers.it("ignores a release from a keyboard that was since replugged", function()
		local e = engine({ caps_lock = dance() })
		play(e, { { 58, 1, 6000, A } })
		helpers.assert_eq(play(e, { { 58, 0, 6050, { source = "a", generation = 2 } }, { 58, 0, 6100, A }, { "t", 6600 } }),
			"()(29^ copy<tap_hold__caps_lock>)t()")
	end)

	helpers.it("repeats only an at-once key, on the keyboard that holds it", function()
		local e = engine({ backspace = { tap_action = "", time_activation_seconds = TERM, tap_action_2 = "cut" },
			caps_lock = dance() })
		helpers.assert_eq(play(e, { { 14, 1, 1000, A }, { 14, 2, 1300, A }, { 14, 2, 1330, B }, { 14, 0, 1400, A } }),
			"(14v 14^)(14v 14^)()()")
		helpers.assert_eq(play(e, { { 58, 1, 3000, A }, { 58, 2, 3300, A }, { 58, 0, 3100, A } }), "(29v)()(29^ copy<tap_hold__caps_lock>)")
	end)

	helpers.it("dances a key set apart on one keyboard, under its own binding", function()
		local apart = { pad = { keys = { caps_lock = { code = "CapsLock", evdev = 58, typing = false,
			binding = "tap_hold__pad__CapsLock", config = dance({ tap_action = "paste" }) } }, chords = {} } }
		local e = engine({}, { keyboards = apart, keyboard_of = function(source) return source == "a" and "pad" or nil end })
		local own = e:key_code(58, "a")
		helpers.assert_eq(e.dances[own].binding, "tap_hold__pad__CapsLock")
		helpers.assert_eq(e.dances[58], nil)
	end)
end

local function chord_cases()
	helpers.it("types no tap for a key let go under its release partner", function()
		local on = true
		local e = engine({ left_ctrl = dance() }, { release_partners = { [29] = { 42 } }, partners_live = function() return on end })
		local steps = { { 42, 1, 900 }, { 29, 1, 1000 }, { 29, 0, 1100 }, { 42, 0, 1150 }, { "t", 1500 } }
		helpers.assert_eq(play(e, steps), "(pass)(29v)(29^)(pass)t()")
		on = false
		for _, step in ipairs(steps) do step[#step] = step[#step] + 2000 end
		helpers.assert_eq(play(e, steps), "(pass)(29v)(29^ copy<tap_hold__left_ctrl>)(pass)t()")
	end)

	helpers.it("types no tap for a Ctrl struck or let go under CapsLock or Left Alt", function()
		for _, other in ipairs({ 58, 56 }) do
			local e = engine({ left_ctrl = dance() })
			helpers.assert_eq(play(e, { { other, 1, 900 }, { 29, 1, 1000 }, { 29, 0, 1100 }, { other, 0, 1150 }, { "t", 1500 } }),
				"(pass)(29v)(29^)(pass)t()", "under " .. other)
			helpers.assert_eq(play(e, { { 29, 1, 3000 }, { other, 1, 3010 }, { 29, 0, 3100 }, { other, 0, 3150 }, { "t", 3500 } }),
				"(29v)(pass)(29^)(pass)t()", "pressed after " .. other)
		end
	end)

	helpers.it("lends the hold to a pair and takes it back, unless the key came up", function()
		local e = engine({ left_shift = dance({ hold_modifier = "shift" }) })
		play(e, { { 42, 1, 1000 }, { "t", 1300 } })
		local rows, frame = e:combination_lift(42)
		helpers.assert_eq({ spell(rows), spell(e:combination_restore(frame)) }, { "42^", "42v" })
		helpers.assert_eq(play(e, { { 42, 0, 1400 } }), "(42^)")
		play(e, { { 42, 1, 2000 }, { "t", 2300 } })
		rows, frame = e:combination_lift(42)
		play(e, { { 42, 0, 2400 } })
		helpers.assert_eq(spell(e:combination_restore(frame)), "")
		helpers.assert_eq({ spell((e:combination_lift(42))), spell((e:combination_lift(30))) }, { "", "" })
	end)

	helpers.it("lends a layer hold the same way", function()
		local e = engine({ left_alt = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = TERM,
			tap_action_2 = "cut" } })
		play(e, { { 56, 1, 1000 }, { "t", 1300 } })
		local rows, frame = e:combination_lift(56)
		helpers.assert_eq({ spell(rows), e.layer_depth }, { "", 0 })
		helpers.assert_eq({ spell(e:combination_restore(frame)), e.layer_depth }, { "", 1 })
		rows, frame = e:combination_lift(56)
		play(e, { { 56, 0, 1400 } })
		helpers.assert_eq({ spell(e:combination_restore(frame)), e.layer_depth }, { "", 0 })
	end)

	helpers.it("forgets every dance when everything is released", function()
		local e = engine({ caps_lock = dance() })
		play(e, { { 58, 1, 3000, A }, { "t", 3300 } })
		e:activity()
		helpers.assert_eq(spell(e:release_all()), "29^")
		local caps = e.dances[58]
		helpers.assert_eq({ e.dance_active, e.dance_interrupted, caps.held, caps.eager_down, next(caps.sources) }, {})
		helpers.assert_eq(play(e, { { 58, 0, 3400, A }, { "t", 4000 }, { 58, 1, 4100, A }, { 58, 0, 4180, A }, { "t", 4600 } }),
			"(pass)t()(29v)(29^ copy<tap_hold__caps_lock>)t()")
	end)

	helpers.it("is the key itself under a held modifier, and on the layer", function()
		local e = engine({ backspace = { tap_action = "", time_activation_seconds = TERM, tap_action_2 = "cut" } })
		helpers.assert_eq(play(e, { { 29, 1, 1000 }, { 14, 1, 1010 }, { 14, 0, 1020 }, { 29, 0, 1030 } }), "(pass)(pass)(pass)(pass)")
		local typed = engine({ tab = dance() })
		helpers.assert_eq(play(typed, { { 29, 1, 1000 }, { 15, 1, 1010 }, { 15, 0, 1020 }, { 29, 0, 1030 } }), "(pass)(pass)(pass)(pass)")
		local layered = engine({ left_alt = { hold_layer = "nav", tap_action = "backspace" }, caps_lock = dance() })
		play(layered, { { 56, 1, 2000 } })
		helpers.assert_eq(layered.layer_depth, 1)
		play(layered, { { 58, 1, 2010 } })
		helpers.assert_eq(layered.dance_active, nil)
	end)
end

local LAYER_KEY = { hold_layer = "nav", tap_action = "backspace", time_activation_seconds = TERM }

local function shared_state_cases()
	helpers.it("counts its own layer only, whatever else holds one", function()
		local e = engine({ caps_lock = dance(), left_alt = LAYER_KEY })
		play(e, { { 58, 1, 1000 }, { "t", 1300 }, { 56, 1, 1310 } })
		helpers.assert_eq(e.layer_depth, 1)
		local rows, frame = e:combination_lift(58)
		helpers.assert_eq({ spell(rows), e.layer_depth }, { "29^", 1 })
		helpers.assert_eq({ spell(e:combination_restore(frame)), e.layer_depth }, { "29v", 1 })
		play(e, { { 58, 0, 1400 } })
		helpers.assert_eq(e.layer_depth, 1)
		play(e, { { 58, 1, 3000 }, { "t", 3300 } })
		e:combination_lift(58)
		play(e, { { 58, 0, 3400 } })
		helpers.assert_eq(e.layer_depth, 1)
		local layered = engine({ caps_lock = dance({ hold_modifier = "", hold_layer = "nav" }) })
		play(layered, { { 58, 1, 1000 }, { "t", 1300 } })
		layered:combination_hold({ layer = true })
		helpers.assert_eq(layered.layer_depth, 2)
		play(layered, { { 58, 0, 1400 } })
		helpers.assert_eq(layered.layer_depth, 1, "a pair's layer stays")
	end)

	helpers.it("lends every modifier of a combination", function()
		local e = engine({ caps_lock = dance({ hold_modifier = "ctrl+shift" }) })
		play(e, { { 58, 1, 1000 }, { "t", 1300 } })
		local rows, frame = e:combination_lift(58)
		helpers.assert_eq({ spell(rows), spell(e:combination_restore(frame)) }, { "42^ 29^", "29v 42v" })
	end)

	helpers.it("runs a later count's action hold after the first count was held", function()
		local e = engine({ caps_lock = dance({ tap_action = "enter", hold_after_taps_1 = "paste" }) })
		play(e, { { 58, 1, 1000 }, { "t", 1300 }, { 58, 0, 1400 }, { "t", 2000 } })
		helpers.assert_eq(play(e, { { 58, 1, 3000 }, { 58, 0, 3060 }, { 58, 1, 3100 }, { "t", 3400 }, { 58, 0, 3450 } }),
			"(29v)(29^)()t(paste<tap_hold__caps_lock>)()")
	end)

	helpers.it("spoils the tap of a tap-hold key held under it", function()
		local e = engine({ tab = { tap_action = "copy", hold_modifier = "alt", time_activation_seconds = TERM },
			caps_lock = dance() })
		helpers.assert_eq(play(e, { { 15, 1, 1000 }, { 58, 1, 1010 }, { 15, 0, 1060 }, { 58, 0, 1500 } }), "(56v)(29v)(56^)(29^ copy<tap_hold__caps_lock>)", "the Tab let go types no tap")
	end)

	helpers.it("knows a dance key is down, and no longer once it is up, for the keys bound with it", function()
		local e = engine({ caps_lock = dance(), left_ctrl = dance({ tap_action = "paste" }) })
		play(e, { { 58, 1, 1000 } })
		helpers.assert_eq(play(e, { { 29, 1, 1010 }, { 29, 0, 1100 }, { "t", 1600 } }):find("paste", 1, true), nil)
		play(e, { { 58, 0, 1700 }, { "t", 2500 } })
		helpers.assert_true(play(e, { { 29, 1, 3000 }, { 29, 0, 3100 }, { "t", 3600 } }):find("paste", 1, true) ~= nil)
	end)

	helpers.it("types no Backspace for a layer Left Alt let go with CapsLock down", function()
		local keys = { left_alt = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = TERM, tap_action_2 = "cut" } }
		local e = engine(keys)
		local plain = play(e, { { 56, 1, 1000 }, { 56, 0, 1100 }, { "t", 1600 } })
		local under = play(engine(keys), { { 56, 1, 1000 }, { 58, 1, 1020 }, { 56, 0, 1100 }, { 58, 0, 1110 }, { "t", 1600 } })
		helpers.assert_true(plain:find("14v", 1, true) ~= nil, plain)
		helpers.assert_eq(under:find("14v", 1, true), nil, under)
	end)

	helpers.it("takes a second press of one keyboard as the same press", function()
		local e = engine({ caps_lock = dance() })
		helpers.assert_eq(play(e, { { 58, 1, 1000 }, { 58, 1, 1010 }, { 58, 0, 1100 }, { "t", 1600 } }),
			"(29v)()(29^ copy<tap_hold__caps_lock>)t()")
	end)
end

local function shape_cases()
	helpers.it("gives a key held as nothing no first hold, and reads only filled slots", function()
		local built = engine({ tab = { tap_action = "copy", tap_action_2 = "cut", time_activation_seconds = 1 } }).dances[15]
		helpers.assert_eq({ built.holds[1], built.shape.term_ms, built.shape.lone_tap_ms, built.shape.tap_min_ms }, { nil, 1000, 0, 0 })
		for _, empty in ipairs({ "", 3 }) do
			helpers.assert_eq(engine({ tab = { tap_action = "copy", tap_action_2 = empty } }).dances, nil)
		end
	end)

	helpers.it("treats a key set apart that types as itself under a modifier, another as not", function()
		for _, typing in ipairs({ true, false }) do
			local apart = { pad = { keys = { KeyA = { code = "KeyA", evdev = 30, typing = typing, binding = "b",
				config = dance({ tap_action = "paste" }) } }, chords = {} } }
			local e = engine({}, { keyboards = apart, keyboard_of = function() return "pad" end })
			helpers.assert_eq(e.dances[e:key_code(30, "a")].native_under_modifier, typing)
		end
	end)

	helpers.it("points a field name defect at who built the engine, and asks nothing about a one-shot", function()
		local ok, err = pcall(engine, { caps_lock = dance() }, { tap_dance_fields = 3 })
		helpers.assert_true(not ok and tostring(err):find("engine%.lua:%d+: ") ~= nil, tostring(err))
		local asked = {}
		local e = engine({ caps_lock = dance({ tap_action = "one_shot_shift" }) }, { key_text = function() end,
			plan_text = function() end, one_shot_result = function() end,
			tap_blocked = function(tap) asked[#asked + 1] = tap return true end })
		play(e, { { 58, 1, 1000 }, { 58, 0, 1100 }, { "t", 1600 } })
		helpers.assert_eq({ asked, e.one_shot_until ~= nil }, { {}, true })
	end)

	helpers.it("types the tap of a release partner struck without its partner", function()
		local e = engine({ left_ctrl = dance() }, { release_partners = { [29] = { 42 } }, partners_live = function() return true end })
		helpers.assert_eq(play(e, { { 29, 1, 1000 }, { 29, 0, 1100 }, { "t", 1500 } }),
			"(29v)(29^ copy<tap_hold__left_ctrl>)t()")
	end)
end

helpers.describe("tap-dance keys: shared state (engine-dance-holds)", shared_state_cases)
helpers.describe("tap-dance keys: shapes (engine-dance-holds)", shape_cases)
helpers.describe("tap-dance keys: building (engine-dance-holds)", building_cases)
helpers.describe("tap-dance keys: holds (engine-dance-holds)", hold_cases)
helpers.describe("tap-dance keys: taps (engine-dance-holds)", tap_cases)
helpers.describe("tap-dance keys: keyboards (engine-dance-holds)", keyboard_cases)
helpers.describe("tap-dance keys: pairs and releases (engine-dance-holds)", chord_cases)
