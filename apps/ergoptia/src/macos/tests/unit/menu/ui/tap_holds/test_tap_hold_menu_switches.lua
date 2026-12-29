--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_switches.lua

--- ==============================================================================
--- MODULE: The Tap-Holds Switches And The Kept Picker Rows
--- DESCRIPTION:
--- The feature and key-combination switches save then redeploy, and the key and
--- pair rows are built again only when something they show has changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.tap_hold_world")

local run = World.run

local SWITCHES = {
	{ name = "Tap-Holds", method = "set_feature_enabled", setter = "set_tap_holds_enabled",
		redeploy = "Tap-Holds rules not redeployed yet: paused.", raised = "Tap-Holds redeploy raised: ",
		missing = "Tap-Holds switch is unavailable.", kept = "Tap-Holds switch did not persist." },
	{ name = "key combinations", method = "set_key_combinations_enabled", setter = "set_key_combinations_enabled",
		redeploy = "Key-combination rules not redeployed yet: paused.", raised = "Key-combination redeploy raised: ",
		missing = "Key-combinations switch is unavailable.", kept = "Key-combinations switch did not persist." },
}

for _, switch in ipairs(SWITCHES) do
	helpers.describe("the " .. switch.name .. " switch", function()
		local function flip(world, enabled)
			return world.menu[switch.method](world.native, enabled, world.ctx.updateMenu)
		end

		helpers.it("saves the choice, redeploys, refreshes and rebuilds the rows", function()
			run(function(world)
				local first = world.menu._build_picker_trees(world.native, nil, true)
				helpers.assert_eq(flip(world, true), true)
				helpers.assert_eq(flip(world, "yes"), true)
				helpers.assert_eq(world.writes, { { switch.setter, true }, { switch.setter, false } })
				helpers.assert_eq(world.regenerations, 2)
				helpers.assert_eq(world.refreshes, 2)
				helpers.assert_true(world.menu._build_picker_trees(world.native, nil, true) ~= first)
			end)
		end)

		helpers.it("says nothing is redeployed yet, and why, keeping the choice", function()
			run(function(world)
				helpers.assert_eq(flip(world, true), true)
				world.on_regenerated(true)
				helpers.assert_eq(World.lines(world, "warn"), {})
				world.on_regenerated(false, "paused")
				helpers.assert_eq(World.lines(world, "warn"), { switch.redeploy })
				world.regenerate_result = "throws"
				helpers.assert_eq(flip(world, false), true)
				helpers.assert_true(World.logged(world, "error", switch.raised))
				helpers.assert_eq(world.refreshes, 2)
			end)
		end)

		helpers.it("works without a refresh callback", function()
			run(function(world)
				helpers.assert_eq(world.menu[switch.method](world.native, true, nil), true)
				helpers.assert_eq(World.lines(world, "error"), {})
			end)
		end)

		helpers.it("refuses a facade without the setter, or a choice it does not keep", function()
			run(function(world)
				helpers.assert_eq(world.menu[switch.method](nil, true), false)
				helpers.assert_eq(world.menu[switch.method]({}, true), false)
				helpers.assert_eq(World.lines(world, "error"), { switch.missing, switch.missing })
				world.receipt = false
				helpers.assert_eq(flip(world, true), false)
				helpers.assert_true(World.logged(world, "error", switch.kept))
				helpers.assert_eq(world.regenerations, 0)
				helpers.assert_eq(world.refreshes, 0)
			end)
		end)
	end)
end

helpers.describe("the switch rows", function()
	for _, on in ipairs({ true, false }) do
		helpers.it("ask for the opposite of " .. tostring(on), function()
			run(function(world)
				world.values.tap_holds_enabled = on
				world.values.key_combinations_enabled = on
				World.find(World.rows(world), "menu.tapholds.enable").fn()
				World.find(World.combos(world), "menu.shortcuts.key_combinations_enable").fn()
				helpers.assert_eq(world.writes, { { "set_tap_holds_enabled", not on },
					{ "set_key_combinations_enabled", not on } })
			end)
		end)
	end

	helpers.it("log the start and end of a key-combinations switch", function()
		run(function(world)
			world.menu.set_key_combinations_enabled(world.native, false)
			helpers.assert_eq(World.lines(world, "start"), { "Switching the key combinations off…" })
			helpers.assert_eq(World.lines(world, "success"), { "Key combinations switched off." })
		end)
	end)
end)

