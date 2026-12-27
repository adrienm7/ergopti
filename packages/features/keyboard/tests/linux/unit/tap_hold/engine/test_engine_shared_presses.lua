--- tests/unit/keyboard/tap_hold/engine/test_engine_shared_presses.lua

--- ==============================================================================
--- MODULE: One Key Pressed On Several Keyboards (Linux)
--- DESCRIPTION:
--- Each keyboard's press of a key keeps what it started as: an action that
--- repeats, a key of the layer, the key itself or a hold. Another keyboard's
--- press of the same key follows the state of that instant, and an event of a
--- replaced or unknown device changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local Script = require("tests.unit.keyboard.tap_hold.engine.two_keyboards_script")
local engine, plays = Script.engine, Script.plays

local CTRL = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = 0.2 }
local ALT_TAB = { tap_action = "copy", hold_modifier = "alt", time_activation_seconds = 0.2 }
local LAYER = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = 0.2 }
local ACTION = { tap_action = "paste" }

local function instant_cases()
	helpers.it("ignores another device's events for an action a keyboard repeats", function()
		plays(engine({ caps_lock = ACTION }), [[
			a caps v 1000 = paste<tap_hold__caps_lock>
			a2 caps r 1010 =
			a! caps r 1020 =
			a? caps r 1030 =
			a2 caps ^ 1040 =
			a! caps ^ 1050 =
			a caps v 1060 =
			a caps ? 1065 =
			a caps r 1070 = paste<tap_hold__caps_lock>
			a caps ^ 1080 =
			a caps v 1090 = paste<tap_hold__caps_lock>
		]])
	end)

	helpers.it("makes a hold of a key held around another key's repeat or release", function()
		for _, edge in ipairs({ "r", "^" }) do
			plays(engine({ caps_lock = CTRL, win = ACTION }), ([[
				a win v 1000 = paste<tap_hold__win>
				a caps v 1010 = 29v
				a win EDGE 1050 = SAID
				a caps ^ 1100 = 29^
			]]):gsub("EDGE", edge):gsub("SAID", edge == "r" and "paste<tap_hold__win>" or ""))
		end
		plays(engine({ caps_lock = CTRL, win = ACTION }), [[
			a win v 1000 = paste<tap_hold__win>
			a caps v 1010 = 29v
			a caps ^ 1100 = 29^ copy<tap_hold__caps_lock>
		]])
	end)

	helpers.it("lets a second keyboard use the layer's key of a key the first one repeats", function()
		local e = engine({ caps_lock = ACTION, left_alt = LAYER }, { nav_layer = { [58] = { mods = {}, keys = { 14 } } } })
		plays(e, [[
			a caps v 1000 = paste<tap_hold__caps_lock>
			a lalt v 1010 =
			b caps v 1020 = 14v
			a caps r 1030 = paste<tap_hold__caps_lock>
			b caps ^ 1040 = 14^
			a caps r 1050 = paste<tap_hold__caps_lock>
			a lalt ^ 1060 =
		]])
		helpers.assert_eq(e.instant_down[58], true, "the first keyboard still holds it")
		plays(e, [[
			a caps ^ 1070 =
		]])
		helpers.assert_eq({ e.instant_down[58], e.layer_keys[58] }, {})
	end)
end

local function swallowed_cases()
	helpers.it("swallows the layer key pressed on a second keyboard for as long as it is down", function()
		local e = engine({ left_alt = LAYER, caps_lock = CTRL })
		plays(e, [[
			a caps v 900 = 29v
			a lalt v 1000 =
			b lalt v 1010 =
			c lalt v 1015 =
			a lalt ^ 1020 =
		]])
		helpers.assert_eq(e.layer_depth, 0, "the second press opened no layer")
		plays(e, [[
			b lalt r 1030 =
			b lalt v 1035 =
			b A v 1040 = pass
			b lalt ^ 1050 =
			c lalt r 1060 =
			c lalt ^ 1070 =
			a caps ^ 1080 = 29^
			b lalt v 2000 =
			b lalt ^ 2100 = 14v 14^
		]])
	end)

	helpers.it("takes the tap from a layer key another keyboard struck too", function()
		plays(engine({ left_alt = LAYER }), [[
			a lalt v 1000 =
			b lalt v 1010 =
			a lalt ^ 1100 =
		]])
	end)
