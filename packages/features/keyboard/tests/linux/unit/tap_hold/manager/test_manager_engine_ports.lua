--- tests/unit/keyboard/tap_hold/manager/test_manager_engine_ports.lua

--- ==============================================================================
--- MODULE: What The Engines Ask The Tap-Hold Manager (Linux)
--- DESCRIPTION:
--- The engine asks for the text of a key, the modifiers held and the state of
--- CapsLock; the pair engine asks the keyboard hook for its waiting input. A
--- dry run hands them the pairs without the actions that carry data.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")

local CHORDS_OFF = "[mod_combos]\nenabled = false\n"
local RECEIVERS = { "capture_buffered_input", "buffered_input_current", "buffered_input_view" }
local NAMES = { "copy", "open_chatgpt", "script_reload", "caps_word", "enter" }

-- One pair per kind of action: { pair, action, what a dry run leaves of it }.
local PAIRS = { { "caps_lock_then_tab", "copy", "copy" }, { "tab_then_caps_lock", "open_chatgpt", "none" },
	{ "escape_then_tab", "enter", "enter" }, { "tab_then_escape", "caps_word", "caps_word" },
	{ "escape_then_caps_lock", "one_shot_shift", "one_shot_shift" }, { "caps_lock_then_escape", "script_reload", "script_reload" } }
local CHORDS = { { "caps_lock_then_tab", "open_chatgpt", "none" }, { "escape_then_tab", "copy", "copy" } }

