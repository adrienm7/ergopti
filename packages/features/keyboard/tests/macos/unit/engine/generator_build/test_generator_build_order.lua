--- tests/unit/keyboard/engine/generator_build/test_generator_build_order.lua

--- ==============================================================================
--- MODULE: Keys of One Keyboard, Several Taps and the Home Row in the Order
--- DESCRIPTION:
--- Karabiner runs the first rule that matches, so the place of a rule is part of
--- what it does: these state the whole order when one keyboard has its own keys,
--- a key counts its taps, or the home row holds modifiers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields
local SECOND = FIELDS.taps[2]

local KEYS = { World.key("caps_lock", "Caps"), World.key("tab", "Tab key"), World.key("right_command", "Right Option") }

--- The three keys above, Tab and Caps Lock being a pair, with some of them apart
--- on the keyboard the pad.
--- @param general table Key id -> binding everywhere.
--- @param apart table|nil Key id -> binding on the pad.
--- @param fields table|nil Further state fields.
--- @param chords table|nil The pad's own chords.
--- @return table options
local function options(general, apart, fields, chords)
	local state = World.state({ tap_hold_config = general, mod_combos_config = { Pair = { tap = "escape", combo = "tab" } },
		keyboards_apart = apart and { ["046d_c31c"] = { keys = apart, definitions = {}, chords = chords or {} } } })
	for field, value in pairs(fields or {}) do state[field] = value end
	return { keys = KEYS, pairs = { World.pair("Pair", "tab", "caps_lock") }, state = state }
end

--- The descriptions of the rules, in order.
--- @param asked table
--- @return table names
local function order(asked)
	local names = {}
	World.with(function(world)
		local built = world.build(asked)
		assert(built.rules, tostring(built.err))
		for index, line in ipairs(World.lines(built.rules)) do names[index] = line:gsub("\n.*", "") end
	end)
	return names
end

--- The tap delays and waits the last build reports.
--- @param asked table
--- @return table timeouts
--- @return table waits
local function reported(asked)
	local timeouts, waits
	World.with(function(world)
		world.build(asked)
		timeouts, waits = world.Generator.last_tap_timeouts(), world.Generator.last_tap_waits()
	end)
	return timeouts, waits
end

local GENERAL = { tab = { tap = "escape", hold = "cmd" }, caps_lock = { tap = "tab", hold = "layer" } }

helpers.describe("the keys of one keyboard", function()
	helpers.it("come before everyone's, and their pair before the general one", function()
		World.expect(World.built(options(GENERAL, { tab = { tap = "copy", hold = "shift" } })), {
			"Pair: Tab [chord] [046d_c31c]",
			'  tab+caps_lock [any?] strict after: @tab=0 if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} -> @tab=1, tab | together=100',
			"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based] [046d_c31c]",
			'  caps_lock [left_shift! any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} & @tab=1 -> escape',
			'  caps_lock [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} & @tab=1 -> escape',
			"Pair: Tab [chord]",
			"  tab+caps_lock [any?] strict after: @tab=0 -> @tab=1, tab | together=100",
			"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based]",
			"  caps_lock [left_command! any?] if @tab=1 -> escape",
			"  caps_lock [any?] if @tab=1 -> escape",
			"Tab key: Copy (tap) / Shift (hold) [046d_c31c]",
			'  tab [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} -> @tab_tap_min=0, @tab=1, log(tab), left_shift | alone: left_command+c if @tab_tap_min=1 | up: @tab=0, log(U:tab) | later: @tab_tap_min=1 | delay=50 | tap=200',
			"Caps: Tab (tap) / Layer (hold)",
			"  caps_lock [any?] if not layer_active=1 -> @caps_lock_tap_min=0, @caps_lock=1, log(caps_lock), layer_active=1 | alone: tab if @caps_lock_tap_min=1 | up: @caps_lock=0, log(U:caps_lock), layer_active=0 | later: @caps_lock_tap_min=1 | delay=50 | tap=200",
			"Tab key: Escape (tap) / Cmd (hold)",
			'  tab [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_unless"} -> @tab_tap_min=0, @tab=1, log(tab), left_command | alone: escape if @tab_tap_min=1 | up: @tab=0, log(U:tab) | later: @tab_tap_min=1 | delay=50 | tap=200',
			"Right Option: passthrough (variable tracked)",
			"  right_command [any?] -> @right_command=1, right_command | up: @right_command=0",
		})
	end)

	helpers.it("follow the Tap-Holds switch, their pairs the combinations'", function()
		local apart = { tab = { tap = "copy", hold = "shift" } }
		World.expect(order(options(GENERAL, apart, { tap_holds_enabled = false })), {
			"Pair: Tab [chord]",
			"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based]",
			"CapsWord",
			"Remaps",
			"Tab key: passthrough (variable tracked)",
			"Right Option: passthrough (variable tracked)",
		})
		World.expect(order(options(GENERAL, apart, { key_combinations_enabled = false })), {
			"CapsWord",
			"Remaps",
			"Tab key: Copy (tap) / Shift (hold) [046d_c31c]",
			"Caps: Tab (tap) / Layer (hold)",
			"Tab key: Escape (tap) / Cmd (hold)",
			"Right Option: passthrough (variable tracked)",
		})
	end)

	helpers.it("stand down in a game like everyone's", function()
		local lines = World.rules_named(options(GENERAL, { tab = { tap = "copy", hold = "shift" } },
			{ game_apps = { "com.a" } }), "Tab key: Copy")
		helpers.assert_contains(lines[1], "frontmost_application_unless")
	end)

	helpers.it("keep their symmetric chord in both orders", function()
		local asked = options(GENERAL, { tab = { tap = "copy", hold = "shift" } }, { combo_symmetric = true })
		World.expect(World.rules_named(asked, "Pair: "), {
			"Pair: Tab [chord] [046d_c31c]",
			'  tab+caps_lock [any?] strict after: @tab=0 if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} -> @tab=1, tab | together=100',
			'  tab+caps_lock [any?] strict_inverse after: @caps_lock=0, layer_active=0 if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} -> @caps_lock=1, layer_active=1, tab | together=100',
			"Pair: Tab [chord]",
			"  tab+caps_lock [any?] strict after: @tab=0 -> @tab=1, tab | together=100",
			"  tab+caps_lock [any?] strict_inverse after: @caps_lock=0, layer_active=0 -> @caps_lock=1, layer_active=1, tab | together=100",
		})
	end)
end)

