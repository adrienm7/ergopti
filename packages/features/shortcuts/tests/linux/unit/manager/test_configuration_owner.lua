--- tests/unit/shortcuts/manager/test_configuration_owner.lua

--- ==============================================================================
--- MODULE: Shortcut Configuration Ownership (Linux)
--- DESCRIPTION:
--- A scoped publication takes the runtime for itself: nothing else changes it
--- until the same owner releases it, and only a well formed state is applied.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")
local Manifest = require("menu.engine.manifest_reader")

local function persisted(content, body)
	Fixture.with_config(content, function(path)
		Fixture.with({ init = { persist = true, config_path = path } }, function(world, manager)
			body(world, manager, path)
		end)
	end)
end

local function state(overrides)
	local result = { enabled = true, wrap = true, caps_word_active = false, personal = {} }
	for key, value in pairs(overrides or {}) do result[key] = value end
	return result
end

helpers.describe("shortcuts manager: taking the runtime", function()
	helpers.it("needs a token and a persisted manager", function()
		persisted(nil, function(_, manager)
			helpers.assert_eq(manager.acquire_configuration("token"), false)
			helpers.assert_eq(manager.acquire_configuration(nil), false)
			helpers.assert_eq(manager.configuration_admitted(), true)
		end)
		Fixture.with(nil, function(_, manager)
			helpers.assert_eq(manager.acquire_configuration({}), false)
			helpers.assert_eq(manager.configuration_admitted(), true)
		end)
	end)

	helpers.it("belongs to one token until that token releases it", function()
		persisted(nil, function(_, manager)
			local owner, epoch = {}, manager.wrap_selection_epoch()
			helpers.assert_eq(manager.release_configuration(owner), false)
			helpers.assert_eq(manager.acquire_configuration(owner), true)
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch + 1)
			helpers.assert_eq(manager.configuration_admitted(), false)
			helpers.assert_eq(manager.acquire_configuration({}), false)
			helpers.assert_eq(manager.release_configuration({}), false)
			helpers.assert_eq(manager.release_configuration(nil), false)
			helpers.assert_eq(manager.configuration_admitted(), false)
			helpers.assert_eq(manager.release_configuration(owner), true)
			helpers.assert_eq(manager.configuration_admitted(), true)
		end)
	end)

	helpers.it("refuses every change while held", function()
		persisted("[shortcuts]\nenabled = true\nwrap_text_if_selected = true\n", function(world, manager, path)
			helpers.assert_eq(manager.acquire_configuration({}), true)
			local epoch = manager.wrap_selection_epoch()
			world.logs[1] = nil
			for index = #world.logs, 1, -1 do world.logs[index] = nil end
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.set_wrap_on_type_enabled(false), false)
			helpers.assert_eq(manager.set_personal_switch("part", true), false)
			local committed, reason = manager.commit_wrap_choices(function() return true end)
			helpers.assert_eq(committed, false)
			helpers.assert_eq(reason, "configuration_busy")
			helpers.assert_eq(manager.init({ persist = false, enabled = false, config_path = path }), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_eq(manager.is_wrap_on_type_enabled(), true)
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch)
			helpers.assert_eq(world.logs, {})
		end)
	end)
end)

helpers.describe("shortcuts manager: the state its holder reads and applies", function()
	helpers.it("snapshots and applies only for its owner", function()
		persisted("[shortcuts]\nenabled = true\nwrap_text_if_selected = false\n[shortcuts.personal]\na = true\n",
			function(_, manager)
				local owner = {}
				helpers.assert_nil(manager.configuration_snapshot(owner))
				helpers.assert_eq(manager.apply_configuration(owner, state()), false)
				manager.acquire_configuration(owner)
				helpers.assert_nil(manager.configuration_snapshot({}))
				helpers.assert_eq(manager.configuration_snapshot(owner),
					{ enabled = true, wrap = false, caps_word_active = false, personal = { a = true } })
				helpers.assert_eq(manager.apply_configuration({}, state()), false)
				helpers.assert_eq(manager.apply_configuration(owner, "state"), false)
				for _, key in ipairs({ "enabled", "wrap", "caps_word_active" }) do
					helpers.assert_eq(manager.apply_configuration(owner, state({ [key] = "no" })), false)
				end
				helpers.assert_eq(manager.apply_configuration(owner, state({ personal = "all" })), false)
				helpers.assert_eq(manager.apply_configuration(owner, state({ personal = { [1] = true } })), false)
				helpers.assert_eq(manager.is_wrap_on_type_enabled(), false)
				local epoch = manager.wrap_selection_epoch()
				helpers.assert_eq(manager.apply_configuration(owner, state({ enabled = false, personal = { b = false } })), true)
				helpers.assert_eq(manager.wrap_selection_epoch(), epoch + 1)
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(manager.is_wrap_on_type_enabled(), true)
				helpers.assert_eq(manager.personal_switches(), { b = false })
			end)
	end)

	helpers.it("ends CapsWord only for a state with it off, and never starts it", function()
		persisted(nil, function(world, manager)
			local owner = {}
			manager.toggle_caps_word()
			manager.acquire_configuration(owner)
			helpers.assert_eq(manager.configuration_snapshot(owner).caps_word_active, true)
			helpers.assert_eq(manager.apply_configuration(owner, state({ caps_word_active = true })), true)
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(manager.apply_configuration(owner, state()), true)
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_true(world.logged("info", "OFF (shortcut configuration applied)."))
			helpers.assert_eq(manager.apply_configuration(owner, state({ caps_word_active = true })), true)
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_eq(world.hook.locks, 1)
		end)
	end)

	helpers.it("resolves a candidate from a decoded configuration", function()
		Fixture.with(nil, function(_, manager)
			helpers.assert_eq(manager.configuration_candidate({}), {
				enabled = Manifest.default_for("shortcuts.enabled"),
				wrap = Manifest.default_for("shortcuts.wrap_text_if_selected"),
				caps_word_active = false, personal = {} })
			helpers.assert_eq(manager.configuration_candidate({ shortcuts = { enabled = false,
				wrap_text_if_selected = false, personal = { a = true } } }),
				{ enabled = false, wrap = false, caps_word_active = false, personal = { a = true } })
			for _, document in ipairs({ { shortcuts = "x" }, { shortcuts = { enabled = 1 } },
				{ shortcuts = { wrap_text_if_selected = 1 } }, { shortcuts = { personal = { a = 1 } } } }) do
				helpers.assert_true(not pcall(manager.configuration_candidate, document))
			end
		end)
	end)
end)
