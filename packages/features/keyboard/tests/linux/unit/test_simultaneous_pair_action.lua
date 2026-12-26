--- tests/unit/keyboard/test_simultaneous_pair_action.lua

--- ==============================================================================
--- MODULE: Two Keys Struck Together
--- DESCRIPTION:
--- The first key of a simultaneous pair waits a moment for its partner. Struck in
--- time, the two give their action once and neither key is typed; everything the
--- pair was judged under (window, settings, generation) must still hold when the
--- action runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.combination_engine_desk")

local assert_eq = helpers.assert_eq
local CAPS, TAB, SHIFT, SPACE, A, B = Desk.CAPS, Desk.TAB, Desk.SHIFT, Desk.SPACE, Desk.A, Desk.B
local BINDING = "combination__caps_lock_then_tab"
local OTHER = { source = "usb" }

--- CapsLock, then Tab in time.
local function strike(desk, tab_receipt)
	assert_eq(desk.key(CAPS, 1, 0).text, "")
	return desk.key(TAB, 1, 40, tab_receipt)
end

--- Whether the action of a pair just struck still runs once `change` happened.
local function runs_after(change)
	local ran = 0
	Desk.with({}, function(desk)
		local struck = strike(desk)
		assert_eq(struck.action, "copy")
		assert_eq(struck.frame.ack(true), true)
		change(desk)
		struck.frame.run(function() ran = ran + 1 end, Desk.receipt())
	end)
	return ran == 1
end

local function action_cases()
	helpers.it("gives the pair's action once, and neither key", function()
		Desk.with({}, function(desk)
			local struck, ran = strike(desk), {}
			assert_eq({ struck.text, struck.action, struck.binding }, { "", "copy", BINDING })
			assert_eq(struck.frame.owned, true)
			assert_eq(struck.frame.replay, nil, "the second key is not typed again")
			assert_eq(rawequal(struck.frame.buffered, desk.tokens[1]), true, "delivered to the first key's window")
			assert_eq(struck.frame.delivery_current(), true)
			assert_eq(struck.frame.ack(true), true)
			assert_eq(struck.frame.run(function(...) ran[#ran + 1] = { ... } end, Desk.receipt()), true)
			assert_eq(ran, { { "copy", BINDING } })
			for _, event in ipairs({ { TAB, 2, 50 }, { CAPS, 2, 55 }, { TAB, 0, 60 }, { CAPS, 0, 70 } }) do
				local answer = desk.key(event[1], event[2], event[3])
				assert_eq({ answer.text, answer.action, answer.frame }, { "", nil, nil })
			end
			assert_eq({ desk.key(CAPS, 1, 500).text, desk.key(TAB, 1, 540).action }, { "", "copy" }, "and again the next time")
		end)
	end)

	helpers.it("asks the hook to keep each press while that press is being decided, never after", function()
		Desk.with({}, function(desk)
			local still = {}
			desk.on_check = function(token) still[desk.native.buffered_request_current(desk.pairs, token.code, token.at_ms)] = true end
			strike(desk)
			assert_eq(desk.known, { true, true })
			assert_eq({ desk.tokens[1].code, desk.tokens[2].code, still[true], still[false] }, { CAPS, TAB, nil, true })
		end)
	end)

	helpers.it("waits for the partner up to the delay, included", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 1000)
			assert_eq(desk.pairs:tick(1000 + Desk.THRESHOLD), {})
			assert_eq(desk.key(TAB, 1, 1000 + Desk.THRESHOLD).action, "copy")
		end)
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 1000)
			local late = desk.key(TAB, 1, 1001 + Desk.THRESHOLD)
			assert_eq({ late.text, late.action, late.frame.replay }, { "29:1", nil, true })
		end)
	end)

	helpers.it("takes the partner on another keyboard, and only its own keys back (kcd-7)", function()
		Desk.with({}, function(desk)
			local struck = strike(desk, Desk.receipt(OTHER))
			assert_eq(struck.action, "copy")
			assert_eq(struck.frame.ack(true), true)
			assert_eq(desk.key(TAB, 0, 60, Desk.receipt(OTHER)).text, "", "the pair's own key")
			assert_eq(desk.key(TAB, 1, 70, Desk.receipt(OTHER)).text, "pass", "struck again, it is typed")
			assert_eq(desk.key(CAPS, 0, 80).text, "")
		end)
	end)