helpers.describe("the kept picker rows", function()
	local function fingerprint(world, enabled)
		return world.menu._picker_fingerprint(world.native, enabled ~= false)
	end

	local CHANGES = {
		{ "the tap", "tap_action", { tab = "cut" } },
		{ "the hold", "hold_action", { tab = "shift" } },
		{ "the key's delay", "tap_timeout", { tab = 700 } },
		{ "the global delay", "tap_hold_timeout", 300 },
		{ "a pair's chord", "combo_combo_action", { pair_one = "cut" } },
		{ "a pair's tap", "combo_tap_action", { pair_one = "cut" } },
		{ "a pair's hold", "combo_hold_action", { pair_one = "shift" } },
		{ "the symmetry", "combo_symmetric", true },
	}

	local function with_pair(world)
		world.native.MOD_COMBOS = { { id = "pair_one",
			from = { simultaneous = { { key_code = "left_shift" }, { key_code = "right_shift" } } } } }
	end

	for _, change in ipairs(CHANGES) do
		helpers.it("are rebuilt when " .. change[1] .. " changes", function()
			run(function(world)
				with_pair(world)
				local before = fingerprint(world)
				helpers.assert_eq(fingerprint(world), before)
				world.values[change[2]] = change[3]
				helpers.assert_true(fingerprint(world) ~= before)
			end)
		end)
	end

	helpers.it("are rebuilt for a tap dance, the integration and the language", function()
		run(function(world)
			local i18n = require("core.i18n.engine.i18n")
			local before = fingerprint(world)
			helpers.assert_true(fingerprint(world, false) ~= before)
			local get_locale = i18n.get_locale
			i18n.get_locale = function() return "zz" end
			helpers.assert_true(fingerprint(world) ~= before)
			i18n.get_locale = get_locale
			world.native.get_dance_slot = function() return "cut" end
			helpers.assert_true(fingerprint(world) ~= before)
		end)
	end)

	helpers.it("tell an unreadable value from a set one", function()
		run(function(world)
			with_pair(world)
			world.values.tap_action = { tab = "cut" }
			local before = fingerprint(world)
			local function refuses() error("unreadable", 0) end
			world.native.get_tap_action = refuses
			local unreadable = fingerprint(world)
			helpers.assert_true(unreadable ~= before)
			world.native.get_tap_action = function() return nil end
			helpers.assert_eq(fingerprint(world), unreadable, "unset and unreadable read alike")
			world.native.get_tap_hold_timeout = refuses
			local no_global = fingerprint(world)
			world.native.get_tap_hold_timeout = function() return nil end
			helpers.assert_eq(fingerprint(world), no_global)
			world.native.get_combo_symmetric = refuses
			helpers.assert_eq(fingerprint(world), no_global, "an unreadable symmetry counts as off")
		end)
	end)

end)

helpers.describe("the reuse of the picker rows", function()
	helpers.it("are served again until something changes", function()
		run(function(world)
			local first_keys, first_pairs = world.menu._build_picker_trees(world.native, nil, true)
			local again_keys, again_pairs = world.menu._build_picker_trees(world.native, nil, true)
			helpers.assert_true(again_keys == first_keys and again_pairs == first_pairs)
			helpers.assert_eq(World.lines(world, "debug"), { "Picker trees rebuilt (binding fingerprint changed).",
				"Picker trees served from cache." })
			world.values.tap_action = { tab = "cut" }
			helpers.assert_true(world.menu._build_picker_trees(world.native, nil, true) ~= first_keys)
		end)
	end)

	helpers.it("can be built before the menu opens", function()
		run(function(world)
			world.menu.prime(world.ctx)
			local rebuilt = World.lines(world, "debug")
			helpers.assert_eq(rebuilt, { "Picker trees rebuilt (binding fingerprint changed)." })
			World.rows(world)
			helpers.assert_eq(World.lines(world, "debug")[2], "Picker trees served from cache.")
		end)
	end)

	helpers.it("are built grayed when the integration cannot be read, and not at all without one", function()
		run(function(world)
			local loaded = #world.logs
			world.menu.prime(nil)
			world.menu.prime({})
			world.menu.prime({ karabiner = {} })
			helpers.assert_eq(#world.logs, loaded)
			world.native.get_enabled = function() error("unreadable", 0) end
			world.menu.prime(world.ctx)
			local keys = world.menu._build_picker_trees(world.native, nil, false)
			helpers.assert_eq(keys.left[1].disabled, true)
			helpers.assert_eq(World.lines(world, "debug")[2], "Picker trees served from cache.")
		end)
	end)
end)

helpers.describe("the submenu without what it needs", function()
	helpers.it("is skipped, with a warning, without the remap module", function()
		run(function(world)
			helpers.assert_nil(world.menu.build(nil))
			helpers.assert_nil(world.menu.build({}))
			helpers.assert_nil(world.menu.build_key_combinations(nil))
			helpers.assert_nil(world.menu.build_key_combinations({}))
			helpers.assert_eq(World.lines(world, "warn"), {
				"Remap module absent from context — tap-holds submenu skipped.",
				"Remap module absent from context — tap-holds submenu skipped.",
				"Remap module absent from context — key-combinations group skipped.",
				"Remap module absent from context — key-combinations group skipped." })
		end)
	end)

	helpers.it("is skipped when the manifest has no row for it", function()
		run(function(world)
			local manifest = require("menu.engine.manifest_menu")
			local receiver = manifest.group_receiver
			manifest.group_receiver = function() return nil end
			local row = world.menu.build(world.ctx)
			manifest.group_receiver = receiver
			helpers.assert_nil(row)
		end)
	end)
end)
