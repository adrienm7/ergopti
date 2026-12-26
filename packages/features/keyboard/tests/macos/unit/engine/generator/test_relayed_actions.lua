--- tests/unit/keyboard/engine/generator/test_relayed_actions.lua

--- ==============================================================================
--- MODULE: Relayed Actions Test (macOS)
--- DESCRIPTION:
--- A key of a keyboard set apart runs an action Karabiner has no keys for: the
--- generated rules are played through the pinned Karabiner model, the F17 presses
--- they type are handed to the hotkeys the module registers, and the action that
--- comes out is the one the file names.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.tap_hold_file_fixture")
local Player = require("tests.support.keyboard.engine.keyboards_player")

local PAD = { is_keyboard = true, vendor_id = 0x046d, product_id = 0xc31c }
local MODULE = "keyboard.engine.runtime.relayed_actions"
local MODULES = { MODULE, "platform.input.hotkey_registrar", "core.events.timer_scheduler",
	"core.logger.engine.logger" }
local CATALOGUE = { { id = "none", label = "none", karabiner_to = {} },
	{ id = "copy", label = "copy", karabiner_to = { { key_code = "c", modifiers = { "left_command" } } } } }
-- The order Hammerspoon writes a chord's modifiers in, by Karabiner's name.
local WRITTEN = { { "left_control", "ctrl" }, { "left_option", "alt" }, { "left_shift", "shift" }, { "left_command", "cmd" } }

