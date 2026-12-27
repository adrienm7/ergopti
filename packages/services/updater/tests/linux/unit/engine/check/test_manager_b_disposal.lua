--- tests/unit/updater/engine/check/test_manager_b_disposal.lua

--- ==============================================================================
--- MODULE: Disposal of a Verified Archive (Linux)
--- DESCRIPTION:
--- Canceling, clearing or changing channel removes the archive once, forgets its
--- release, and never pulls it from under work that still owns it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")
local AppImage = require("tests.support.updater.manager_b_world")

local ARCHIVE = "/verified/archive"

--- A verified archive the updater owns by its path, with deletions recorded.
local function by_path(body)
	local fs = require("core.fs.adapters.file_system")
	local real, deleted = fs.delete, {}
	fs.delete = function(path) deleted[#deleted + 1] = tostring(path); return true end
	local ok, problem = pcall(World.run, {}, function(h)
		h.download()
		h.terminal(ARCHIVE)
		h.transfer.ack()
		body(h, deleted)
	end)
	fs.delete = real
	if not ok then error(problem, 0) end
end

local function other_channel(manager) return manager.get_channel() == "dev" and "main" or "dev" end

helpers.describe("archive disposal", function()
	helpers.it("(dispose-once) removes the archive once and forgets its release", function()
		for name, dispose in pairs({
			cancel = function(m) return m.cancel_update() end,
			clear = function(m) return m.clear_cached_release() end,
			channel = function(m) return m.set_channel(other_channel(m)) end,
		}) do
			by_path(function(h, deleted)
				helpers.assert_eq(dispose(h.manager), true, name)
				helpers.assert_eq(deleted, { ARCHIVE }, name)
				helpers.assert_eq(h.manager.get_state(), "idle", name)
				helpers.assert_eq(h.manager.install_release_archive(ARCHIVE, "v1.2.3"), false)
				helpers.assert_true(h.said("its archive was not verified for that release"), name)
				h.manager.cancel_update()
				h.manager.clear_cached_release()
				helpers.assert_eq(deleted, { ARCHIVE }, name .. " again")
			end)
		end
	end)

	helpers.it("(dispose-nothing) deletes no file when a channel change holds none", function()
		local fs = require("core.fs.adapters.file_system")
		local real, deletions = fs.delete, 0
		fs.delete = function() deletions = deletions + 1; return true end
		local ok, problem = pcall(World.run, {}, function(h)
			helpers.assert_eq(h.manager.set_channel(other_channel(h.manager)), true)
			helpers.assert_eq(deletions, 0)
		end)
		fs.delete = real
		if not ok then error(problem, 0) end
	end)

	helpers.it("(dispose-refused) leaves the transports alone while the file cannot be retired", function()
		World.run({}, function(h)
			h.verify()
			helpers.assert_eq(h.manager.cancel_update(), false)
			helpers.assert_eq(#h.http.cancelled, 0)
		end)
	end)

	helpers.it("(dispose-late) keeps an archive verified while the transports were canceled", function()
		World.run({}, function(h)
			local cancel = h.manager._http_client.cancel
			h.manager._http_client.cancel = function(owner)
				h.manager._http_client.cancel = cancel
				h.verify()
				return true
			end
			helpers.assert_eq(h.manager.cancel_update(), false)
			helpers.assert_eq(h.manager.get_state(), "available")
		end)
	end)
end)

helpers.describe("disposal during an install or a download", function()
	helpers.it("(dispose-swap-queued) stays installing when canceled before the swap runs", function()
		local timer = { HAS_ASYNC = true }
		function timer.after() return { armed = true } end
		function timer.cancel() return true end
		local h, m = AppImage.boot({}, { timer = timer })
		h.download()
		m.install_release_archive_async(AppImage.STAGED.path, AppImage.STAGED.tag, function() end,
			function() return true end)
		helpers.assert_eq(m.cancel_update(), true)
		helpers.assert_eq(m.get_state(), "installing")
	end)

	helpers.it("(dispose-running) clears and switches once a running AppImage download stopped", function()
		local cleared, cleared_m = AppImage.boot({ held = true })
		cleared.download()
		helpers.assert_eq(cleared_m.clear_cached_release(), true)
		helpers.assert_eq({ cleared.count("cancel"), cleared_m.get_state() }, { 1, "idle" })
		local switched, switched_m = AppImage.boot({ held = true })
		switched_m.init({ config_path = os.tmpname() })
		switched_m.stop_background_checks()
		switched.download()
		helpers.assert_eq(switched_m.set_channel(other_channel(switched_m)), true)
		helpers.assert_eq({ switched.count("cancel"), switched_m.get_state() }, { 1, "idle" })
	end)
end)