end

local function layer_cases()
	helpers.it("lets a second keyboard use the layer's key of a key the first one holds", function()
		local e = engine({ caps_lock = CTRL, left_alt = LAYER }, { nav_layer = { [58] = { mods = {}, keys = { 14 } } } })
		plays(e, [[
			a caps v 1000 = 29v
			a lalt v 1010 =
			b caps v 1020 = 14v
			b2 caps ^ 1022 =
			b! caps ^ 1023 =
			b caps v 1024 =
			c caps v 1025 =
			c caps ^ 1026 =
			a caps r 1030 =
			b caps ^ 1050 = 14^
			a caps ^ 1060 = 29^
			a lalt ^ 1070 =
		]])
		helpers.assert_eq({ next(e.key_refs), next(e.layer_keys), next(e.held) }, {})
	end)

	helpers.it("keeps the layer key a hold when a second keyboard strikes a key of the layer on it", function()
		plays(engine({ caps_lock = LAYER }, { nav_layer = { [58] = { mods = {}, keys = { 14 } } } }), [[
			a caps v 1000 =
			b caps v 1010 = 14v
			b caps ^ 1020 = 14^
			a caps ^ 1100 =
			a caps v 2000 =
			a caps ^ 2100 = 14v 14^
		]])
	end)
end

local function layer_release_cases()
	helpers.it("repeats and lifts a layer key for its own keyboard once another types the key itself", function()
		plays(engine({ left_alt = LAYER }), [[
			a lalt v 1000 =
			a A v 1010 = 105v
			b A r 1015 =
			a lalt ^ 1020 =
			a A v 1025 =
			b A v 1030 = pass
			c A r 1040 =
			c A ^ 1050 =
			a A r 1060 = 105r
			b A r 1070 = pass
			c A v 1080 = pass
			a A ^ 1090 = 105^
			b A ^ 1100 = pass
			c A ^ 1110 = pass
		]])
	end)

	helpers.it("makes a hold of a key held while two keyboards share a layer key", function()
		plays(engine({ left_alt = LAYER, caps_lock = CTRL }), [[
			a lalt v 1000 =
			a A v 1010 = 105v
			b A v 1020 =
			a lalt ^ 1030 =
			a caps v 1040 = 29v
			b A ^ 1050 =
			a caps ^ 1140 = 29^
			a A ^ 1150 = 105^
		]])
	end)
end

local function own_key_cases()
	helpers.it("keeps the key itself for the keyboard that pressed it on the layer, once the layer is off", function()
		plays(engine({ left_alt = LAYER, tab = ALT_TAB }), [[
			a lalt v 1000 =
			a tab v 1010 = pass
			a lalt ^ 1020 =
			b tab v 1030 = 56v
			a tab r 1040 = pass
			b tab r 1050 =
			c tab ^ 1060 =
			c tab r 1070 =
			a tab v 1080 =
			a2 tab r 1090 =
			a! tab r 1100 =
			a tab ^ 1110 = pass
			b tab ^ 1120 = 194v 194^ 56^ copy<tap_hold__tab>
		]])
	end)

	helpers.it("takes the tap from a key held around the repeat or the release of a key typed as itself", function()
		for _, edge in ipairs({ "r", "^" }) do
			plays(engine({ left_alt = LAYER, tab = ALT_TAB, caps_lock = CTRL }), ([[
				a lalt v 1000 =
				a tab v 1010 = pass
				a lalt ^ 1020 =
				a caps v 1030 = 29v
				a tab EDGE 1040 = pass
				a caps ^ 1130 = 29^
			]]):gsub("EDGE", edge))
		end
	end)

	helpers.it("takes the tap from a key held under a second keyboard's key typed as itself", function()
		plays(engine({ caps_lock = LAYER, tab = ALT_TAB }), [[
			a tab v 1000 = 56v
			a caps v 1010 =
			b tab v 1020 = pass
			a caps ^ 1110 =
			b tab r 1115 = pass
			a tab r 1120 =
			a tab ^ 1130 = 56^
			b tab r 1140 = pass
			b tab ^ 1150 = pass
		]])
	end)
