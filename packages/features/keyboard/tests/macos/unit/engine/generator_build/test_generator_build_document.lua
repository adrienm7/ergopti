--- tests/unit/keyboard/engine/generator_build/test_generator_build_document.lua

--- ==============================================================================
--- MODULE: The Whole Karabiner Document, and What Proves an Older One
--- DESCRIPTION:
--- One build returns the profile to deploy, the graph an older release would
--- have deployed from the same settings, and the inputs that graph was made of.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local KEYS = { World.key("caps_lock", "Caps"), World.key("tab", "Tab key") }

-- A navigation layer of one key: H is the left arrow.
local LAYER = {
	bindings = { KeyH = { kind = "keystroke", chords = { { mods = {}, key = "ArrowLeft" } }, repeatable = true,
		action = "arrow_left" } },
	registry = { keys = {
		KeyH = { kind = "key", group = "alphanumeric", karabiner = { key_code = "h" } },
		ArrowLeft = { kind = "key", group = "navigation", karabiner = { key_code = "left_arrow" } },
	} },
}

--- Settings using a pair, a layer key and the layer file.
--- @param fields table|nil Further state fields.
--- @return table options
local function options(fields)
	local state = World.state({
		tap_hold_config = { caps_lock = { tap = "escape", hold = "layer", timeout_ms = 300 },
			tab = { tap = "copy", hold = "cmd" } },
		mod_combos_config = { Pair = { tap = "escape", hold = "open" } },
		lone_modifier_tap_max_ms = 500, control_signals_heard = World.ABSENT,
		nav_layer = LAYER,
	})
	for field, value in pairs(fields or {}) do state[field] = value end
	return { keys = KEYS, pairs = { World.pair("Pair", "tab", "caps_lock") }, state = state,
		non_canonical = { Other = true } }
end