helpers.describe("the chords of one keyboard", function()
	helpers.it("put a chord that ends with a tap-hold key before all", function()
		local function chord(name, key_id)
			return { name = name, key_id = key_id, tap = "escape", mods = { ctrl = true }, from = { key_code = "tab" } }
		end
		World.expect(order(options(GENERAL, {}, nil, { chord("Ctrl+Tab", "tab"), chord("Ctrl+Other") })), {
			"Ctrl+Tab: Escape [046d_c31c]",
			"Pair: Tab [chord]",
			"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based]",
			"CapsWord",
			"Remaps",
			"Ctrl+Other: Escape [046d_c31c]",
			"Caps: Tab (tap) / Layer (hold)",
			"Tab key: Escape (tap) / Cmd (hold)",
			"Right Option: passthrough (variable tracked)",
		})
	end)

	helpers.it("say so when a chord of theirs names an action that is gone", function()
		World.with(function(world)
			require("keyboard.engine.runtime.relayed_actions").provide(function()
				return { get_hotstring_action_choices = function() return {} end }
			end)
			world.build(options({}, {}, nil, { { name = "Ctrl+Tab", tap = "gone", mods = {}, from = { key_code = "tab" } } }))
			helpers.assert_contains(table.concat(world.logs, "\n"),
				"Unknown chord action 'gone' for key 'Ctrl+Tab' — falling back to none.")
		end)
	end)
end)