end

local function currency_cases()
	helpers.it("runs the action only while what the pair was struck under still holds", function()
		assert_eq(runs_after(function() end), true)
		for name, change in pairs({
			window = function(desk) desk.window = "terminal" end,
			["the first key's window"] = function(desk) desk.tokens[1].window = "closed" end,
			["the second key's window"] = function(desk) desk.tokens[2].window = "closed" end,
			settings = function(desk) desk.settings = false end,
			["the settings owner's module"] = function() package.loaded["shortcuts.engine.key_combinations"] = {} end,
			["the settings owner's observer"] = function()
				package.loaded["shortcuts.engine.key_combinations"].buffered_settings_current = function() return true end
			end,
			["the running configuration"] = function(desk) desk.runtime = false end,
			["the pair's action"] = function(desk) desk.chord = false end,
			retirement = function(desk) desk.pairs:release_all() end,
		}) do
			assert_eq(runs_after(change), false, name)
		end
	end)

	helpers.it("lets both keys come up before the action runs", function()
		assert_eq(runs_after(function(desk) desk.up[CAPS], desk.up[TAB] = true, true end), true)
	end)

	helpers.it("lets go of a pair whose window is gone when its keys move, without typing them", function()
		for name, change in pairs({
			window = function(desk) desk.window = "terminal" end,
			configuration = function(desk) desk.runtime = false end,
		}) do
			for _, event in ipairs({ { TAB, 0 }, { CAPS, 2 } }) do
				Desk.with({}, function(desk)
					assert_eq(strike(desk).frame.ack(true), true)
					change(desk)
					local answer = desk.key(event[1], event[2], 90)
					assert_eq({ answer.text, answer.action, answer.frame.replay }, { "", nil, false }, name)
					assert_eq(#answer.frame.orphans, 2, "both kept presses are given back")
					assert_eq(answer.frame.ack(true), true)
				end)
			end
		end
	end)

	helpers.it("types nothing of a pair the hook cannot vouch for", function()
		Desk.with({}, function(desk)
			strike(desk).frame.ack(true)
			local answer = desk.key(TAB, 0, 90, { ready = true, physical = false, source = "laptop", generation = Desk.GENERATION })
			assert_eq({ answer.text, answer.frame }, { "pass", nil })
			assert_eq(desk.key(TAB, 0, 95).text, "", "its real release still belongs to the pair")
		end)
	end)
end

--- What the hook must do with Tab after CapsLock when `change` makes the pair
--- impossible: the plain first key, then Tab again.
local function plain(change, over)
	Desk.with(over or {}, function(desk)
		desk.key(CAPS, 1, 0)
		change(desk)
		local answer = desk.key(TAB, 1, 40)
		assert_eq({ answer.text, answer.action, answer.binding, answer.frame.replay }, { "29:1", nil, nil, true })
		assert_eq(rawequal(answer.frame.buffered, desk.tokens[1]), true)
		assert_eq(answer.frame.ack(true), true)
		assert_eq(desk.key(TAB, 1, 40).text, "pass")
	end)
end

local function refusal_cases()
	helpers.it("types both keys when the pair's action is refused at the last moment", function()
		plain(function(desk) desk.options.capture_chord = function() return nil end end)
		plain(function(desk) desk.chord = false end)
	end)

	helpers.it("types both keys when the second press cannot be kept, or the first is already up", function()
		plain(function(desk) desk.no_token = TAB end)
		plain(function(desk) desk.on_capture = function(code) desk.up[code] = true end end)
		plain(function(desk) desk.up[CAPS] = true end)
		plain(function(desk)
			-- Up while the hook keeps the second press.
			desk.on_capture = function(code) desk.up[CAPS] = desk.up[CAPS] or code == TAB end
		end)
	end)

	helpers.it("types both keys, in order, when the partner is not one", function()
		for _, code in ipairs({ A, SPACE }) do
			Desk.with({}, function(desk)
				desk.key(CAPS, 1, 0)
				local answer = desk.key(code, 1, 40)
				assert_eq({ answer.text, answer.action, answer.frame.replay }, { "29:1", nil, true })
				assert_eq({ answer.frame.ack(true), desk.key(code, 1, 40).text }, { true, "pass" })
			end)
		end
	end)

	helpers.it("types the first key when it repeats or comes up alone", function()
		for _, value in ipairs({ 2, 0 }) do
			Desk.with({}, function(desk)
				desk.key(CAPS, 1, 0)
				local answer = desk.key(CAPS, value, 40)
				assert_eq({ answer.text, answer.action, answer.frame.replay }, { "29:1", nil, true })
				assert_eq({ answer.frame.ack(true), desk.key(CAPS, value, 40).text }, { true, value == 0 and "29:0 28:1 28:0" or "" })
			end)
		end
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			assert_eq(desk.key(TAB, 0, 40).action, nil, "a release of the partner is no press")
		end)
	end)
