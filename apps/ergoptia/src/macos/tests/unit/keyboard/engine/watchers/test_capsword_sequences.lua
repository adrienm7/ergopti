--- tests/unit/keyboard/engine/watchers/test_capsword_sequences.lua

--- ==============================================================================
--- MODULE: CapsWord Under Key Sequences and Tap Dances (macOS)
--- DESCRIPTION:
--- A sequence swallows its keys and its action's keys are the driver's own, so the
--- watcher saw neither: a sequence that pastes left CapsWord on. Its first chord
--- could reach the watcher before the tap that swallows it, so one that deletes
--- ended it. A tap-dance slot is judged by what its Karabiner rule posts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.capsword_watcher_harness")
local RealRules = require("tests.support.generator_real_rules")

local REPORTS, SEQUENCES = "keyboard.engine.capsword_reports", "shortcuts.engine.sequences"
local CMD_K = { code = 40, flags = { cmd = true } }

--- A running CapsWord, and the reports its other owners make to it.
--- @param overrides table|nil See Harness.fresh.
--- @param awaits boolean|nil Whether the sequences decide the keys.
local function running(overrides, awaits)
	local settings = { shipped = true, caps_word_idle_timeout_seconds = 0 }
	for key, value in pairs(overrides or {}) do settings[key] = value end
	local h = Harness.fresh(settings)
	package.loaded[SEQUENCES] = { decides = function() return awaits == true end }
	package.loaded[REPORTS] = nil
	Harness.activate(h)
	return h, require(REPORTS)
end

helpers.describe("CapsWord hears what a key sequence does (capsword-sequences)", function()
	helpers.it("ends on its action, at once, and keeps on one that deletes or continues", function()
		for action, ends in pairs({ paste = true, select_line = true, escape = true, ctrl_backspace = false,
			opt_backspace = false, delete = false, capsword = false, one_shot_shift = false }) do
			local h, Reports = running()
			Reports.action(action)
			helpers.assert_eq(h.active, not ends, action)
			if ends then helpers.assert_eq(h.capslock[#h.capslock], false, action .. ": Caps Lock goes off at once") end
		end
		local h, Reports = running({ caps_word_keys_tap_action = false })
		Reports.action("paste")
		helpers.assert_eq(h.active, true, "its box unchecked keeps CapsWord")
		h, Reports = running({ caps_word_keys_deletion = true })
		Reports.action("ctrl_backspace")
		helpers.assert_eq(h.active, false, "the deletion box ends it")
		package.loaded[SEQUENCES] = nil
	end)

	helpers.it("leaves a key the sequences decide to them, and judges the one they let through", function()
		local h = running(nil, true)
		Harness.key(h, "k", CMD_K)
		helpers.assert_eq(h.active, true, "a step a sequence may swallow ends nothing yet")
		local event = { getFlags = function() return CMD_K.flags end, getKeyCode = function() return CMD_K.code end,
			getCharacters = function() return "k" end, getProperty = function() return 0 end }
		require(REPORTS).key(event)
		helpers.assert_eq(h.active, false, "let through, it is a shortcut")
		h = running(nil, false)
		Harness.key(h, "k", CMD_K)
		helpers.assert_eq(h.active, false, "a chord no sequence waits for is judged as before")
		package.loaded[SEQUENCES] = nil
	end)

	helpers.it("a chord replayed for a sequence that did not end is the shortcut it was", function()
		local h, Reports = running()
		Reports.chord({ "cmd" })
		helpers.assert_eq(h.active, false)
		h, Reports = running({ caps_word_keys_shortcut = false })
		Reports.chord({ "cmd" })
		helpers.assert_eq(h.active, true, "its box unchecked keeps CapsWord")
		package.loaded[SEQUENCES] = nil
	end)

	helpers.it("a finger that lands ends it while a sequence waits", function()
		local h = running(nil, true)
		h.clock = h.clock + 1
		h.touch({ { pathIndex = 1 } })
		helpers.assert_eq(h.active, false)
		package.loaded[SEQUENCES] = nil
	end)
end)

helpers.describe("The keymap tap asks the sequences first (capsword-sequences)", function()
	helpers.it("hands them the event itself, and swallows the key they take", function()
		require("tests.support.hotstrings.keymap_typing_world").with({}, function(world)
			local previous, seen, takes = package.loaded[SEQUENCES], {}, true
			package.loaded[SEQUENCES] = { on_event = function(event, keycode)
				seen[#seen + 1] = event:getCharacters() .. keycode
				return takes
			end }
			local ok, err = pcall(function()
				helpers.assert_eq(world.press("k", 40), true, "a step is swallowed")
				takes = false
				world.press("j", 38)
				helpers.assert_eq(seen, { "k40", "j38" }, "each key once")
			end)
			package.loaded[SEQUENCES] = previous
			helpers.assert_true(ok, tostring(err))
		end)
	end)
end)

helpers.describe("CapsWord hears a tap-dance slot (capsword-tap-dance)", function()
	helpers.it("the second tap posts its command behind the marker the watcher reads, and a deletion as one", function()
		local double = require("keyboard.engine.runtime.defaults").tap_dance_fields.taps[2]
		local function count(set)
			local total = 0
			for _ in pairs(set) do total = total + 1 end
			return total
		end
		local signal = #require("layouts.engine.layers.control_signals").modifiers_for("tap_hold_command")
		for action, flag in pairs({ copy = "command", opt_backspace = "option" }) do
			local engine = RealRules.engine({}, { caps_lock = { tap = "none", hold = "none", [double] = action } })
			for _ = 1, 2 do
				engine:down("caps_lock")
				engine:advance(60)
				engine:up("caps_lock", true)
				engine:advance(60)
			end
			engine:advance(2000)
			local marked, posted = false, {}
			for _, emission in ipairs(engine:emissions()) do
				if emission.key_code and emission.phase ~= "up" then
					if marked then posted[#posted + 1] = emission end
					marked = emission.key_code == "f20" and count(emission.flags) == signal
				end
			end
			helpers.assert_eq(#posted, 1, action .. ": one key behind one marker")
			local chord = next(posted[1].flags)
			helpers.assert_true(chord ~= nil and chord:find(flag, 1, true) ~= nil, action .. " posts its chord: " .. tostring(chord))
			if action == "opt_backspace" then helpers.assert_eq(posted[1].key_code, "delete_or_backspace") end
		end
	end)
end)