--- Runs body(relay, host) with the actions, the hotkeys and the clock in memory.
local function with_relay(ids, body)
	helpers.with_stub_scope(MODULES, function()
		local host = { hotkeys = {}, ran = {}, now = 100, held = 0 }
		local choices = {}
		for index, id in ipairs(ids) do choices[index] = { value = id, label = id } end
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.events.timer_scheduler"] = { now = function() return host.now end }
		package.loaded["platform.input.hotkey_registrar"] = {
			bind = function(chord, run)
				if host.refuse == host.held + 1 then return nil end
				host.hotkeys[chord], host.held = run, host.held + 1
				return chord
			end,
			unbind = function(chord) host.hotkeys[chord], host.held = nil, host.held - 1 return true end,
		}
		package.loaded[MODULE] = nil
		local actions = { get_hotstring_action_choices = function() return choices end,
			execute_single = function(id) host.ran[#host.ran + 1] = id return true end }
		require(MODULE).provide(function() return actions end)
		body(require(MODULE), host)
	end)
end

--- Presses what Karabiner types, as the hotkeys see it.
local function press(host, events)
	for _, event in ipairs(events) do
		local flags = {}
		for _, flag in ipairs(event.modifiers or {}) do flags[flag] = true end
		local chord = {}
		for _, names in ipairs(WRITTEN) do if flags[names[1]] then chord[#chord + 1] = names[2] end end
		chord[#chord + 1] = event.key_code
		host.hotkeys[table.concat(chord, "+")]()
	end
end

helpers.describe("an action relayed from Karabiner (relayed-actions)", function()
	helpers.it("each of a thousand actions comes out as itself", function()
		local ids = {}
		for index = 1, 1000 do ids[index] = string.format("action_%04d", index) end
		with_relay(ids, function(relay, host)
			helpers.assert_eq(relay.sync(true), true)
			local index = relay.complete({})
			for _, id in ipairs(ids) do press(host, index[id].karabiner_to) end
			helpers.assert_eq(host.ran, ids)
		end)
	end)

	helpers.it("carries two modifiers at least, so it is none of the window signals", function()
		with_relay({ "track_play", "vol_up" }, function(relay)
			local index = relay.complete({})
			for _, id in ipairs({ "track_play", "vol_up" }) do
				local action = index[id]
				helpers.assert_eq(#action.karabiner_to, 3)
				for _, event in ipairs(action.karabiner_to) do
					helpers.assert_true(event.key_code == "f17" and #event.modifiers >= 2)
					helpers.assert_eq(event["repeat"], false, "a key kept down types its number once")
				end
			end
		end)
	end)

	helpers.it("a number cut short never lends its digits to the next one", function()
		with_relay({ "track_play", "vol_up" }, function(relay, host)
			relay.sync(true)
			local events = relay.complete({}).vol_up.karabiner_to
			press(host, { events[1], events[2] })
			host.now = host.now + 5
			press(host, events)
			helpers.assert_eq(host.ran, { "vol_up" })
		end)
	end)

	helpers.it("holds its hotkeys only while a keyboard needs them, all or none", function()
		with_relay({ "copy", "track_play" }, function(relay, host)
			local function pad(tap) return { pad = { keys = { KeyA = { tap = tap, hold = "none" } }, chords = {} } } end
			helpers.assert_eq(relay.wanted(nil, CATALOGUE), false)
			helpers.assert_eq(relay.wanted(pad("copy"), CATALOGUE), false, "Karabiner has keys for a copy")
			helpers.assert_eq(relay.wanted(pad("track_play"), CATALOGUE), true)
			helpers.assert_eq(relay.wanted({ pad = { keys = {}, chords = { { tap = "track_play" } } } }, CATALOGUE), true)
			relay.sync(true)
			helpers.assert_eq(host.held, 11)
			relay.sync(true)
			helpers.assert_eq(host.held, 11)
			relay.sync(false)
			helpers.assert_eq(host.held, 0)
			host.refuse = 6
			helpers.assert_eq(relay.sync(true), false)
			helpers.assert_eq(host.held, 0, "a refused hotkey leaves none behind")
		end)
	end)
end)

helpers.describe("a relayed action on a key set apart (keyboards-apart-relayed)", function()
	--- What a press runs, from the file to the action.
	local function run_of(text, events)
		local ran
		with_relay({ "copy", "track_play", "vol_up" }, function(relay, host)
			relay.sync(true)
			local rules
			Fixture.with_folder(function(f)
				Fixture.write(f.path, "[tap_hold]\ninherit_defaults = false\n" .. text)
				local state = f.load()
				state.tap_holds_enabled, state.lone_modifier_tap_max_ms, state.mod_combos_config = true, 0, {}
				local built, err = Player.Generator.build_karabiner_json(state, CATALOGUE, f.keys, {}, {},
					helpers.driver_root() .. "keyboard/data/", Player.TOKEN)
				helpers.assert_nil(err)
				rules = built.profiles[1].complex_modifications.rules
			end)
			local engine = Player.engine(rules)
			Player.play(engine, events)
			local typed = {}
			for _, event in ipairs(engine:emissions()) do
				if event.key_code == "f17" and event.phase ~= "release" then
					local flags = {}
					for flag in pairs(event.flags) do flags[#flags + 1] = flag end
					typed[#typed + 1] = { key_code = "f17", modifiers = flags }
				end
			end
			press(host, typed)
			ran = host.ran
		end)
		return ran
	end
	local function own(code, fields) return "[keyboards.046d_c31c.keys." .. code .. "]\n" .. fields .. "\n" end
	local function tap(code) return { { 0, "down", code, PAD }, { 60, "up", code, PAD } } end
	local function under(modifier, code)
		return { { 0, "down", modifier, PAD }, { 40, "down", code, PAD }, { 80, "up", code, PAD }, { 120, "up", modifier, PAD } }
	end

	helpers.it("a letter, a tap-hold key and a chord run it", function()
		helpers.assert_eq(run_of(own("KeyA", 'tap_action = "track_play"'), tap("a")), { "track_play" })
		helpers.assert_eq(run_of(own("CapsLock", 'tap_action = "vol_up"\nhold_modifier = "ctrl"'), tap("caps_lock")), { "vol_up" })
		helpers.assert_eq(run_of('[keyboards.046d_c31c.chords]\nctrl_shift_KeyA = "track_play"\n', {
			{ 0, "down", "left_control", PAD }, { 10, "down", "left_shift", PAD }, { 40, "down", "a", PAD }, { 80, "up", "a", PAD },
			{ 90, "up", "left_shift", PAD }, { 100, "up", "left_control", PAD } }), { "track_play" })
	end)

	helpers.it("a tap-hold key runs it whatever modifier is held", function()
		for _, modifier in ipairs({ "left_shift", "right_command", "left_control" }) do
			helpers.assert_eq(run_of(own("CapsLock", 'tap_action = "vol_up"'), under(modifier, "caps_lock")), { "vol_up" })
			helpers.assert_eq(run_of(own("CapsLock", 'tap_action = "vol_up"\nhold_modifier = "ctrl"'), under(modifier, "caps_lock")), { "vol_up" })
		end
	end)

	helpers.it("the second tap of a dance runs it", function()
		helpers.assert_eq(run_of(own("KeyA", 'tap_action = "copy"\ntap_action_2 = "track_play"'), { { 0, "down", "a", PAD },
			{ 40, "up", "a", PAD }, { 90, "down", "a", PAD }, { 130, "up", "a", PAD } }), { "track_play" })
	end)

	helpers.it("nothing is relayed for an action Karabiner has keys for", function()
		helpers.assert_eq(run_of(own("KeyA", 'tap_action = "copy"'), tap("a")), {})
	end)
end)

helpers.describe("the actions this driver relays (relayed-actions-shipped)", function()
	helpers.it("are the shared ones, playback and screenshots included, each with a number", function()
		require("tests.support.gestures.actions_fixture").with_fixture(function(fresh_actions)
			local ids, count = {}, 0
			for _, choice in ipairs(fresh_actions().get_hotstring_action_choices()) do ids[choice.value], count = true, count + 1 end
			for _, id in ipairs({ "track_play", "vol_up", "screenshot_region_clipboard", "close_window" }) do
				helpers.assert_true(ids[id], id .. " is not on offer")
			end
			helpers.assert_true(count > 150 and count <= 11 ^ 3, count .. " actions")
		end)
	end)

	helpers.it("stand with every action of the other systems, none lost for want of a place", function()
		require("tests.support.gestures.actions_fixture").with_fixture(function(fresh_actions)
			local items = {}
			for _, name in ipairs(fresh_actions().get_sg_names()) do
				items[#items + 1] = { type = name:sub(1, 1) == "#" and "heading" or "action", id = name }
			end
			local listed = {}
			for _, item in ipairs(require("shortcuts.engine.actions.every_action").complete(items, "hs", function(key) return key end)) do
				if item.disabled then listed[item.id] = item.hint end
			end
			local refused = require("shortcuts.engine.actions.refused_actions").hs
			helpers.assert_true(#refused > 20)
			for _, action in ipairs(refused) do helpers.assert_eq(listed[action.id], action.reason_key, action.id) end
		end)
	end)
end)
