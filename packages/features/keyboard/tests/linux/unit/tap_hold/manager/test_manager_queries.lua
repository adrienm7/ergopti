--- tests/unit/keyboard/tap_hold/manager/test_manager_queries.lua

--- ==============================================================================
--- MODULE: What The Menu Reads From The Tap-Hold Manager (Linux)
--- DESCRIPTION:
--- The tray, the windows and the metrics read what runs from the manager: the
--- keys, their actions and delays, the hold choices and the file paths.
--- ==============================================================================

package.loaded["tests.support.keyboard.engine.tap_hold_manager_fixture"] = nil
local Fixture = require("tests.support.keyboard.engine.tap_hold_manager_fixture")
local helpers, write, manager = Fixture.helpers, Fixture.write, Fixture.manager
local Config = require("tests.support.keyboard.tap_hold_fixture")

local PRESET = "[tap_hold]\nenabled = true\ninherit_defaults = true\n"

--- Runs `body` with a manager of its own, then removes what it wrote.
local function session(text, body)
	local Manager, hook, actions, path = manager(text or PRESET)
	local ok, why = pcall(body, Manager, path, hook, actions)
	Manager._reset_for_test()
	os.remove(path)
	os.remove(Config.config_path(path))
	if not ok then error(why, 0) end
end

local function has(list, id)
	for _, value in ipairs(list) do if value == id then return true end end
	return false
end

local function key_cases()
	helpers.it("answers each key's action, and whose tap the engine owns", function()
		session(nil, function(m)
			helpers.assert_eq({ m.get_tap_action("caps_lock"), m.has_tap_dance("caps_lock"), m.claims_tap("caps_lock") },
				{ "enter", false, true })
			helpers.assert_eq({ m.get_tap_action("left_shift"), m.has_tap_dance("left_shift"), m.claims_tap("left_shift") },
				{ "copy", true, true })
			for _, id in ipairs({ "nowhere", 3 }) do
				helpers.assert_eq({ m.get_tap_action(id), m.has_tap_dance(id), m.claims_tap(id) }, { nil, false, false })
			end
			m.set_paused(true)
			helpers.assert_eq({ m.get_tap_action("left_shift"), m.has_tap_dance("left_shift"), m.claims_tap("left_shift") },
				{ nil, false, false })
		end)
	end)

	helpers.it("answers the delays: the shared one, and a key's own", function()
		session(nil, function(m)
			helpers.assert_eq({ m.global_seconds(), m.has_own_delay("caps_lock"), m.has_own_delay("nowhere"),
				m.threshold_ms(), m.lone_tap_max_ms(), m.one_shot_timeout_ms() }, { 0.2, false, false, 200, 500, 2000 })
		end)
		session(PRESET .. "[tap_hold.keys.caps_lock]\ntime_activation_seconds = 0.45\n", function(m)
			helpers.assert_eq({ m.has_own_delay("caps_lock"), m.has_own_delay("tab"), m.threshold_ms() },
				{ true, false, nil })
		end)
		session("[tap_hold]\nenabled = true\ninherit_defaults = false\n", function(m)
			helpers.assert_nil(m.threshold_ms())
		end)
	end)

	helpers.it("splits no tap from hold on a key that is switched off", function()
		session(PRESET .. "[tap_hold.keys.caps_lock]\nenabled = false\ntime_activation_seconds = 0.45\n", function(m)
			helpers.assert_eq(m.threshold_ms(), 200)
		end)
	end)
end

local function choice_cases()
	helpers.it("lists every action a tap can be set to, the engine's own included", function()
		session(nil, function(m)
			local actions = m.tap_actions()
			for _, id in ipairs({ "none", "one_shot_shift", "caps_word", "copy", "enter", "script_reload" }) do
				local listed = has(actions, id)
				helpers.assert_eq(m.is_tap_action(id), listed, id)
				helpers.assert_eq(listed, id ~= "none", id)
			end
			helpers.assert_eq({ m.is_tap_action(""), m.is_tap_action("nothing_known") }, { false, false })
		end)
	end)

	helpers.it("offers the hold choices in the shared order and writes each one way", function()
		session(nil, function(m)
			local options = m.hold_options()
			helpers.assert_eq({ options[1].kind, options[#options].kind, options[#options].id }, { "none", "layer", "nav" })
			helpers.assert_eq(m.canonical_hold("modifier", "shift+ctrl"), "ctrl+shift")
			helpers.assert_eq(m.canonical_hold("layer", "nav"), "nav")
			local id, why = m.canonical_hold("modifier", "x")
			helpers.assert_eq({ id, why }, { nil, "unknown modifier 'x' (expected ctrl, shift, alt, alt_gr, win)" })
		end)
	end)

	helpers.it("names the files in force and what was read from them", function()
		session(nil, function(m, path)
			helpers.assert_eq({ m.user_path(), m.config_path(), m.defaults_path(), m.file_enabled() },
				{ path, Config.config_path(path), Fixture.DEFAULTS, true })
			helpers.assert_eq(m.tap_dance_fields().max_count, 5)
			helpers.assert_eq(m.key_catalog()[1].id, "escape")
			helpers.assert_true(m.key_catalog() == m.configuration_snapshot().loaded.catalog)
			helpers.assert_eq(m.nav_layer(), {})
		end)
		session("[tap_hold]\nenabled = false\ninherit_defaults = true\n", function(m)
			helpers.assert_eq({ m.file_enabled(), m.feature_enabled(), m.is_enabled(), m.is_active() },
				{ false, false, true, false })
		end)
	end)

	helpers.it("can be stopped and started again", function()
		session(nil, function(m, path, hook)
			helpers.assert_eq(m._reset_for_test(), true)
			helpers.assert_eq({ m.is_initialized(), m.feature_enabled(), m.is_active(), hook.engine }, { false, nil, false })
			helpers.assert_nil(m.threshold_ms())
			write(path, PRESET)
		end)
	end)
end

helpers.describe("tap-hold manager: its keys (manager-queries)", key_cases)
helpers.describe("tap-hold manager: its choices (manager-queries)", choice_cases)