end

local function refusal_more_cases()
	helpers.it("keeps no key waiting outside a pair it can be the first of", function()
		local cases = {
			{ "no simultaneous pair", options = { chords = false } },
			{ "no pair settings", options = { chord_settings = false } },
			{ "a pair without action", options = { chords = { caps_lock_then_tab = "none" } } },
			{ "a pair it only ends", options = { chords = { tab_then_caps_lock = "copy" } } },
			{ "a plain key held", hold = { A } },
			{ "a pair key held", hold = { SHIFT } },
			{ "changed settings", change = function(desk) desk.settings = false end },
			{ "no settings answer", change = function(desk) desk.settings = 1 end },
			{ "changed configuration", change = function(desk) desk.runtime = false end },
			{ "a layer held", change = function(desk) desk.base.layer_depth = 1 end },
			{ "a press the hook does not keep", change = function(desk) desk.no_token = CAPS end },
			{ "a press already up", change = function(desk)
				desk.on_capture = function(code) desk.up[code] = true end
			end },
			{ "a repeat", value = 2 },
			{ "a virtual key", receipt = Desk.receipt({ physical = false }) },
		}
		for _, case in ipairs(cases) do
			Desk.with({ options = case.options }, function(desk)
				for _, held in ipairs(case.hold or {}) do desk.key(held, 1, 0) end
				if case.change then case.change(desk) end
				desk.key(CAPS, case.value or 1, 10, case.receipt)
				local tab = desk.key(TAB, 1, 20)
				assert_eq({ tab.action, tab.frame and tab.frame.buffered }, { nil, nil }, case[1])
			end)
		end
	end)

	helpers.it("waits again once the key held before is up", function()
		for _, held in ipairs({ A, B, SHIFT }) do
			Desk.with({}, function(desk)
				desk.key(held, 1, 0)
				desk.key(held, 0, 10)
				assert_eq(strike(desk).action, "copy")
			end)
		end
	end)

	helpers.it("types a key at once while another key of a pair is held", function()
		Desk.with({}, function(desk)
			assert_eq({ desk.key(TAB, 1, 0).text, desk.key(CAPS, 1, 10).text }, { "pass", "29:1" })
		end)
	end)

	helpers.it("starts no pair while one is still held", function()
		Desk.with({ options = { chords = { caps_lock_then_tab = "copy", left_shift_then_space = "paste" } } }, function(desk)
			assert_eq(strike(desk).frame.ack(true), true)
			assert_eq(desk.key(SHIFT, 1, 60).text, "pass")
			assert_eq(desk.key(SPACE, 1, 70).action, nil)
		end)
	end)
end

helpers.describe("simultaneous pair: the action", action_cases)
helpers.describe("simultaneous pair: what it was struck under", currency_cases)
helpers.describe("simultaneous pair: plain keys instead", refusal_cases)
helpers.describe("simultaneous pair: no key waiting for nothing", refusal_more_cases)
