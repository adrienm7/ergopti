--- tests/unit/keyboard/tap_hold/engine/test_engine_roll_on_two_keyboards.lua

--- ==============================================================================
--- MODULE: Undecided Key Pressed On A Second Keyboard (Linux)
--- DESCRIPTION:
--- A typing key still undecided becomes its hold when a second keyboard presses
--- it too: neither press is a tap, each release lets go of its own share, and
--- nothing is decided once the window or the engine's state changed underneath.
--- ==============================================================================

local helpers = require("tests.helpers")

local Script = require("tests.unit.keyboard.tap_hold.engine.two_keyboards_script")
local plays, receipt = Script.plays, Script.receipt

local CAPS = 58

local function engine(hold, over)
	local key = { tap_action = "caps_lock", time_activation_seconds = 0.2 }
	for name, value in pairs(hold) do key[name] = value end
	local options = { roll_keys = { "caps_lock" } }
	for name, value in pairs(over or {}) do options[name] = value end
	return Script.engine({ caps_lock = key, win = { tap_action = "paste" } }, options)
end

--- Installs a capture port on `e`. `port.on_capture` and `port.on_current` run
--- once, at the next question asked.
local function capture_on(e)
	local port = { tokens = {}, lost = false }
	local function once(name)
		local callback = port[name]
		port[name] = nil
		if callback then callback() end
	end
	local function capture(code)
		once("on_capture")
		local token = { code = code }
		port.tokens[#port.tokens + 1] = token
		return token
	end
	local function current()
		once("on_current")
		return not port.lost
	end
	helpers.assert_eq(e:set_roll_origin_capture(capture, current), true)
	return port
end

local function decision_cases()
	helpers.it("becomes the hold of both keyboards, and taps for neither", function()
		for _, order in ipairs({ { "a", "b" }, { "b", "a" } }) do
			local e = engine({ hold_modifier = "ctrl+shift" })
			plays(e, ([[
				a caps v 1000 =
				b caps v 1010 = 29v 42v
				FIRST caps ^ 1100 =
				LAST caps ^ 1110 = 42^ 29^
				a A v 1120 = pass
			]]):gsub("FIRST", order[1]):gsub("LAST", order[2]))
			helpers.assert_eq({ next(e.key_refs), next(e.held), e.undecided }, {})
		end
	end)

	helpers.it("keeps the layer on until the last keyboard lets go", function()
		local e = engine({ hold_layer = "nav" })
		plays(e, [[
			a caps v 1000 =
			b caps v 1010 =
		]])
		helpers.assert_eq(e.layer_depth, 2)
		plays(e, [[
			a caps ^ 1100 =
			b A v 1110 = 105v
			b A ^ 1120 = 105^
			b caps ^ 1130 =
			b A v 1140 = pass
		]])
	end)

	helpers.it("sends the key held back under the hold, with the action it runs", function()
		plays(engine({ hold_modifier = "ctrl" }), [[
			a caps v 1000 =
			a win v 1010 =
			b caps v 1020 = 29v paste<tap_hold__win>
			a caps ^ 1100 =
			b caps ^ 1110 = 29^
		]])
	end)

	helpers.it("knows the key is down although the hook's snapshot does not list it", function()
		local e = engine({ hold_modifier = "ctrl" })
		for _, name in ipairs({ "a", "b" }) do e:process(CAPS, 1, 1000, receipt(name, {})) end
		helpers.assert_eq(e.physical_down, { [CAPS] = true })
	end)

	helpers.it("gives the second press a step of its own after the hold's", function()
		local e = engine({ hold_modifier = "ctrl" })
		local port = capture_on(e)
		plays(e, [[
			a caps v 1000 =
		]])
		local rows, tap, binding, journal = e:process(CAPS, 1, 1010, receipt("b"))
		helpers.assert_eq(Script.spell(rows, tap, binding, journal), "29v")
		helpers.assert_eq({ #journal, #port.tokens }, { 2, 2 })
		for index, said in ipairs({ "29v", "" }) do
			helpers.assert_eq(Script.spell(journal[index].rows), said)
			helpers.assert_true(rawequal(journal[index].origin, port.tokens[index]), "step " .. index)
		end
	end)
end

local function refusal_cases()
	helpers.it("decides nothing once the first press's window is gone, and stays the first keyboard's", function()
		local e = engine({ hold_modifier = "ctrl" })
		local port = capture_on(e)
		plays(e, [[
			a caps v 1000 =
		]])
		port.lost = true
		plays(e, [[
			b caps v 1010 = refused
		]])
		port.lost = false
		plays(e, [[
			b caps ^ 1020 =
			a caps ^ 1100 = 58v 58^
		]])
		helpers.assert_eq({ next(e.held), next(e.key_refs) }, {})
	end)

	helpers.it("refuses a second press whose own window cannot be captured", function()
		local e = engine({ hold_modifier = "ctrl" })
		local captures = 0
		e:set_roll_origin_capture(function() captures = captures + 1; return captures == 1 and {} or nil end,
			function() return true end)
		plays(e, "a caps v 1000 =\nb caps v 1010 = refused\na caps ^ 1100 = 58v 58^")
	end)

	--- What may change underneath while the capture port is asked.
	local CHANGES = {
		["the engine was stopped"] = function(e) e:release_all() end,
		["the same press was already taken"] = function(e) e:process(CAPS, 1, 1010, receipt("b")) end,
		["another keyboard took the hold over"] = function(e)
			e:process(CAPS, 1, 1010, receipt("c"))
			e:process(CAPS, 0, 1010, receipt("a"))
		end,
	}
	for _, moment in ipairs({ "on_capture", "on_current" }) do
		for what, change in pairs(CHANGES) do
			helpers.it("refuses the second press when " .. what .. " meanwhile (" .. moment .. ")", function()
				local e = engine({ hold_modifier = "ctrl" })
				local port = capture_on(e)
				plays(e, [[
					a caps v 1000 =
				]])
				port[moment] = function() change(e) end
				plays(e, [[
					b caps v 1010 = refused
				]])
			end)
		end
	end

	helpers.it("types the key itself, with its repeats, while no window can be captured", function()
		local e = engine({ hold_modifier = "ctrl" })
		local lost = true
		e:set_roll_origin_capture(function() return not lost and {} or nil end, function() return true end)
		plays(e, [[
			- caps v 1000 = pass
			- caps r 1010 = pass
			- caps r 1020 = pass
			- caps ^ 1030 = pass
		]])
		lost = false
		plays(e, [[
			- caps v 1040 =
			- caps ^ 1050 = 58v 58^
		]])
		lost = true
		e:combination_hold({ mods = { CAPS } })
		plays(e, "- caps v 1060 =")
	end)
end

local function time_cases()
	helpers.it("runs the action held back once the threshold passes, under its own binding", function()
		plays(engine({ hold_modifier = "ctrl" }), [[
			a caps v 1000 =
			a win v 1010 =
			tick 1200 =
			tick 1201 = 29v@58 paste<tap_hold__win>@58
			tick 1300 =
		]])
	end)

	helpers.it("counts a delayed hold once, however often the clock runs", function()
		local e = Script.engine({ right_ctrl = { tap_action = "one_shot_shift", time_activation_seconds = 0.2 } })
		plays(e, "- rctrl v 1000 =\ntick 1201 = 42v@97\ntick 1301 =\ntick 1401 =")
		helpers.assert_eq(e.key_refs, { [42] = 1 })
	end)

	helpers.it("presses a delayed hold for each keyboard past its own threshold, and lifts it with the last", function()
		plays(Script.engine({ right_ctrl = { tap_action = "one_shot_shift", time_activation_seconds = 0.2 } }), [[
			a rctrl v 1000 =
			b rctrl v 1100 =
			tick 1200 =
			tick 1201 = 42v@97
			tick 1301 =
			a rctrl ^ 1400 =
			b rctrl ^ 1410 = 42^
		]])
	end)
end

helpers.describe("an undecided key on two keyboards: decision (engine-roll-two-keyboards)", decision_cases)
helpers.describe("an undecided key on two keyboards: refusal (engine-roll-two-keyboards)", refusal_cases)
helpers.describe("an undecided key on two keyboards: time (engine-roll-two-keyboards)", time_cases)
