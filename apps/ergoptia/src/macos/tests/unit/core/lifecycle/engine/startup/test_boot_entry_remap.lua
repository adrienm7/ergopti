--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_remap.lua

--- ==============================================================================
--- MODULE: Boot Remap Wiring Tests
--- DESCRIPTION:
--- The sources and presenters the entry point gives the remap engine: what each
--- answers at the next deploy, and which refusals only cost a dialog.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local ENGINE = "keyboard.engine"
local PREFERENCES = "settings.engine.preferences.preferences"
local EMULATION = "layouts.engine.registry.emulation"
local BOOT = "core.logger.engine.boot_profiler"

--- Boots with an engine that keeps every source and presenter it is given.
local function wired(extra, modules)
	local given = {}
	local engine = {
		get_enabled = function() return given.enabled == true end,
		virtual_keyboard_form = function() return "iso" end,
		init = function(adapter)
			given.file_system = adapter
			return true
		end,
	}
	for _, name in ipairs({ "set_script_chords_source", "set_game_apps_source", "set_caps_lock_level_source",
		"set_virtual_keyboard_source", "set_approval_presenter", "set_legacy_cleanup_presenter" }) do
		engine[name] = function(value)
			given[name] = value
			return true
		end
	end
	for key, value in pairs(extra or {}) do engine[key] = value end
	modules = modules or {}
	modules[ENGINE] = engine
	return World.booted({ modules = modules }), given
end

helpers.describe("remap engine wiring", function()
	helpers.it("gives it the script chords, the games and the Caps Lock level", function()
		local relay
		local world, given = wired(nil, { [EMULATION] = {
			caps_lock_level = function() return 3 end,
			set_caps_lock_relay = function(ports) relay = ports end,
		} })
		helpers.assert_true(given.file_system == world.loaded["core.fs.adapters.file_system"])
		helpers.assert_true(given.set_script_chords_source == world.loaded["shortcuts.engine"].karabiner_script_chords)
		helpers.assert_true(given.set_game_apps_source
			== world.loaded["hotstrings.engine.expander.game_chat_mode"].listed_games)
		helpers.assert_eq(given.set_caps_lock_level_source(), 3)
		helpers.assert_eq(relay.relayed(), false)
		world.journal = {}
		relay.changed()
		helpers.assert_eq(world:called(ENGINE .. ".regenerate"), false, "integration off")
		given.enabled = true
		helpers.assert_eq(relay.relayed(), true)
		relay.changed()
		helpers.assert_true(world:called(ENGINE .. ".regenerate"))
	end)

	helpers.it("reads the virtual keyboard choice from the file at every deploy", function()
		local choice = nil
		local world, given = wired(nil, { [PREFERENCES] = {
			load = function() return {} end,
			current_view = function() return { layout_virtual_keyboard = choice } end,
		} })
		helpers.assert_eq(given.set_virtual_keyboard_source(), "default:virtual_keyboard")
		choice = "jis"
		helpers.assert_eq(given.set_virtual_keyboard_source(), "jis")
		local read = world:calls(PREFERENCES .. ".current_view")[1]
		helpers.assert_eq(read[1], "/cfg/ConfigTomlPath/")
		helpers.assert_eq(read[2], true, "read only")
	end)

	for _, case in ipairs({
		{ reason = "syntax", path = "layout.x", said = "(syntax at layout.x)" },
		{ reason = "missing", said = "(missing)" },
	}) do
		helpers.it("refuses the deploy of an unreadable configuration (" .. case.reason .. ")", function()
			local _, given = wired(nil, { [PREFERENCES] = {
				load = function() return {} end,
				current_view = function() return nil, nil, case.reason, case.path end,
			} })
			local ok, err = pcall(given.set_virtual_keyboard_source)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), case.said)
		end)
	end

	helpers.it("opens the Login Items steps and the old-rule cleanup on request", function()
		local world, given = wired()
		given.set_approval_presenter()
		given.set_legacy_cleanup_presenter()
		helpers.assert_true(world:calls("onboarding.ui.permission_dialog.login_items_guide.offer")[1][1]
			== world.loaded[ENGINE])
		helpers.assert_true(world:calls("keyboard.ui.legacy_rules_cleanup.offer")[1][1]
			== world.loaded[ENGINE])
		helpers.assert_eq(world:logged("error", "unavailable"), nil)
	end)
end)

helpers.describe("remap engine dialogs and deploys", function()
	for _, presenter in ipairs({
		{ port = "set_approval_presenter", said = "Login Items steps unavailable" },
		{ port = "set_legacy_cleanup_presenter", said = "Legacy-rule cleanup dialog unavailable" },
	}) do
		for _, answer in ipairs({ { fn = function() return false end, said = "false" },
			{ fn = function() error("no port") end, said = "no port" } }) do
			helpers.it("boots on when " .. presenter.port .. " answers " .. answer.said, function()
				local world = wired({ [presenter.port] = answer.fn })
				local line = world:logged("error", presenter.said)
				helpers.assert_contains(line, answer.said)
				helpers.assert_true(world:called("menu.ui.start"))
			end)
		end
	end

	helpers.it("redeploys on a gate change only after boot, with the integration on", function()
		local world, given = wired()
		helpers.assert_eq(world.gate_listener.name, "remap_rules")
		world.journal = {}
		world.gate_listener.fn()
		helpers.assert_eq(world:called(ENGINE .. ".regenerate"), false)
		given.enabled = true
		world.gate_listener.fn()
		helpers.assert_true(world:called(ENGINE .. ".regenerate"))
		local early, held = wired(nil, { [BOOT] = { is_complete = function() return false end } })
		held.enabled = true
		early.journal = {}
		early.gate_listener.fn()
		helpers.assert_eq(early:called(ENGINE .. ".regenerate"), false)
	end)

	helpers.it("deploys once when the boot completes with the integration on", function()
		local off = wired()
		helpers.assert_eq(off:called(ENGINE .. ".regenerate"), false)
		local on = wired({ get_enabled = function() return true end })
		helpers.assert_true(on:position("core.fs.adapters.storage.set") < on:position(ENGINE .. ".regenerate"))
		helpers.assert_true(on:logged("info", "triggering Karabiner async deploy") ~= nil)
		local without = wired({ get_enabled = function() return true end, regenerate = World.ABSENT })
		helpers.assert_eq(without:logged("info", "triggering Karabiner async deploy"), nil)
		local silent = wired({ get_enabled = World.ABSENT })
		helpers.assert_eq(silent:called(ENGINE .. ".regenerate"), false)
	end)

	helpers.it("gives the keyboard geometry the deployed keyboard form", function()
		local world = wired()
		local form = world:calls("platform.input.keyboard_geometry.set_virtual_form_source")[1][1]
		helpers.assert_eq(form(), "iso")
	end)

	helpers.it("flushes the pending ready notification after boot", function()
		local LIFECYCLE = "keyboard.adapters.karabiner.ke_lifecycle"
		local world = wired()
		helpers.assert_true(world:called(LIFECYCLE .. ".flush_pending_ready_notification"))
		local without = World.booted({ modules = { [LIFECYCLE] = { HS_BOOT_READY_SETTING_KEY = "boot_ready",
			flush_pending_ready_notification = World.ABSENT } } })
		helpers.assert_true(without.ok)
	end)
end)