local function pair_config(chords_on)
	local lines = { "[shortcuts.key_combination_taps]" }
	for _, pair in ipairs(PAIRS) do lines[#lines + 1] = pair[1] .. ' = "' .. pair[2] .. '"' end
	if not chords_on then lines[#lines + 1] = CHORDS_OFF end
	for _, chord in ipairs(chords_on and CHORDS or {}) do
		lines[#lines + 1] = "[mod_combos.config." .. chord[1] .. ']\ncombo = "' .. chord[2] .. '"'
	end
	return table.concat(lines, "\n") .. "\n"
end

local function question_cases()
	helpers.it("answers the engine from the hook, the layout and the AI switch", function()
		World.session({ config = CHORDS_OFF }, function(s, world)
			local ask = world.engine_options
			for option, port in pairs({ key_text = "key_text", held_modifiers = "held_modifiers",
				held_text_modifier_codes = "held_text_modifier_codes",
				held_shortcut_modifier_codes = "held_shortcut_modifier_codes" }) do
				local restore = World.replace(s.hook, port, function(code) return { port, code } end)
				local answer = ask[option](option == "key_text" and 30 or nil)
				restore()
				helpers.assert_eq(answer, { port, option == "key_text" and 30 or nil })
			end
			helpers.assert_eq(ask.plan_text("A"), { { keycode = 30, level = 2, mods = { "shift" } } })
			for _, locked in ipairs({ true, false }) do
				World.with_modules({ ["layouts.adapters.xkb_capture"] = { caps_locked = function() return locked end } }, function()
					helpers.assert_eq(ask.caps_locked(), locked)
				end)
			end
			helpers.assert_eq({ ask.tap_blocked("copy"), ask.tap_blocked("llm_fix") }, { false, true })
		end)
	end)

	helpers.it("gives the pair engine the native hook's waiting input, whole or not at all", function()
		World.session({ config = pair_config(false), action_names = NAMES }, function(s, world)
			local expected = {}
			for _, name in ipairs(RECEIVERS) do expected[name] = rawget(s.hook, name) end
			helpers.assert_eq(world.pair.receivers, expected)
			for _, name in ipairs(RECEIVERS) do
				local restore = World.replace(s.hook, name, nil)
				assert(s.manager.reload())
				restore()
				helpers.assert_nil(world.pair.receivers, name)
			end
			local native = package.loaded["platform.input.keyboard_hook"]
			local other = {}
			for name, port in pairs(native) do other[name] = port end
			World.with_modules({ ["platform.input.keyboard_hook"] = native }, function()
				world.pair = nil
				assert(World.restart(s, { keyboard_hook = other }))
				helpers.assert_nil(assert(world.pair, "the pairs are joined").receivers, "another hook")
				world.pair, package.loaded["platform.input.keyboard_hook"] = nil, nil
				assert(World.restart(s, {}))
				helpers.assert_nil(assert(world.pair, "the pairs are joined").receivers, "no native hook loaded")
				package.loaded["platform.input.keyboard_hook"] = native
				assert(World.restart(s, {}))
				helpers.assert_eq(world.pair.receivers, expected)
			end)
		end)
	end)
end

local function joining_cases()
	helpers.it("lets a pair arm the one-shot Shift only through the native hook", function()
		World.session({}, function(s, world)
			local function assignable()
				local answers = {}
				for index, action in ipairs({ "one_shot_shift", "copy", "enter", "not_here", "none" }) do
					answers[index] = world.source_options.actions.is_assignable(action)
				end
				return answers
			end
			helpers.assert_eq(assignable(), { true, true, true, false, false })
			local other = {}
			for name, port in pairs(s.hook) do other[name] = port end
			assert(World.restart(s, { keyboard_hook = other }))
			helpers.assert_eq(assignable(), { false, true, true, false, false })
		end)
	end)

	helpers.it("joins no pair engine to one without pairs or typing keys on a hold", function()
		World.session({ config = CHORDS_OFF }, function(s, world)
			helpers.assert_eq({ world.pair, s.engine.has_combinations }, { nil, nil })
		end)
		World.session({ config = CHORDS_OFF, tap_hold_text = "[tap_hold]\nenabled = true\ninherit_defaults = false\n"
			.. '[tap_hold.keys.space]\nhold_modifier = "shift"\n' }, function(s, world)
			helpers.assert_eq({ world.pair ~= nil, s.engine.has_combinations ~= nil }, { true, true })
		end)
		World.session({ config = CHORDS_OFF, before_manager = function(_, world)
			world.install = function() return true end
			world.engine = function(new, options)
				local engine = new(options)
				engine.by_code = nil
				return engine
			end
		end }, function(_, world)
			helpers.assert_nil(world.pair, "an engine that lists no key")
		end)
	end)
end

local function dry_cases()
	helpers.it("hands a dry run the pairs without the actions that carry data", function()
		for _, chords_on in ipairs({ true, false }) do
			World.session({ config = pair_config(chords_on), public_chords = true, action_names = NAMES }, function(s, world)
				helpers.assert_nil(world.pair.projection, "an ordinary run")
				assert(World.restart(s, { action_names = function() return NAMES end, dry_run = true }))
				local options, projection = world.pair.options, world.pair.projection
				for _, pair in ipairs(PAIRS) do
					helpers.assert_eq({ options.taps[pair[1]], projection.taps[pair[1]] }, { pair[2], pair[3] }, pair[1])
				end
				helpers.assert_eq(projection.taps.tab_then_space, "none")
				if not chords_on then helpers.assert_nil(projection.chords) return end
				for _, chord in ipairs(CHORDS) do
					helpers.assert_eq({ options.chords[chord[1]], projection.chords[chord[1]] }, { chord[2], chord[3] }, chord[1])
				end
			end)
		end
	end)

	helpers.it("leaves a dry run every key's own hold and a tap set to nothing", function()
		local text = "[tap_hold]\nenabled = true\ninherit_defaults = false\n"
			.. '[tap_hold.keys.caps_lock]\ntap_action = "open_chatgpt"\nhold_modifier = "ctrl"\n'
			.. '[tap_hold.keys.tab]\ntap_action = "none"\n[tap_hold.keys.left_alt]\nhold_layer = "nav"\n'
		World.session({ config = CHORDS_OFF, tap_hold_text = text, action_names = NAMES }, function(s, world)
			local ordinary = world.engine_options.keys
			helpers.assert_true(rawequal(ordinary, s.manager.keys()))
			assert(World.restart(s, { action_names = function() return NAMES end, dry_run = true }))
			local dry = world.engine_options.keys
			helpers.assert_eq({ ordinary.caps_lock.tap_action, dry.caps_lock.tap_action, dry.caps_lock.hold_modifier },
				{ "open_chatgpt", "", "ctrl" })
			helpers.assert_eq({ dry.tab.tap_action, dry.left_alt }, { "none", ordinary.left_alt })
		end)
	end)
end

helpers.describe("tap-hold manager: what the engines ask it (manager-engine-ports)", question_cases)
helpers.describe("tap-hold manager: when it joins the pairs (manager-engine-ports)", joining_cases)
helpers.describe("tap-hold manager: what a dry run hands them (manager-engine-ports)", dry_cases)