helpers.describe("the delays of keys on several keyboards", function()
	helpers.it("report the longest delay either keyboard gives a key", function()
		for _, case in ipairs({ { nil, 350, 350 }, { 400, 350, 400 }, { 400, nil, 400 } }) do
			local timeouts, waits = reported(options({ tab = { tap = "escape", hold = "layer", timeout_ms = case[1] } },
				{ tab = { tap = "copy", hold = "layer", timeout_ms = case[2] } }))
			helpers.assert_true(helpers.deep_equal(timeouts, { tab = case[3], caps_lock = 200, right_command = 200 }))
			helpers.assert_eq(next(waits), nil)
		end
	end)

	helpers.it("report the longest wait of the keyboards that count the key's taps", function()
		local function dance(ms) return { tap = "escape", hold = "layer", timeout_ms = ms, [SECOND] = "tab" } end
		local plain = { tap = "escape", hold = "layer" }
		local _, general = reported(options({ caps_lock = dance(300) }))
		local _, longer = reported(options({ caps_lock = dance(500) }))
		helpers.assert_true(general.caps_lock < longer.caps_lock)
		for _, case in ipairs({ { dance(300), dance(500), longer }, { dance(500), dance(300), longer },
			{ dance(300), plain, general }, { plain, dance(300), general } }) do
			local _, waits = reported(options({ caps_lock = case[1] }, { caps_lock = case[2] }))
			helpers.assert_true(helpers.deep_equal(waits, case[3]), helpers.inspect(waits))
		end
	end)

	helpers.it("leave a keyboard's own key out of the general delays", function()
		local asked = options({}, { pad_1 = { tap = "escape" } })
		asked.state.keyboards_apart["046d_c31c"].definitions = { World.key("pad_1", "Pad 1") }
		helpers.assert_nil(reported(asked).pad_1)
	end)

	helpers.it("run a shortcut once a press on a key of their own", function()
		local asked = options({}, { pad_1 = { tap = "copy" } })
		local pad = World.key("pad_1", "Pad 1")
		pad.typing = true
		asked.state.keyboards_apart["046d_c31c"].definitions = { pad }
		World.expect(World.rules_named(asked, "Pad 1"), {
			"Pad 1: Copy (tap) / Nothing (hold) [046d_c31c]",
			'  pad_1 [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} -> @pad_1=1, log(pad_1), left_command+c {repeat=false} | up: @pad_1=0, log(U:pad_1)',
		})
	end)
end)

helpers.describe("a key with several taps", function()
	helpers.it("comes before the other keys, on one keyboard and on all", function()
		local general = { caps_lock = { tap = "escape", hold = "cmd" }, tab = { tap = "escape", hold = "cmd", [SECOND] = "copy" } }
		World.expect(order(options(general)), {
			"Pair: Tab [chord]",
			"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based]",
			"CapsWord",
			"Remaps",
			"Tab key: Escape (tap) / Cmd (hold) ×2",
			"Caps: Escape (tap) / Cmd (hold)",
			"Right Option: passthrough (variable tracked)",
		})
		World.expect(order(options(GENERAL, { tab = general.tab })), {
			"Pair: Tab [chord]",
			"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based]",
			"CapsWord",
			"Remaps",
			"Tab key: Escape (tap) / Cmd (hold) ×2 [046d_c31c]",
			"Caps: Tab (tap) / Layer (hold)",
			"Tab key: Escape (tap) / Cmd (hold)",
			"Right Option: passthrough (variable tracked)",
		})
	end)
end)

helpers.describe("a key counting its taps on one keyboard", function()
	helpers.it("comes before that keyboard's other keys, its count apart from everyone's", function()
		local dance = { tap = "escape", hold = "layer", [SECOND] = "tab" }
		local asked = options({ tab = dance }, { caps_lock = { tap = "tab", hold = "cmd" }, tab = dance })
		World.expect(order(asked), {
			"Pair: Tab [chord]",
			"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based]",
			"CapsWord",
			"Remaps",
			"Tab key: Escape (tap) / Layer (hold) ×2 [046d_c31c]",
			"Tab key: Escape (tap) / Layer (hold) ×2",
			"Caps: Tab (tap) / Cmd (hold) [046d_c31c]",
			"Caps: passthrough (variable tracked)",
			"Right Option: passthrough (variable tracked)",
		})
		World.expect(World.rules_named(asked, "Tab key"), {
			"Tab key: Escape (tap) / Layer (hold) ×2 [046d_c31c]",
			'  tab [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} & @tab_k1_dance=1 & {expression="system.now.milliseconds <= ergopti_ke_held_tab_k1_dance_gap_end_0123456789abcdef0123456789abcdef",type="expression_if"} -> @tab_k1_dance=0, @tab_k1_dance_pending=0, @tab=1, log(tab), tab | up: @tab=0, log(U:tab)',
			'  tab [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"} & not layer_active=1 -> @tab_k1_dance=1, @tab_k1_dance_pending=1, @tab=1, log(tab), @tab_rollover_hold=0 | up: @tab=0, log(U:tab), layer_active=0 if @tab_rollover_hold=1, @tab_rollover_hold=0, @tab_k1_dance_gap_end=nil {expression="system.now.milliseconds + 200"} if @tab_k1_dance=1 & not @tab_k1_dance_pending=0, @tab_k1_dance=0 if @tab_k1_dance=1 & @tab_k1_dance_pending=0 | later: escape if @tab_k1_dance=1 & @tab_k1_dance_pending=1, @tab_k1_dance=0 if @tab_k1_dance=1, @tab_k1_dance_pending=0 if @tab_k1_dance=1 | interrupted: escape if @tab_k1_dance=1 & @tab_k1_dance_pending=1, @tab_k1_dance=0 if @tab_k1_dance=1, @tab_k1_dance_pending=0 if @tab_k1_dance=1 | held: @tab_k1_dance=0, @tab_k1_dance_pending=0, @tab_rollover_hold=1, layer_active=1 | delay=400 | hold=200',
			"Tab key: Escape (tap) / Layer (hold) ×2",
			'  tab [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_unless"} & @tab_dance=1 & {expression="system.now.milliseconds <= ergopti_ke_held_tab_dance_gap_end_0123456789abcdef0123456789abcdef",type="expression_if"} -> @tab_dance=0, @tab_dance_pending=0, @tab=1, log(tab), tab | up: @tab=0, log(U:tab)',
			'  tab [any?] if {identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_unless"} & not layer_active=1 -> @tab_dance=1, @tab_dance_pending=1, @tab=1, log(tab), @tab_rollover_hold=0 | up: @tab=0, log(U:tab), layer_active=0 if @tab_rollover_hold=1, @tab_rollover_hold=0, @tab_dance_gap_end=nil {expression="system.now.milliseconds + 200"} if @tab_dance=1 & not @tab_dance_pending=0, @tab_dance=0 if @tab_dance=1 & @tab_dance_pending=0 | later: escape if @tab_dance=1 & @tab_dance_pending=1, @tab_dance=0 if @tab_dance=1, @tab_dance_pending=0 if @tab_dance=1 | interrupted: escape if @tab_dance=1 & @tab_dance_pending=1, @tab_dance=0 if @tab_dance=1, @tab_dance_pending=0 if @tab_dance=1 | held: @tab_dance=0, @tab_dance_pending=0, @tab_rollover_hold=1, layer_active=1 | delay=400 | hold=200',
		})
	end)
end)

