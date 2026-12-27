--- tests/unit/keyboard/engine/enable_transaction/test_enable_file_recovery.lua

--- ==============================================================================
--- MODULE: Giving The Settings File Back After A Failed Enable
--- DESCRIPTION:
--- A failed enable that wrote the settings file owes it its previous content. It
--- first proves its generation stopped, then restores the file, and answers its
--- callers only when both are done. A stop or a restore that fails keeps the
--- debt, and the next request, retry or quit takes it up again.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

--- The receipt of a save that replaced OFF with ON.
local function receipt()
	return { path = "/remap/tap_hold.toml", candidate = "ON", source = { status = "ok", content = "OFF" } }
end

--- Enables the bridge up to the save of the choice, its rules not running yet.
--- @param saves table Saves of the enable, as World.script_saves takes them.
--- @param body function Receives the world and the recorded answers.
local function with_saved_enable(saves, body)
	World.with_world({ initially_enabled = false, layout_changes = true }, function(world)
		world.script_saves(saves)
		local on_done, answers = World.recorder()
		helpers.assert_eq(world.remap.set_enabled(true, on_done), true)
		world.calls.deliver_ready()
		helpers.assert_eq(world.remap.get_enabled(), true)
		world.calls.lease_phase = "active"
		body(world, answers)
	end)
end

--- Asserts the debt is held: switch off, nobody answered, a save still owed.
local function assert_owed(world, answers, label)
	helpers.assert_eq(world.remap.get_enabled(), false, label)
	helpers.assert_eq(world.remap.has_pending_settings_save(), true, label)
	helpers.assert_eq(answers, {}, label)
end

helpers.describe("a failed enable that wrote the settings file", function()
	helpers.it("restores the exact file it replaced, after the stop, then answers", function()
		local file = receipt()
		with_saved_enable({ { true, file } }, function(world, answers)
			world.calls.resume_callback(false, "resume-lost")
			helpers.assert_eq(world.calls.stop, 1)
			helpers.assert_eq(world.calls.stop_reasons[#world.calls.stop_reasons], "integration_enable_failed")
			helpers.assert_eq(world.inverse.attempts, 0, "the stop comes first")
			assert_owed(world, answers)
			world.change_layout()
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(world.inverse.attempts, 1)
			helpers.assert_true(rawequal(world.inverse.file, file))
			assert_owed(world, answers, "the restore was refused")
			helpers.assert_eq(world.layout_replays(), 0)
			world.calls.stop_callback(true, "stopped again")
			world.calls.stop_callback(false, "revoker-lost")
			helpers.assert_eq(world.inverse.attempts, 1, "one stop has one answer")
			helpers.assert_eq(world.logged("error", "STOPPED was not proven"), 0)
			helpers.assert_eq(world.logged("error", "could not be persisted"), 0)
			world.inverse.restores = true
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			helpers.assert_eq(world.saved, { true }, "the file is restored, not written off again")
			helpers.assert_eq(world.calls.stop, 1)
			helpers.assert_eq(world.layout_replays(), 1)
		end)
	end)

	helpers.it("asks for the stop again when it was not proven, and ignores the old answer", function()
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			world.inverse.restores = true
			world.calls.resume_callback(false, "resume-lost")
			local first_stop = world.calls.stop_callback
			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(world.calls.stop, 1, "one stop at a time")
			first_stop(false, "revoker-lost")
			helpers.assert_eq(world.calls.stop, 1, "a refused stop is not asked again by itself")
			helpers.assert_eq(world.inverse.attempts, 0)
			assert_owed(world, answers)

			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(world.calls.stop, 2)
			first_stop(true, "late")
			helpers.assert_eq(world.inverse.attempts, 0)
			assert_owed(world, answers)
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)

	helpers.it("a raising or refused stop keeps the debt, and a later one settles it at once", function()
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			world.inverse.restores = true
			world.lease.stop = function() error("controller lost") end
			world.calls.resume_callback(false, "resume-lost")
			assert_owed(world, answers)
			helpers.assert_eq(world.logged("error", "STOPPED was not proven: stop-raised"), 1)
			world.lease.stop = function() return false end
			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(world.logged("error", "STOPPED was not proven: stop-request-rejected"), 1)
			assert_owed(world, answers)
			world.lease.stop = function(_, on_done) on_done(true, "stopped"); return false end
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(world.logged("error", "STOPPED was not proven"), 2, "an answered stop is not refused too")
		end)
	end)
end)

helpers.describe("another request during an enable that wrote the settings file", function()
	helpers.it("another request to enable takes the debt up again and shares the answer", function()
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			world.calls.resume_callback(false, "resume-lost")
			world.calls.stop_callback(true, "stopped")
			world.inverse.restores = true
			local on_done, joined = World.recorder()
			helpers.assert_eq(world.remap.set_enabled(true, on_done), true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(joined, { { false, "resume-lost" } })
			helpers.assert_eq(world.calls.start_paused, 1, "it starts no enable of its own")
		end)
	end)

	helpers.it("is not taken up while the enable still runs", function()
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			helpers.assert_eq(world.remap.set_enabled(true), true)
			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(world.calls.stop, 0)
			helpers.assert_eq(world.remap.get_enabled(), true)
			world.calls.resume_callback(true, "resumed")
			helpers.assert_eq(answers, { { true, "resumed" } })
			helpers.assert_eq(world.inverse.attempts, 0)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)
end)

helpers.describe("a quit during an enable that wrote the settings file", function()
	helpers.it("waits for the stop and the restore, then lets the quit through", function()
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			local quit, quit_answers = World.recorder()
			helpers.assert_eq(world.remap.revoke("quit", quit), false)
			helpers.assert_eq(quit_answers, { { false, "enabled-publication-recovery-pending" } })
			helpers.assert_eq(world.calls.stop_reasons, { "integration_enable_failed" })
			assert_owed(world, answers)
			helpers.assert_eq(world.remap.is_running(), true, "a refused quit leaves the bridge alive")
			helpers.assert_eq(world.remap.revoke("quit"), false)
			helpers.assert_eq(world.calls.stop, 1)
			world.inverse.restores = true
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(answers, { { false, "lease-revocation-requested" } })
			helpers.assert_eq(world.logged("error", "activation failed: lease-revocation-requested"), 1)
			helpers.assert_eq(world.remap.revoke("quit"), true)
		end)
	end)

	helpers.it("only restores the file once the stop is proven", function()
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			world.calls.resume_callback(false, "resume-lost")
			world.calls.stop_callback(true, "stopped")
			assert_owed(world, answers)
			local stops = world.calls.stop
			world.inverse.restores = true
			helpers.assert_eq(world.remap.revoke("quit"), true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(world.calls.stop, stops + 1, "the quit's own stop, and no other")
		end)
	end)

	helpers.it("goes through at once when both settle at once", function()
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			world.inverse.restores = true
			world.lease.stop = function(reason, on_done)
				world.calls.stop_reasons[#world.calls.stop_reasons + 1] = reason
				on_done(true, "stopped")
				return true
			end
			helpers.assert_eq(world.remap.revoke("quit"), true)
			helpers.assert_eq(answers, { { false, "lease-revocation-requested" } })
			helpers.assert_eq(world.calls.stop_reasons, { "integration_enable_failed", "quit" })
			helpers.assert_eq(world.remap.is_running(), false)
		end)
	end)
end)

