--- tests/unit/keyboard/engine/rule_modules/test_relayed_actions_numbers.lua

--- ==============================================================================
--- MODULE: The Numbers That Relay Actions
--- DESCRIPTION:
--- An action Karabiner has no keys for is three presses of F17; Hammerspoon
--- reads them back. What each number types, which keyboards need the hotkeys,
--- how a number cut short or without an action ends, and each refusal's line.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "keyboard.engine.runtime.relayed_actions"
local MODULES = { MODULE, "platform.input.hotkey_registrar", "core.events.timer_scheduler", "core.logger.engine.logger" }
-- The digits in order: which modifiers each one carries, as the registrar spells them.
local CHORDS = { "ctrl+alt+f17", "ctrl+shift+f17", "alt+shift+f17", "ctrl+alt+shift+f17", "ctrl+cmd+f17", "alt+cmd+f17",
	"ctrl+alt+cmd+f17", "shift+cmd+f17", "ctrl+shift+cmd+f17", "alt+shift+cmd+f17", "ctrl+alt+shift+cmd+f17" }
local FIRST = { "left_control", "left_option" }
local REGISTERING = "trace karabiner.relayed_actions Registering the keys that relay actions…"
local REGISTERED = "done karabiner.relayed_actions The keys that relay actions are registered."

