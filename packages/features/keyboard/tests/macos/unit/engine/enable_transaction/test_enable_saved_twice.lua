--- tests/unit/keyboard/engine/enable_transaction/test_enable_saved_twice.lua

--- ==============================================================================
--- MODULE: An Enable That Saves The Switch Twice
--- DESCRIPTION:
--- With the app's own runtime and a paused script, a layout change while the
--- runtime starts makes one enable save the switch, start its rules again and
--- save once more. When the first save reached the file without completing and
--- the second is refused, the file must still end as the user had it: the switch
--- off, and never on after an enable that was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

local CONFIG = "keyboard.engine.runtime.config"
local GENERATOR = "keyboard.engine.runtime.generator"
local PATH, ROWS_PATH = "/remap/tap_hold.toml", "/remap/config.toml"
local SOURCE = "# the user's own note\n[karabiner]\nintegration_enabled = false\n\n[custom]\nkeep = 17\n"
local ROWS = "[tap_holds]\nenabled = true\n"

--- Puts two files in memory behind the adapter the bridge and its settings use.
--- @return table disk { files, unreadable, unfinished, locked }: `unfinished` makes
---   the next write of the remap file land without its lock being released, which
---   stays so while `locked`.
local function files_in_memory()
	local disk = { files = { [PATH] = SOURCE, [ROWS_PATH] = ROWS } }
	local files = require("core.fs.adapters.file_system")
	files.read_with_status = function(path)
		if disk.unreadable then return nil, "error" end
		return disk.files[path], disk.files[path] and "ok" or "absent"
	end
	files.write_if_unchanged = function(path, bytes, expected)
		if disk.files[path] ~= expected.content then return false, "changed" end
		disk.files[path] = bytes
		if path ~= PATH or not disk.unfinished then return true end
		disk.unfinished = false
		return false, "lock not released", function()
			if disk.locked then return false, "lock not released" end
			return true, nil, true
		end
	end
	package.loaded["settings.engine.paths"].get = function() return PATH end
	return disk
end

--- Gives the world the settings writer the application uses.
local function real_settings(world)
	local recorded = package.loaded[CONFIG]
	world.config.save_user_config = helpers.load_with_stubs(CONFIG).save_user_config
	package.loaded[CONFIG] = recorded
	package.loaded["settings.engine.migration.file_inverse"] = nil
end

--- Gives the bridge an admitted runtime of its own, ready when the test says so.
--- @return table waiting Callbacks of the starts still waiting.
local function own_runtime(world)
	local waiting, slot = {}, world.remap._owned
	slot.selected = function() return true end
	slot.owner = {
		admitted = function() return true end,
		status = function() return { state = "ready" } end,
		ensure_peers = function(on_ready) waiting[#waiting + 1] = on_ready; return true end,
	}
	package.loaded[GENERATOR].deploy_owned_config = function() return true, "ok" end
	return waiting
end

--- Saves the switch of one enable, then starts its rules again for a new layout.
--- @param body function Receives the world, the disk, the recorded answers and
---   `save_again`, which brings the restarted rules to their own save.
local function with_restarted_enable(body)
	World.with_world({ initially_enabled = false, layout_changes = true, paused = true }, function(world)
		local disk, calls = files_in_memory(), world.calls
		real_settings(world)
		local waiting = own_runtime(world)
		local on_done, answers = World.recorder()
		helpers.assert_eq(world.remap.set_enabled(true, on_done), true)
		world.announce_layout()
		disk.unfinished, disk.locked = true, true
		waiting[1](true)
		calls.deliver_ready()
		helpers.assert_contains(disk.files[PATH], "integration_enabled = true", "the first save must reach the file")
		calls.finish_stop(true)
		calls.timers[#calls.timers].callback()
		helpers.assert_eq(#waiting, 2, "the rules must start again within the same enable")
		helpers.assert_eq(answers, {})
		body(world, disk, answers, function()
			waiting[2](true)
			calls.deliver_ready()
		end)
	end)
end

helpers.describe("a refused enable whose first save had reached the file", function()
	--- Asserts the file waits for its lock, then is the user's again.
	local function assert_given_back(world, disk, answers)
		world.calls.finish_stop(true)
		local answered, owed = #answers, world.remap.has_pending_settings_save()
		disk.locked = false
		helpers.assert_eq(world.remap.retry_settings_recovery(), true)
		helpers.assert_eq(disk.files, { [PATH] = SOURCE, [ROWS_PATH] = ROWS }, "what the user has in the end")
		helpers.assert_eq({ answered, owed }, { 0, true }, "nobody is answered before the file is given back")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1][1], false)
		helpers.assert_eq(world.remap.get_enabled(), false)
		helpers.assert_eq(world.remap.has_pending_settings_save(), false)
	end

	helpers.it("gives it back when the second save finds it unreadable", function()
		with_restarted_enable(function(world, disk, answers, save_again)
			disk.unreadable = true
			save_again()
			disk.unreadable = false
			assert_given_back(world, disk, answers)
		end)
	end)

	helpers.it("gives it back when the second save raises", function()
		with_restarted_enable(function(world, disk, answers, save_again)
			world.config.save_user_config = function() error("disk gone") end
			save_again()
			helpers.assert_eq(world.logged("error", "disk gone"), 1)
			assert_given_back(world, disk, answers)
		end)
	end)
end)
