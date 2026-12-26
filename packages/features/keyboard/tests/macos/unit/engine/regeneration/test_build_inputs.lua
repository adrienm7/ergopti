--- tests/unit/keyboard/engine/regeneration/test_build_inputs.lua

--- ==============================================================================
--- MODULE: Regeneration Build Input Tests
--- DESCRIPTION:
--- Pins what one regeneration reads before it builds: the current layout, the
--- lease token, the navigation layer, the script chords, the listed games, the
--- Caps Lock level, the bound pairs and the relayed keys. Each must reach the
--- generator as its owner answered it, and an owner that cannot answer must stop
--- the regeneration before the rules in force are replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local assert_answered = Fixture.assert_answered
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Records the state each build receives, as the generator sees it.
--- @param ports table Doubles of the scenario.
--- @return table builds Ordered { state, actions, keys, combos, half_combos, data_dir, token } rows.
local function capture_builds(ports)
	local builds = {}
	local build = ports.generator.build_karabiner_json
	ports.generator.build_karabiner_json = function(state, ...)
		local actions, keys, combos, half_combos, data_dir, token = ...
		builds[#builds + 1] = {
			actions = actions, keys = keys, combos = combos, half_combos = half_combos,
			data_dir = data_dir, token = token, state = state,
			script_chords = state.script_chords, game_apps = state.game_apps,
			caps_lock_level = state.caps_lock_level, release_pairs = state.release_pairs,
			nav_layer = state.nav_layer, signals_heard = state.control_signals_heard,
		}
		return build(state, ...)
	end
	return builds
end