--- An in-memory settings file behind the shared classified writer.
local function with_disk(world, content)
	local files = require("core.fs.adapters.file_system")
	local disk = { content = content, accepts = true }
	files.read_with_status = function() return disk.content, disk.content and "ok" or "absent" end
	files.write_if_unchanged = function(_, bytes, expected)
		disk.writes = (disk.writes or 0) + 1
		if not disk.accepts or disk.content ~= expected.content then return false, "refused", disk.cleanup end
		disk.content = bytes
		return true
	end
	world.disk = disk
	return disk
end

--- The receipt of the second save, which writes OFF over ON.
local function compensation()
	return { path = "/remap/tap_hold.toml", candidate = "OFF", source = { status = "ok", content = "ON" } }
end

helpers.describe("a failed enable whose first save kept no receipt", function()
	helpers.it("verifies the switch it wrote off, and never writes ON back", function()
		with_saved_enable({ { true }, { true, compensation() } }, function(world, answers)
			local disk = with_disk(world, "SOMETHING ELSE")
			world.calls.resume_callback(false, "resume-lost")
			helpers.assert_eq(world.saved, { true, false })
			world.calls.stop_callback(true, "stopped")
			assert_owed(world, answers, "the file does not hold what was written")
			disk.content = "OFF"
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_nil(disk.writes)
			helpers.assert_eq(world.inverse.attempts, 0)
		end)
	end)

	helpers.it("writes the switch off itself when that save did not publish", function()
		with_saved_enable({ { true }, { false, compensation() } }, function(world, answers)
			local disk = with_disk(world, "ON")
			disk.accepts = false
			world.calls.resume_callback(false, "resume-lost")
			world.calls.stop_callback(true, "stopped")
			assert_owed(world, answers)
			helpers.assert_eq(disk.content, "ON")
			disk.accepts = true
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			helpers.assert_eq(disk.content, "OFF")
			helpers.assert_eq(disk.writes, 2)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
			helpers.assert_eq(world.inverse.attempts, 0)
		end)
	end)

	helpers.it("settles the save's own native cleanup before anything else", function()
		for _, published in ipairs({ true, false }) do
			local file = compensation()
			local cleanup = { settled = false, calls = 0 }
			file.publication_cleanup = function()
				cleanup.calls = cleanup.calls + 1
				return cleanup.settled, nil, published
			end
			with_saved_enable({ { true }, { false, file } }, function(world, answers)
				local disk = with_disk(world, published and "OFF" or "ON")
				world.calls.resume_callback(false, "resume-lost")
				world.calls.stop_callback(true, "stopped")
				helpers.assert_eq(cleanup.calls, 1)
				assert_owed(world, answers)
				helpers.assert_nil(disk.writes, "nothing is written over an unsettled save")
				cleanup.settled = true
				helpers.assert_eq(world.remap.retry_settings_recovery(), true)
				helpers.assert_eq(disk.content, "OFF")
				helpers.assert_eq(disk.writes, not published and 1 or nil)
				helpers.assert_eq(answers, { { false, "resume-lost" } })
			end)
		end
	end)
end)

