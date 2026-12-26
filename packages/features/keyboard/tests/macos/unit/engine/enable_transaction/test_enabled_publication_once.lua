--- tests/unit/keyboard/engine/enable_transaction/test_enabled_publication_once.lua

--- ==============================================================================
--- MODULE: The Karabiner Switch Beside The Other Settings
--- DESCRIPTION:
--- The switch and the remap settings share one file. Saving the switch carries
--- the settings in force along and happens once however often the rules restart;
--- a settings change still on its way, or still owed to the file, is settled
--- before the switch moves, and refuses it while it cannot be.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

local KEY = "left_shift"

--- Asks for the switch off and returns the bridge's answer and the caller's.
local function ask_off(world)
	local on_done, answers = World.recorder()
	return world.remap.set_enabled(false, on_done), answers
end

--- Asserts a request for the switch was refused behind the settings.
local function assert_busy(world, phase)
	local lines = world.logged("error", "refused during bulk phase '" .. phase .. "'")
	local accepted, answers = ask_off(world)
	helpers.assert_eq(accepted, false, phase)
	helpers.assert_eq(answers, { { false, "bulk-settings-busy" } }, phase)
	helpers.assert_eq(world.calls.stop, 0, phase)
	helpers.assert_eq(world.remap.get_enabled(), true, phase)
	helpers.assert_eq(world.remap.has_pending_settings_save(), true, phase)
	helpers.assert_eq(world.logged("error", "refused during bulk phase '" .. phase .. "'"), lines + 1, phase)
	world.remap.set_enabled(false, function() error("broken menu row") end)
	helpers.assert_true(world.logged("error", "set_enabled callback failed") > 0, "a raising caller is named")
end

--- Asserts the settings no longer hold the switch.
local function assert_free(world)
	local accepted, answers = ask_off(world)
	helpers.assert_eq(accepted, true)
	helpers.assert_eq(answers, {})
	helpers.assert_eq(world.calls.stop, 1)
	helpers.assert_eq(world.remap.settings_pending(), false)
end

helpers.describe("saving the Karabiner switch", function()
	helpers.it("keeps every other setting in the file", function()
		World.with_world({}, function(world)
			world.remap.set_tap_action(KEY, "escape")
			world.remap.set_sticky_timeout(1500)
			ask_off(world)
			world.calls.finish_stop(true)
			local saved = world.calls.saved_payloads[3]
			helpers.assert_eq(saved.enabled, false)
			helpers.assert_eq(saved.tap_hold_config[KEY].tap, "escape")
			helpers.assert_eq(saved.sticky_timeout_ms, 1500)
			helpers.assert_eq(world.remap.get_tap_action(KEY), "escape")
		end)
	end)

	helpers.it("releases the window shortcuts the rules needed", function()
		World.with_world({ initially_enabled = false }, function(world)
			world.remap.set_enabled(true)
			world.calls.deliver_ready()
			world.calls.deliver_resumed()
			local unbound = world.calls.unbound
			ask_off(world)
			helpers.assert_eq(world.calls.unbound, unbound, "the rules still run until the stop is proven")
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(world.calls.unbound, unbound + 4)
		end)
	end)

	helpers.it("happens once when a layout change restarts the rules of one enable", function()
		World.with_world({ initially_enabled = false, layout_changes = true }, function(world)
			local on_done, answers = World.recorder()
			local calls = world.calls
			world.remap.set_enabled(true, on_done)
			calls.deliver_ready()
			world.change_layout()
			calls.resume_callback(true, "resumed")
			calls.finish_stop(true)
			calls.timers[#calls.timers].callback()
			helpers.assert_eq(calls.build, 2, "the rules restart for the new layout")
			helpers.assert_eq(answers, {})
			calls.deliver_ready()
			calls.deliver_resumed()
			helpers.assert_eq(answers, { { true, "resumed" } })
			helpers.assert_eq(calls.saved_enabled, { true })
			helpers.assert_eq(world.remap.get_enabled(), true)
		end)
	end)
end)

helpers.describe("the Karabiner switch behind a settings change", function()
	helpers.it("waits for a refused save to give the file back", function()
		World.with_world({}, function(world)
			local file = { path = "/remap/tap_hold.toml", candidate = "NEW", source = { status = "ok", content = "OLD" } }
			world.script_saves({ { false, file } })
			helpers.assert_eq(world.remap.set_tap_action(KEY, "escape"), false)
			assert_busy(world, "rollback-persistence")
			helpers.assert_eq(world.inverse.attempts, 3, "each request takes the debt up again")
			world.inverse.restores = true
			assert_free(world)
		end)
	end)

	helpers.it("waits for a change being deployed, then for its rules to be put back", function()
		World.with_world({}, function(world)
			local deployed = {}
			world.remap.regenerate = function(on_done) deployed[#deployed + 1] = on_done; return true end
			local file = { path = "/remap/tap_hold.toml", candidate = "NEW", source = { status = "ok", content = "OLD" } }
			world.script_saves({ { true, file } })
			helpers.assert_eq(world.remap.clear_tap_hold_bindings(), true)
			assert_busy(world, "candidate-regeneration-pending")
			helpers.assert_eq(#deployed, 1, "a change on its way is left alone")
			helpers.assert_eq(world.inverse.settlements, 0, "and so is its file")
			world.inverse.restores = true
			deployed[1](false, "deploy-failed")
			helpers.assert_eq(#deployed, 2, "the previous rules are put back")
			deployed[2](false, "deploy-failed")
			local before = world.logged("error", "'rollback-regeneration'")
			world.remap.regenerate = function() return false end
			assert_busy(world, "rollback-regeneration")
			helpers.assert_eq(world.logged("error", "'rollback-regeneration'"), before + 2)
			world.remap.regenerate = function(on_done) on_done(true, "ready"); return true end
			assert_free(world)
		end)
	end)

	helpers.it("waits for a refused backup to be cleaned up", function()
		World.with_world({}, function(world)
			package.loaded["keyboard.engine.runtime.defaults"].tap_hold = { [KEY] = { "copy", "shift" } }
			local settled = false
			local files = require("core.fs.adapters.file_system")
			files.read_with_status = function(path)
				if path:find("backup", 1, true) then return nil, "absent" end
				return "[tap_holds]\n", "ok"
			end
			files.write_if_unchanged = function()
				return false, "disk full", function() return settled, nil, false end
			end
			local on_done, answers = World.recorder()
			world.remap.import_recommended_keys({ keys = { KEY }, backup_path = "/remap/backup" }, on_done)
			helpers.assert_eq(answers, { { false, "backup-refused", 1 } })
			assert_busy(world, "rollback-sibling")
			settled = true
			assert_free(world)
		end)
	end)
end)