--- Runs body(relay, host) with the actions, the hotkeys, the clock and the log in memory.
--- @param ids table The shared actions on offer.
--- @param body function
local function with_relay(ids, body)
	helpers.with_fresh_modules(MODULES, function()
		local host = { bound = {}, order = {}, ran = {}, now = 100, said = {}, asked = 0, stuck = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "trace", "done", "warn", "error" }) do
			logger[level] = function(tag, fmt, ...) host.said[#host.said + 1] = level .. " " .. tag .. " " .. fmt:format(...) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = { now = function() return host.now end }
		package.loaded["platform.input.hotkey_registrar"] = {
			bind = function(chord, run)
				if host.refuses == chord then return nil end
				host.bound[chord], host.order[#host.order + 1] = run, chord
				return { chord = chord }
			end,
			unbind = function(handle)
				if host.stuck[handle.chord] then return false end
				host.bound[handle.chord] = nil
				return true
			end,
		}
		local choices = {}
		for index, id in ipairs(ids) do choices[index] = { value = id } end
		local relay = require(MODULE)
		relay.provide(function()
			host.asked = host.asked + 1
			return { get_hotstring_action_choices = function() return choices end,
				execute_single = function(id) host.ran[#host.ran + 1] = id return "ran " .. id end }
		end)
		body(relay, host)
	end)
end

--- How many hotkeys are held.
local function held(host)
	local count = 0
	for _ in pairs(host.bound) do count = count + 1 end
	return count
end

helpers.describe("Relayed actions: what a number types (relayed-actions-numbers)", function()
	helpers.it("numbers the actions in the order of their ids, the most significant digit first", function()
		local ids = {}
		for index = 1, 134 do ids[index] = string.format("a%03d", 135 - index) end
		with_relay(ids, function(relay)
			local index = relay.complete({})
			local function digits(id)
				local out = {}
				for place, event in ipairs(index[id].karabiner_to) do out[place] = #event.modifiers .. event.modifiers[1] end
				return out
			end
			helpers.assert_eq(index.a001, { id = "a001", label = "a001", exact_modifiers = true, karabiner_to = {
				{ key_code = "f17", modifiers = FIRST, ["repeat"] = false }, { key_code = "f17", modifiers = FIRST, ["repeat"] = false },
				{ key_code = "f17", modifiers = FIRST, ["repeat"] = false } } })
			-- 11 numbers a digit: the twelfth action is 0-1-0, the 134th 1-1-1.
			helpers.assert_eq(index.a002.karabiner_to[3].modifiers, { "left_control", "left_shift" })
			helpers.assert_eq(digits("a011"), { "2left_control", "2left_control", "4left_control" })
			helpers.assert_eq(index.a012.karabiner_to[2].modifiers, { "left_control", "left_shift" })
			helpers.assert_eq(index.a012.karabiner_to[3].modifiers, FIRST)
			for place = 1, 3 do helpers.assert_eq(index.a134.karabiner_to[place].modifiers, { "left_control", "left_shift" }) end
		end)
	end)

	helpers.it("keeps the keys of an action the catalogue has, and asks for the others once", function()
		with_relay({ "copy", "play" }, function(relay, host)
			local copy = { id = "copy" }
			local index = relay.complete({ copy = copy, off = false })
			helpers.assert_true(index.copy == copy and index.off == false)
			helpers.assert_eq(host.asked, 0, "the shared actions are read only for one the catalogue lacks")
			helpers.assert_true(index.play == index.play and index.play ~= nil)
			helpers.assert_nil(index.nothing)
			helpers.assert_eq(host.asked, 1)
		end)
	end)

	helpers.it("has a number for 1331 actions, and refuses one more", function()
		local ids = {}
		for index = 1, 11 ^ 3 do ids[index] = string.format("a%04d", index) end
		with_relay(ids, function(relay)
			for _, event in ipairs(relay.complete({}).a1331.karabiner_to) do helpers.assert_eq(#event.modifiers, 4) end
		end)
		ids[#ids + 1] = "b"
		with_relay(ids, function(relay)
			local ok, err = pcall(function() return relay.complete({}).b end)
			helpers.assert_eq({ ok, err }, { false, "more relayed actions than numbers" })
		end)
	end)
end)

helpers.describe("Relayed actions: who needs them (relayed-actions-numbers)", function()
	helpers.it("needs the hotkeys for a shared action a keyboard names, in a key or a chord", function()
		with_relay({ "play" }, function(relay, host)
			local catalogue = { { id = "none" }, { id = "copy" } }
			local function wanted(keys, chords) return relay.wanted({ pad = { keys = keys, chords = chords or {} } }, catalogue) end
			helpers.assert_eq({ relay.wanted(nil, catalogue), relay.wanted({}, catalogue), wanted({}),
				wanted({ KeyA = { tap = "copy", hold = "none", timeout_ms = 200 } }, { { tap = "copy" } }) }, { false, false, false, false })
			helpers.assert_eq(host.asked, 0, "a keyboard with keys only never reads the shared actions")
			helpers.assert_eq({ wanted({ KeyA = { tap = "play" } }), wanted({ KeyA = { tap = "copy", tap_action_2 = "play" } }),
				wanted({}, { { tap = "copy" }, { tap = "play" } }), wanted({ KeyA = { tap = "nobody" } }) }, { true, true, true, false })
		end)
	end)
end)

helpers.describe("Relayed actions: reading a number (relayed-actions-numbers)", function()
	--- Presses the digits, one instant each, and answers what the last one did.
	local function press(host, digits, pace)
		local answer
		for _, digit in ipairs(digits) do
			answer = host.bound[CHORDS[digit + 1]]()
			host.now = host.now + (pace or 0)
		end
		return answer
	end
	local LIMIT = require("core.timing.engine.timings").sec("tap_hold", "relayed_action_digit_ms")

	helpers.it("runs the action of the number, each time", function()
		with_relay({ "a", "b", "c" }, function(relay, host)
			relay.sync(true)
			helpers.assert_eq(host.order, CHORDS)
			helpers.assert_eq({ press(host, { 0 }), press(host, { 0 }), press(host, { 1 }) }, { true, true, "ran b" })
			helpers.assert_eq({ press(host, { 0, 0, 2 }), press(host, { 0, 0, 0 }) }, { "ran c", "ran a" })
			helpers.assert_eq(host.ran, { "b", "c", "a" })
		end)
	end)

	helpers.it("says so, and runs nothing, for a number without an action", function()
		with_relay({ "a" }, function(relay, host)
			relay.sync(true)
			host.said = {}
			helpers.assert_eq(press(host, { 1, 2, 3 }), false)
			helpers.assert_eq({ host.ran, host.said }, { {},
				{ "warn karabiner.relayed_actions No action has the number 146: nothing runs." } })
			helpers.assert_eq(press(host, { 0, 0, 0 }), "ran a", "the next number starts afresh")
		end)
	end)

	helpers.it("starts a new number when a digit comes later than the limit, not at it", function()
		with_relay({ "a", "b" }, function(relay, host)
			relay.sync(true)
			host.now = 0
			helpers.assert_eq(press(host, { 0, 0, 1 }, LIMIT), "ran b")
			helpers.assert_eq(press(host, { 5 }, LIMIT * 1.01), true)
			helpers.assert_eq(press(host, { 0, 0, 1 }), "ran b")
		end)
	end)

	helpers.it("forgets the digits read before the hotkeys were registered again", function()
		with_relay({ "a", "b" }, function(relay, host)
			relay.sync(true)
			press(host, { 5, 5 })
			relay.sync(false)
			relay.sync(true)
			helpers.assert_eq(press(host, { 0, 0, 1 }), "ran b")
		end)
	end)
end)

helpers.describe("Relayed actions: holding the hotkeys (relayed-actions-numbers)", function()
	helpers.it("registers them once, and releases them once", function()
		with_relay({}, function(relay, host)
			helpers.assert_eq({ relay.stop(), relay.sync(false), relay.sync(true), relay.sync(true) }, { true, true, true, true })
			helpers.assert_eq({ held(host), #host.order, host.said }, { 11, 11, { REGISTERING, REGISTERED } })
			helpers.assert_eq({ relay.stop(), held(host), relay.stop() }, { true, 0, true })
			helpers.assert_eq({ relay.sync(true), held(host), #host.order }, { true, 11, 22 })
		end)
	end)

	helpers.it("leaves none behind when one is refused, and says which", function()
		with_relay({}, function(relay, host)
			host.refuses = CHORDS[4]
			helpers.assert_eq({ relay.sync(true), held(host), host.said }, { false, 0, { REGISTERING,
				"error karabiner.relayed_actions ctrl+alt+shift+f17 could not be bound: the actions relayed from Karabiner do not run." } })
			host.refuses = nil
			helpers.assert_eq({ relay.sync(true), held(host) }, { true, 11 })
		end)
	end)

	helpers.it("asks again for a hotkey that would not go, and registers none meanwhile", function()
		with_relay({}, function(relay, host)
			relay.sync(true)
			host.stuck[CHORDS[2]] = true
			helpers.assert_eq({ relay.sync(false), held(host), relay.sync(true), held(host), #host.order }, { false, 1, false, 1, 11 })
			host.stuck = {}
			helpers.assert_eq({ relay.sync(true), held(host), #host.order }, { true, 11, 22 })
		end)
	end)
end)