helpers.describe("the deployed document", function()
	helpers.it("is one selected profile on the chosen virtual keyboard", function()
		World.with(function(world)
			for _, product in ipairs({ "ansi", "iso" }) do
				local built = world.build({ state = World.state({ virtual_keyboard_product = product }) })
				local rules = built.config.profiles[1].complex_modifications.rules
				helpers.assert_true(helpers.deep_equal(built.config, { profiles = { {
					complex_modifications = { rules = rules },
					devices = { { identifiers = { is_keyboard = true }, simple_modifications = {} } },
					name = "Default profile", selected = true,
					virtual_hid_keyboard = { country_code = 0, keyboard_type_v2 = product },
				} } }), helpers.inspect(built.config))
				helpers.assert_eq(#rules, 2)
				helpers.assert_nil(built.err)
			end
		end)
	end)

	helpers.it("takes the shipped virtual keyboard and the active layout's kind when none is chosen", function()
		World.with(function(world)
			local built = world.build({ state = World.state({ virtual_keyboard_product = World.ABSENT,
				virtual_keyboard_type = World.ABSENT }) })
			helpers.assert_eq(built.config.profiles[1].virtual_hid_keyboard.keyboard_type_v2,
				require("layouts.engine.layout").default_virtual_keyboard_product())
		end)
	end)

	helpers.it("says in the log what it holds", function()
		World.with(function(world)
			world.build({ state = World.state({ tap_hold_timeout_ms = 250, simultaneous_threshold_ms = 80,
				combo_symmetric = true }) })
			helpers.assert_eq(world.logs[#world.logs],
				"debug karabiner: Building config: tap/hold=250 ms, simultaneous=80 ms, symmetric=true, 2 rule(s).")
		end)
	end)

	helpers.it("goes on without a rule file, and names the feature that is lost", function()
		World.with(function(world)
			world.files = {}
			local built = world.build({})
			helpers.assert_eq(#built.rules, 0)
			World.expect(world.logs, {
				"debug karabiner: Action 'layer': prepended F20 sentinel to nav-layer activation.",
				"debug karabiner: Action 'layer_cmd': prepended F20 sentinel to nav-layer activation.",
				"info karabiner: Prepended F20 sentinel to 2 nav-layer-activating action(s).",
				"info karabiner: Inserted the F19 exit sentinel into 2 nav-layer-deactivating event list(s).",
				"error karabiner: Cannot open file '/keyboard/data/capsword.json'.",
				"warn karabiner: capsword.json not found — CapsWord will be inactive.",
				"error karabiner: Cannot open file '/keyboard/data/legacy_layer_keys.json'.",
				"warn karabiner: Legacy layer anchor not found: 'legacy_layer_keys.json' — older blocks cannot be proven.",
				"error karabiner: Cannot open file '/keyboard/data/combos.json'.",
				"warn karabiner: Always-on rule file not found: 'combos.json' — skipped.",
				"debug karabiner: Building config: tap/hold=200 ms, simultaneous=100 ms, symmetric=false, 0 rule(s).",
			})
			helpers.assert_true(helpers.deep_equal(built.context.static_anchors, {}))
			helpers.assert_eq(#built.legacy, 6, "the script chords an older release had, running and paused")
		end)
	end)

	helpers.it("leaves the actions and settings it was given as they were", function()
		World.with(function(world)
			local asked, actions = options(), World.actions()
			asked.actions = actions
			world.build(asked)
			helpers.assert_true(helpers.deep_equal(actions, World.actions()))
			helpers.assert_true(helpers.deep_equal(asked.state, options().state))
			helpers.assert_true(helpers.deep_equal(asked.keys, { World.key("caps_lock", "Caps"), World.key("tab", "Tab key") }))
		end)
	end)
end)

helpers.describe("the navigation layer", function()
	helpers.it("comes behind the pairs, whose keys win over it", function()
		World.expect(World.built(options({ control_signals_heard = false })), {
			"Pair (tab→caps_lock): Escape (tap) / Open (hold) [var-based]",
			"  caps_lock [left_command! any?] if @tab=1 -> @caps_lock_tap_min=0, run(open) | alone: escape if @tab=1 & @caps_lock_tap_min=1 | up: run(close) | later: @caps_lock_tap_min=1 | delay=50 | tap=300",
			"  caps_lock [any?] if @tab=1 -> @caps_lock_tap_min=0, run(open) | alone: escape if @tab=1 & @caps_lock_tap_min=1 | up: run(close) | later: @caps_lock_tap_min=1 | delay=50 | tap=300",
			"Navigation layer — generated from layers.toml, active while layer_active == 1",
			'  h [any?] if layer_active=1 -> left_arrow {description="Navigation layer: KeyH — arrow_left"}',
			"Caps: Escape (tap) / Layer (hold)",
			"  caps_lock [any?] if not layer_active=1 -> @caps_lock_tap_min=0, @caps_lock=1, log(caps_lock), layer_active=1 | alone: escape if @caps_lock_tap_min=1 | up: @caps_lock=0, log(U:caps_lock), layer_active=0 | later: @caps_lock_tap_min=1 | delay=50 | tap=300",
			"Tab key: Copy (tap) / Cmd (hold)",
			"  tab [any?] -> @tab_tap_min=0, @tab=1, log(tab), left_command | alone: left_command+c if @tab_tap_min=1 | up: @tab=0, log(U:tab) | later: @tab_tap_min=1 | delay=50 | tap=200",
		})
	end)

	helpers.it("puts the repeat count to rest when a layer key binds one", function()
		local asked = options({ control_signals_heard = false })
		asked.state.nav_layer = { registry = LAYER.registry, bindings = { KeyH = { kind = "repeat_count", count = 3 } } }
		helpers.assert_contains(World.rules_named(asked, "Caps: ")[1], "nav_repeat_count=1, layer_active=1")
	end)
end)

helpers.describe("CapsWord", function()
	helpers.it("tells a listening driver that Caps Lock ends it, but starts only by a pair", function()
		World.with(function(world)
			World.expect({ World.lines(world.build({ state = World.state({ control_signals_heard = true }) }).rules)[1] },
				{
					"CapsWord",
					"  caps_lock if capsword=1 -> left_control+left_option+left_command+f20 {repeat=false}, capsword=0",
				})
		end)
	end)
end)

helpers.describe("the graph an older release deployed", function()
	helpers.it("has none of the later timers, signals and gates", function()
		World.with(function(world) World.expect(World.lines(world.build(options()).legacy, true), {
			"CapsWord",
			"  caps_lock if BARE capsword=1 -> BARE capsword=0",
			"  caps_lock [right_option!] -> BARE capsword=1",
			"Pair (tab→caps_lock): Escape (tap) / Open (hold) [var-based]",
			"  caps_lock [left_command! any?] if BARE @tab=1 -> run(open) | alone: escape | up: run(close)",
			"  caps_lock [any?] if BARE @tab=1 -> run(open) | alone: escape | up: run(close)",
			"Script control: physical rcmd + delete_or_backspace → f14",
			"  delete_or_backspace [any?] if BARE @right_command=1 -> left_control+left_shift+f14",
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if BARE @right_command=1 -> left_control+left_shift+f13",
			"Script control: physical rcmd + escape → f15",
			"  escape [any?] if BARE @right_command=1 -> left_control+left_shift+f15",
			"Old layer",
			"  j -> left_arrow",
			"Remaps",
			"  z [left_option!] -> o",
			"Caps: Escape (tap) / Layer (hold)",
			"  caps_lock [any?] if not BARE layer_active=1 -> BARE @caps_lock=1, log(caps_lock), f20, BARE layer_active=1 | alone: escape | up: BARE @caps_lock=0, log(U:caps_lock), BARE layer_active=0 | tap=300",
			"Tab key: Copy (tap) / Cmd (hold)",
			"  tab [any?] -> BARE @tab=1, log(tab), left_command | alone: left_command+c | up: BARE @tab=0, log(U:tab)",
			"Paused script control: option + delete_or_backspace → f14",
			"  delete_or_backspace [option! any?] -> left_control+left_shift+f14",
			"Paused script control: option + return_or_enter → f13",
			"  return_or_enter [option! any?] -> left_control+left_shift+f13",
			"Paused script control: option + escape → f15",
			"  escape [option! any?] -> left_control+left_shift+f15",
		}) end)
	end)

	helpers.it("is the same whatever the switches leave out today", function()
		World.with(function(world)
			local before = World.lines(world.build(options()).legacy, true)
			World.expect(World.lines(world.build(options({ tap_holds_enabled = false, key_combinations_enabled = false,
				control_signals_heard = false, game_apps = { "com.a" }, caps_lock_level = true })).legacy, true), before)
		end)
	end)

	helpers.it("is told apart by the inputs it came from", function()
		World.with(function(world)
			local asked = options()
			local context = world.build(asked).context
			local anchors, files = context.static_anchors, World.files()
			helpers.assert_true(helpers.deep_equal(anchors, { capsword = files["capsword.json"],
				combos = files["combos.json"], layer_keys = files["legacy_layer_keys.json"] }))
			helpers.assert_eq(context.physical_log_path, "/config/metrics/karabiner_kc.log")
			helpers.assert_eq(context.shared_dir, World.DATA_DIR)
			helpers.assert_true(helpers.deep_equal(context.tap_hold_keys, asked.keys))
			helpers.assert_true(helpers.deep_equal(context.mod_combos, asked.pairs))
			helpers.assert_true(helpers.deep_equal(context.non_canonical, asked.non_canonical))
			helpers.assert_eq(#context.available_actions, #World.actions())
			helpers.assert_true(helpers.deep_equal(context.script_control_slots, {
				{ from_key = "delete_or_backspace", sentinel = "f14", slot_label = "backspace" },
				{ from_key = "return_or_enter", sentinel = "f13", slot_label = "return" },
				{ from_key = "escape", sentinel = "f15", slot_label = "escape" },
			}))
		end)
	end)
end)