helpers.describe("the home row", function()
	--- The settings of a tap_hold.toml with the home row on.
	--- @param asked table Build options.
	--- @return table asked
	local function with_home_row(asked)
		asked.state.home_row = require("tap_hold.engine.home_row_keys").read({ home_row = { enabled = true } }, nil, "tap_hold.toml")
		return asked
	end

	helpers.it("comes before the tap-hold keys and behind the counted taps", function()
		World.expect(order(with_home_row(options({ tab = { tap = "escape", hold = "cmd", [SECOND] = "copy" } }, nil,
			{ nav_layer = { bindings = { KeyH = { kind = "repeat_count", count = 3 } },
				registry = { keys = { KeyH = { kind = "key", karabiner = { key_code = "h" } } } } } }))), {
					"Pair: Tab [chord]",
					"Pair (tab→caps_lock): Escape (tap) / Nothing (hold) [var-based]",
					"CapsWord",
					"Navigation layer — generated from layers.toml, active while layer_active == 1",
					"Remaps",
					"Tab key: Escape (tap) / Cmd (hold) ×2",
					"Home row: modifiers",
					"Caps: passthrough (variable tracked)",
					"Right Option: passthrough (variable tracked)",
					"Home row: typing",
				})
	end)

	helpers.it("arms its one-shot modifiers on the layer", function()
		local asked = options({}, nil, { tap_holds_enabled = true, nav_layer = {
			bindings = { KeyH = { kind = "repeat_count", count = 3 } },
			registry = { keys = { KeyH = { kind = "key", karabiner = { key_code = "h" } } } } } })
		asked.state.home_row = require("tap_hold.engine.home_row_keys").read(
			{ home_row = { enabled = true, layer_one_shots = true } }, nil, "tap_hold.toml")
		local on_layer = World.rules_named(asked, "Home row: one-shot modifiers on the layer")
		helpers.assert_eq(#on_layer, 1)
		helpers.assert_contains(on_layer[1], " if layer_active=1")
		helpers.assert_eq(#World.rules_named(asked, "Home row: modifiers"), 1)
	end)

	helpers.it("follows the Tap-Holds switch and stands down in a game", function()
		local off = order(with_home_row(options({}, nil, { tap_holds_enabled = false })))
		helpers.assert_nil(table.concat(off, "\n"):find("Home row", 1, true))
		local games = World.rules_named(with_home_row(options({}, nil, { game_apps = { "com.a" } })), "Home row")
		helpers.assert_true(#games > 0)
		for _, line in ipairs(games) do helpers.assert_contains(line, "frontmost_application_unless") end
	end)
end)