helpers.describe("the switch written off by the bridge itself", function()
	helpers.it("is not written twice when the file reads otherwise at first", function()
		with_saved_enable({ { true }, { false, compensation() } }, function(world, answers)
			local disk = with_disk(world, "ON")
			world.calls.resume_callback(false, "resume-lost")
			local files = require("core.fs.adapters.file_system")
			local read = files.read_with_status
			files.read_with_status = function()
				if disk.writes then return nil, "error" end
				return read()
			end
			world.calls.stop_callback(true, "stopped")
			helpers.assert_eq(disk.writes, 1)
			assert_owed(world, answers, "the write could not be verified")
			files.read_with_status = read
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			helpers.assert_eq(disk.writes, 1)
			helpers.assert_eq(answers, { { false, "resume-lost" } })
		end)
	end)

	helpers.it("settles what a refused write left behind before it writes again", function()
		with_saved_enable({ { true }, { false, compensation() } }, function(world, answers)
			local disk = with_disk(world, "ON")
			local settled = false
			disk.accepts = false
			disk.cleanup = function() return settled, nil, false end
			world.calls.resume_callback(false, "resume-lost")
			world.calls.stop_callback(true, "stopped")
			disk.accepts = true
			helpers.assert_eq(world.remap.retry_settings_recovery(), false)
			helpers.assert_eq(disk.content, "ON")
			assert_owed(world, answers)
			settled = true
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			helpers.assert_eq(disk.content, "OFF")
		end)
	end)
end)

helpers.describe("a quit while the rules of an enable restart for a new layout", function()
	--- Enables the bridge, then changes the layout so that its rules start again.
	local function with_restarting_enable(body)
		with_saved_enable({ { true, receipt() } }, function(world, answers)
			local calls = world.calls
			calls.lease_phase = "resuming"
			world.change_layout()
			calls.resume_callback(true, "resumed")
			calls.finish_stop(true)
			calls.timers[#calls.timers].callback()
			helpers.assert_eq(calls.start_paused, 2, "the reproduction must restart the rules")
			body(world, answers, calls)
		end)
	end

	helpers.it("never saves the switch on again from the restart it cut short", function()
		for _, settles_at_once in ipairs({ false, true }) do
			with_restarting_enable(function(world, answers, calls)
				local bridge = package.loaded["metrics.adapters.kc_bridge"]
				local refresh = bridge.refresh_managed_set
				if settles_at_once then
					world.inverse.restores = true
					world.lease.stop = function(_, on_done) on_done(true, "stopped"); return true end
				end
				bridge.refresh_managed_set = function(...)
					world.remap.revoke("quit")
					return refresh(...)
				end
				local resumes = calls.resume_prepared
				calls.deliver_ready()
				helpers.assert_eq(world.saved, { true })
				helpers.assert_eq(world.remap.get_enabled(), false)
				helpers.assert_eq(calls.resume_prepared, resumes, "the rules do not start")
				helpers.assert_eq(world.logged("error", "pre-RESUME commit failed: stale-enable-transaction"), 1)
				helpers.assert_eq(#answers, settles_at_once and 1 or 0)
			end)
		end
	end)

	helpers.it("lets a late start of those rules do nothing", function()
		with_restarting_enable(function(world, answers, calls)
			helpers.assert_eq(world.remap.revoke("quit"), false)
			world.inverse.restores = true
			calls.finish_stop(true)
			helpers.assert_eq(answers, { { false, "lease-revocation-requested" } })
			local starts = calls.lease_bound_starts
			calls.deliver_ready()
			helpers.assert_eq(calls.lease_bound_starts, starts)
			helpers.assert_eq(#answers, 1)
		end)
	end)
end)