--- Fails unless a regeneration stopped before it built anything.
--- @param remap table Real remap coordinator.
--- @param calls table Observations of the scenario.
--- @param reason string Expected public reason.
--- @param logged string Text the error line must hold.
--- @param label string Case label.
local function assert_stopped(remap, calls, reason, logged, label)
	calls.logs = {}
	local on_done, answers = recorder()
	helpers.assert_eq(remap.regenerate(on_done), false, label)
	assert_answered(answers, false, reason, label)
	helpers.assert_eq(#calls.builds, 0, label .. ": nothing is built")
	helpers.assert_eq(#calls.deploy_tokens, 0, label .. ": the rules in force are not replaced")
	helpers.assert_eq(calls.log_count("error", logged), 1, label .. ": the failure is logged with its cause")
end





-- ==============================================
-- ==============================================
-- ======= 1/ Layout, Token And Generator =======
-- ==============================================
-- ==============================================

helpers.describe("what every regeneration resolves before it builds", function()
	helpers.it("hands the generator the module's own data and the exact token", function()
		with_remap(nil, function(remap, calls, ports)
			local builds = capture_builds(ports)
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(calls.log_count("start", "Regenerating Karabiner config"), 1)
			helpers.assert_eq(calls.resolve_count, 1, "the layout is resolved once, just before the build")
			helpers.assert_eq(#builds, 1)
			helpers.assert_true(builds[1].actions == remap.AVAILABLE_ACTIONS)
			helpers.assert_true(builds[1].keys == remap.TAP_HOLD_KEYS)
			helpers.assert_true(builds[1].combos == remap.MOD_COMBOS)
			helpers.assert_true(builds[1].half_combos == remap.NON_CANONICAL_COMBOS)
			helpers.assert_eq(builds[1].token, calls.current_token)
			helpers.assert_contains(builds[1].data_dir, "data/")
		end)
	end)

	helpers.it("measures each stage from its own beginning", function()
		with_remap(nil, function(remap, _, ports)
			local clock, stages = 0, {}
			package.loaded["metrics.engine.perf.phase_stats"] = {
				now = function() return clock end,
				stop = function(name, started) stages[#stages + 1] = { name = name, took = clock - started } end,
			}
			local function takes(owner, method, duration)
				local real = owner[method]
				owner[method] = function(...)
					clock = clock + duration
					return real(...)
				end
			end
			takes(ports.config, "resolve_layout_actions", 1)
			takes(ports.nav_layer, "load", 10)
			takes(ports.generator, "build_karabiner_json", 100)
			takes(ports.generator, "merge_and_deploy_config", 1000)
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(stages, {
				{ name = "karabiner.layout_actions", took = 1 },
				{ name = "karabiner.inputs", took = 10 },
				{ name = "karabiner.build", took = 100 },
				{ name = "karabiner.deploy", took = 1000 },
			})
		end)
	end)

	helpers.it("stops on a layout it cannot resolve", function()
		for label, case in pairs({
			["raised"] = { resolve = function() error("no key map") end, cause = "no key map" },
			["no convention"] = { resolve = function() return 1 end, cause = "no valid virtual keyboard convention" },
			["unknown convention"] = { resolve = function() return 1, "jis" end, cause = "no valid virtual keyboard convention" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				ports.config.resolve_layout_actions = case.resolve
				assert_stopped(remap, calls, "layout-resolution-failed",
					"Karabiner regeneration layout-action resolution failed", label)
				helpers.assert_eq(calls.log_count("error", case.cause), 1, label)
			end)
		end
	end)
end)

helpers.describe("the layout and the token a build carries", function()
	helpers.it("carries the convention and the product that resolved the actions", function()
		for _, form in ipairs({ "ansi", "iso" }) do
			with_remap(nil, function(remap, _, ports)
				local asked = nil
				ports.config.resolve_layout_actions = function(actions, product)
					helpers.assert_true(actions == remap.AVAILABLE_ACTIONS)
					asked = product
					return 1, form
				end
				local builds = capture_builds(ports)
				remap.set_virtual_keyboard_source(function() return "iso" end)
				helpers.assert_true(remap.regenerate())
				helpers.assert_eq(asked, "iso", "the user's choice names the product")
				helpers.assert_eq(builds[1].state.virtual_keyboard_type, form)
				helpers.assert_eq(builds[1].state.virtual_keyboard_product, "iso")
			end)
		end
	end)

	helpers.it("has no layout to resolve before the action list is loaded", function()
		with_remap(nil, function(remap, calls)
			remap.AVAILABLE_ACTIONS = nil
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(calls.resolve_count, 0)
			helpers.assert_eq(#calls.builds, 1)
		end)
	end)

	helpers.it("stops without an exact lease token", function()
		for label, token in pairs({ ["none"] = false, ["a number"] = 7 }) do
			with_remap(nil, function(remap, calls, ports)
				ports.lease.token = function() return token or nil end
				assert_stopped(remap, calls, "token-unavailable", "no exact Ergopti lease token", label)
			end)
		end
	end)
end)





-- ==================================================
-- ==================================================
-- ======= 2/ Layer, Chords, Games, Caps Lock =======
-- ==================================================
-- ==================================================

helpers.describe("the owners every regeneration asks again", function()
	helpers.it("builds the navigation layer its reader returned, or stops", function()
		with_remap(nil, function(remap, calls, ports)
			local builds = capture_builds(ports)
			local layer = { written = {} }
			ports.nav_layer.load = function() return layer end
			helpers.assert_true(remap.regenerate())
			helpers.assert_true(builds[1].nav_layer == layer)
			calls.builds, calls.deploy_tokens = {}, {}
			calls.phase = "prepared"
			ports.nav_layer.load = function() error("layers.toml: line 3") end
			assert_stopped(remap, calls, "nav-layer-unavailable", "layers.toml: line 3", "unreadable layer")
		end)
	end)

	helpers.it("builds the chords, games and level their owners answer", function()
		with_remap(nil, function(remap, _, ports)
			local builds = capture_builds(ports)
			local chords, games = { normal = { slot = true }, paused = {} }, { "com.example.game" }
			remap.set_script_chords_source(function() return chords end)
			remap.set_game_apps_source(function() return games end)
			local level = true
			remap.set_caps_lock_level_source(function() return level end)
			helpers.assert_true(remap.regenerate())
			helpers.assert_true(builds[1].script_chords == chords)
			helpers.assert_true(builds[1].game_apps == games)
			helpers.assert_eq(builds[1].caps_lock_level, true)
			helpers.assert_eq(builds[1].signals_heard, true)
			level = false
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(builds[2].caps_lock_level, false)
		end)
	end)

	helpers.it("takes no key and no Caps Lock while nothing hears the signals", function()
		with_remap(nil, function(remap, _, ports)
			local builds = capture_builds(ports)
			package.loaded["keyboard.adapters.event_tap_gate"] = { is_open = function() return false end }
			remap.set_script_chords_source(function() return { normal = { slot = true }, paused = { slot = true } } end)
			remap.set_caps_lock_level_source(function() return true end)
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(builds[1].signals_heard, false)
			helpers.assert_eq(builds[1].script_chords, { normal = {}, paused = {} })
			helpers.assert_eq(builds[1].caps_lock_level, false)
		end)
	end)

	helpers.it("builds without them before the boot registers their owners", function()
		with_remap(nil, function(remap, _, ports)
			local builds = capture_builds(ports)
			helpers.assert_true(remap.regenerate())
			helpers.assert_nil(builds[1].script_chords)
			helpers.assert_nil(builds[1].game_apps)
			helpers.assert_nil(builds[1].caps_lock_level)
		end)
	end)

	helpers.it("stops when an owner raises or answers the wrong kind", function()
		for _, owner in ipairs({
			{ set = "set_script_chords_source", reason = "script-chords-unavailable", logged = "script chords could not be read" },
			{ set = "set_game_apps_source", reason = "game-apps-unavailable", logged = "listed games could not be read" },
			{ set = "set_caps_lock_level_source", reason = "caps-lock-level-unavailable", logged = "Caps Lock level could not be read" },
		}) do
			for label, source in pairs({
				["raised"] = function() error("owner lost") end,
				["wrong kind"] = function() return "yes" end,
				["nothing"] = function() return nil end,
			}) do
				with_remap(nil, function(remap, calls)
					remap[owner.set](source)
					assert_stopped(remap, calls, owner.reason, owner.logged, owner.set .. " " .. label)
				end)
			end
		end
	end)
end)

helpers.describe("the user's virtual keyboard choice", function()
	helpers.it("has one registered owner, which must be a function", function()
		with_remap(nil, function(remap, calls)
			local ok, err = pcall(function() remap.set_virtual_keyboard_source("iso") end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "source must be a function")
			helpers.assert_contains(err, "test_build_inputs.lua", "the error points at the caller")
			helpers.assert_eq(remap.set_virtual_keyboard_source(function() return "iso" end), true)
			helpers.assert_eq(calls.log_count("debug", "Virtual keyboard choice's source registered"), 1)
			helpers.assert_eq(remap.set_virtual_keyboard_source(function() return "ansi" end), false)
			helpers.assert_eq(calls.log_count("error", "keeping the first one"), 1)
		end)
	end)
end)

helpers.describe("the layer keys other features read back", function()
	helpers.it("are withheld from the moment a new regeneration is asked for", function()
		with_remap(nil, function(_, calls, ports)
			local settings = {
				runtime = "shared", enabled = true, tap_hold_config = {}, mod_combos_config = {},
				tap_hold_timeout_ms = 200, sticky_timeout_ms = 1000, simultaneous_threshold_ms = 50,
				combo_symmetric = false,
			}
			ports.config.load_user_config = function(_, _, path)
				return settings, "absent", { path = path, status = "absent" }
			end
			package.loaded["keyboard.engine"] = nil
			local remap = require("keyboard.engine")
			helpers.assert_true(remap.init({ expand_path = function(path) return path end, read = function() end }))
			helpers.assert_true(remap.regenerate())
			Fixture.acknowledge(calls)
			local inventory = remap.capture_configured_navigation_inventory()
			helpers.assert_type(inventory, "table")
			helpers.assert_eq(inventory.current(), true)
			calls.script_paused = true
			helpers.assert_eq(remap.regenerate(), false)
			helpers.assert_eq(inventory.current(), false)
			helpers.assert_nil(remap.capture_configured_navigation_inventory())
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 3/ Bound Pairs And Relayed Keys =======
-- ===============================================
-- ===============================================

helpers.describe("the keys other features bind", function()
	helpers.it("lists the pairs of the running sequences, or none", function()
		with_remap(nil, function(remap, _, ports)
			local builds = capture_builds(ports)
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(builds[1].release_pairs, {})
			local pairs_in_use = { { "left_shift", "left_control" } }
			package.loaded["shortcuts.engine.sequences"] = {
				pairs_for_rules = function() return pairs_in_use end,
			}
			helpers.assert_true(remap.regenerate())
			helpers.assert_true(builds[2].release_pairs == pairs_in_use)
		end)
	end)

	helpers.it("relays the keys of a keyboard set apart before the rules type them", function()
		local relayed = { synced = {} }
		local function load_relayed()
			relayed.loads = (relayed.loads or 0) + 1
			return {
				provide = function(actions) relayed.provider = actions end,
				wanted = function(apart, actions) return { apart = apart, actions = actions } end,
				sync = function(wanted)
					relayed.synced[#relayed.synced + 1] = wanted
					relayed.builds_at_sync = relayed.count_builds()
				end,
			}
		end
		Fixture.with_loader("keyboard.engine.runtime.relayed_actions", load_relayed, function()
			with_remap(nil, function(remap, calls, ports)
				relayed.count_builds = function() return #calls.builds end
				local builds = capture_builds(ports)
				helpers.assert_true(remap.regenerate())
				helpers.assert_nil(relayed.loads, "a file that sets no keyboard apart loads nothing")

				local apart = {}
				builds[1].state.keyboards_apart = apart
				helpers.assert_true(remap.regenerate())
				helpers.assert_eq(relayed.loads, 1)
				helpers.assert_true(relayed.synced[1].apart == apart)
				helpers.assert_true(relayed.synced[1].actions == remap.AVAILABLE_ACTIONS)
				helpers.assert_eq(relayed.builds_at_sync, 1, "the relays exist before the rules that use them")
				local actions = {}
				package.loaded["gestures.engine.actions"] = actions
				helpers.assert_true(relayed.provider() == actions)

				builds[1].state.keyboards_apart = nil
				helpers.assert_true(remap.regenerate())
				helpers.assert_eq(#relayed.synced, 2, "a loaded relay hears that no key needs it any more")
				helpers.assert_nil(relayed.synced[2].apart)
			end)
		end)
	end)
end)