end

local function kept_key_cases()
	helpers.it("offers no key to a pair while a second keyboard types it as itself", function()
		local e = engine({ caps_lock = LAYER, tab = ALT_TAB })
		plays(e, [[
			a tab v 1000 = 56v
			a caps v 1010 =
			b tab v 1020 = pass
			a caps ^ 1110 =
			a tab ^ 1130 = 56^
		]])
		helpers.assert_eq(e:combination_first_available(15), false)
		plays(e, "b tab ^ 1150 = pass")
		helpers.assert_eq(e:combination_first_available(15), true)
	end)

	helpers.it("sends no second press of a key a pair already holds down", function()
		local e = engine({ caps_lock = LAYER, tab = ALT_TAB })
		plays(e, "a tab v 1000 = 56v")
		e:combination_hold({ mods = { 15 } })
		plays(e, "a caps v 1010 =\nb tab v 1020 =")
	end)

	helpers.it("takes no edge the kernel does not name for a repeat", function()
		plays(engine({ left_alt = LAYER, tab = ALT_TAB, caps_lock = CTRL }), [[
			a lalt v 1000 =
			a tab v 1010 = pass
			a lalt ^ 1020 =
			a caps v 1030 = 29v
			a tab ? 1040 = pass
			a caps ^ 1130 = 29^ copy<tap_hold__caps_lock>
		]])
	end)

	helpers.it("swallows the release of a key the pair still holds down", function()
		local e = engine({})
		plays(e, [[
			a lctrl v 1000 = pass
		]])
		local _, pair = e:combination_hold({ mods = { 29 } })
		plays(e, [[
			a lctrl ^ 1010 =
		]])
		helpers.assert_eq(Script.spell(e:combination_release(pair)), "29^")
	end)

	helpers.it("passes nothing more of a key it typed itself on a layer turned into text", function()
		local e = engine({}, { key_text = function(code) return code == 57 and " " or nil end,
			one_shot_result = function(char) return char == " " and "-" or nil end,
			plan_text = function() return { { keycode = 12, mods = {} } } end })
		e:arm_one_shot(1000, function() return true end)
		plays(e, [[
			a space v 1010 = 12v 12^
			a space r 1020 =
			b space ^ 1030 =
		]])
	end)
end

local function hold_cases()
	helpers.it("keeps both modifiers of a hold down until its last keyboard lets go", function()
		local both = { tap_action = "copy", hold_modifier = "ctrl+shift", time_activation_seconds = 0.2 }
		local e = engine({ caps_lock = both })
		plays(e, [[
			a caps v 1000 = 29v 42v
			b caps v 1010 =
			c caps v 1020 =
			b caps r 1030 =
			a caps ^ 1040 =
			b caps ^ 1100 =
			c caps ^ 1110 = 42^ 29^
			a caps v 2000 = 29v 42v
			a caps ^ 2100 = 42^ 29^ copy<tap_hold__caps_lock>
		]])
		helpers.assert_eq(next(e.key_refs), nil)
	end)

	helpers.it("shares a hold the layer also binds, while the layer is off", function()
		plays(engine({ caps_lock = CTRL }, { nav_layer = { [58] = { mods = {}, keys = { 14 } } } }), [[
			a caps v 1000 = 29v
			b caps v 1010 =
			a caps ^ 1100 =
			b caps ^ 1110 = 29^
		]])
	end)
end

local function changed_hold_cases()
	helpers.it("gives a layer key lent to a pair to both keyboards, and none opens the layer", function()
		local e = engine({ left_alt = LAYER })
		plays(e, [[
			a lalt v 1000 =
		]])
		e:combination_lift(56)
		plays(e, [[
			b lalt v 1010 =
			a lalt ^ 1020 =
		]])
		helpers.assert_eq(e:combination_first_available(58), false, "the second keyboard still holds it")
		plays(e, [[
			b A v 1030 = pass
			b lalt ^ 1040 =
		]])
		helpers.assert_eq({ e.layer_depth, e:combination_first_available(58) }, { 0, true })
	end)

	helpers.it("has the layer on once a second keyboard holds its key, though an unnamed release had closed it", function()
		local e = engine({ left_alt = LAYER, caps_lock = LAYER })
		plays(e, [[
			a caps v 1000 =
			- caps ^ 1300 =
			a lalt v 1310 =
			a caps ^ 1600 =
			b lalt v 1610 =
		]])
		helpers.assert_eq(e.layer_depth, 1)
		plays(e, [[
			b A v 1620 = 105v
		]])
	end)

	helpers.it("swallows a press of a hold an unnamed release already let go", function()
		plays(engine({ caps_lock = CTRL }), [[
			a caps v 1000 = 29v
			- caps ^ 1300 = 29^
			b caps v 1310 =
			b caps ^ 1320 =
		]])
	end)

	helpers.it("knows the key is down although the hook's snapshot does not list it", function()
		local e = engine({ caps_lock = CTRL })
		for _, name in ipairs({ "a", "b" }) do e:process(58, 1, 1000, Script.receipt(name, {})) end
		helpers.assert_eq(e.physical_down, { [58] = true })
	end)

	helpers.it("holds nothing more when it was stopped while a release was being decided", function()
		local e
		e = engine({ caps_lock = CTRL }, { tap_blocked = function() e:release_all(); return false end })
		plays(e, [[
			a caps v 1000 = 29v
			b caps v 1010 =
			a caps ^ 1100 =
		]])
		helpers.assert_eq({ e.held[58], e.physical_down[58] }, {})
		plays(e, [[
			a caps v 2000 = 29v
		]])
	end)
end

local function receipt_cases()
	helpers.it("takes an event without a whole receipt as the engine's only keyboard", function()
		for _, receipt in ipairs({ { source = "", generation = 1 }, { source = "a" }, { source = 3, generation = 1 },
			{ source = "a", generation = "1" } }) do
			local e = engine({ caps_lock = CTRL })
			e:process(58, 1, 1000, receipt)
			receipt.generation = receipt.generation == 1 and 2 or receipt.generation
			helpers.assert_eq(Script.spell(e:process(58, 0, 1100, receipt)), "29^ copy<tap_hold__caps_lock>")
		end
	end)

	helpers.it("still knows a key down after its repeat", function()
		local e = engine({})
		plays(e, [[
			a K v 1000 = pass
			a K r 1010 = pass
		]])
		helpers.assert_eq(e.physical_down[37], true)
	end)

	helpers.it("raises a layout's failure as it was, and answers the next key", function()
		local failing = true
		local e = engine({}, { key_text = function() if failing then error("no layout", 0) end end })
		e:arm_one_shot(1000, function() return true end)
		local ok, err = pcall(e.process, e, 30, 1, 1010, Script.receipt("a"))
		helpers.assert_eq({ ok, err }, { false, "no layout" })
		failing = false
		plays(e, [[
			a B v 1020 = pass
			a B ^ 1030 = pass
		]])
	end)

	helpers.it("still owns a key whose press another key's press interrupted", function()
		local e
		local inside = false
		e = engine({}, { key_text = function(code)
			if code == 30 and not inside then
				inside = true
				e:process(48, 1, 1010, Script.receipt("a"))
			end
		end })
		e:arm_one_shot(1000, function() return true end)
		plays(e, [[
			a A v 1010 = pass
			b A ^ 1020 =
			a A ^ 1040 = pass
			a B ^ 1050 = pass
		]])
	end)
end

helpers.describe("one key on several keyboards: actions (engine-shared-presses)", instant_cases)
helpers.describe("one key on several keyboards: layer (engine-shared-presses)", layer_cases)
helpers.describe("one key on several keyboards: the key itself (engine-shared-presses)", own_key_cases)
helpers.describe("one key on several keyboards: holds (engine-shared-presses)", hold_cases)
helpers.describe("one key on several keyboards: receipts (engine-shared-presses)", receipt_cases)
helpers.describe("one key on several keyboards: the layer key (engine-shared-presses)", swallowed_cases)
helpers.describe("one key on several keyboards: once the layer is off (engine-shared-presses)", layer_release_cases)
helpers.describe("one key on several keyboards: a key already down (engine-shared-presses)", kept_key_cases)
helpers.describe("one key on several keyboards: a hold changed meanwhile (engine-shared-presses)", changed_hold_cases)
