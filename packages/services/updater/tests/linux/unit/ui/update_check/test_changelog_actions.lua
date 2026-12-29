--- tests/unit/updater/ui/update_check/test_changelog_actions.lua

--- ==============================================================================
--- MODULE: Versions Window Action Tests
--- DESCRIPTION:
--- Subscriptions, repository links, install requests, the waiting restart and
--- the restore of a configuration backup.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.changelog_world")

local REPO = "https://github.com/adrienm7/ergopti"

helpers.describe("versions window subscription", function()
	helpers.it("commits through the updater and rebuilds the menu", function()
		World.with(function(world)
			local answer = world.send({ action = "set_channel", channel = "main" })
			helpers.assert_eq(answer, { action = "channel_changed", channel = "main", ok = true })
			helpers.assert_eq(world.sets, { "main" })
			helpers.assert_eq(#world.config_changes, 1)
			helpers.assert_true(world.logged("info", "Subscription to 'main' committed (subscribed=main).") ~= nil)
			helpers.assert_eq(world.bridge.subscribe("dev", nil).ok, true)
			helpers.assert_eq(world.bridge.subscribe("main", {}).ok, true)
		end)
	end)

	helpers.it("answers the channel held after a refusal", function()
		for _, refusal in ipairs({ function() return false end, function() return "yes" end }) do
			World.with(function(world)
				world.on_set = refusal
				local answer = world.bridge.subscribe("main", world.daemon)
				helpers.assert_eq(answer, { action = "channel_changed", channel = "dev", ok = false })
				helpers.assert_eq(#world.config_changes, 0)
				helpers.assert_true(world.logged("info", "Subscription to 'main' refused (subscribed=dev).") ~= nil)
				helpers.assert_nil(world.logged("error", "raised"))
			end)
		end
		World.with(function(world)
			world.on_set = function() error("disk", 0) end
			helpers.assert_eq(world.bridge.subscribe("main", world.daemon).ok, false)
			helpers.assert_true(world.logged("error", "The updater raised while changing the channel: disk.") ~= nil)
		end)
	end)

	helpers.it("asks the updater nothing for an unknown channel", function()
		World.with(function(world)
			local answer = world.bridge.subscribe("nightly", world.daemon)
			helpers.assert_eq(answer, { action = "channel_changed", channel = "dev", ok = false })
			helpers.assert_eq(#world.sets, 0)
			helpers.assert_true(world.logged("error",
				"Refused a subscription to a channel outside the registry.") ~= nil)
			package.loaded["updater.engine.manager"] = false
			local preload = package.preload["updater.engine.manager"]
			package.loaded["updater.engine.manager"] = "none"
			answer = world.bridge.subscribe("main", world.daemon)
			package.preload["updater.engine.manager"] = preload
			helpers.assert_eq(answer, { action = "channel_changed", ok = false })
		end)
	end)

	helpers.it("logs a menu that cannot follow", function()
		World.with(function(world)
			world.daemon.on_config_changed = function() error("tray", 0) end
			helpers.assert_eq(world.bridge.subscribe("main", world.daemon).ok, true)
			helpers.assert_true(world.logged("error", "The menu could not follow the new channel: tray.") ~= nil)
		end)
		World.with(function(world)
			world.bridge.subscribe("main", world.daemon)
			helpers.assert_nil(world.logged("error", "menu could not follow"))
		end)
	end)

	helpers.it("pushes a menu choice to the open page", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.push_subscribed_channel("main"), true)
			helpers.assert_eq(world.last().payload, { action = "channel_changed", channel = "main", ok = true })
			world.eval_answer = false
			helpers.assert_eq(world.bridge.push_subscribed_channel("main"), false)
			helpers.assert_eq(world.bridge.push_subscribed_channel("nightly"), false)
			helpers.assert_eq(#world.pushes, 2)
			helpers.assert_true(world.logged("error", "Refused to push a subscription outside the registry.") ~= nil)
		end)
	end)
end)

helpers.describe("versions window links", function()
	helpers.it("opens a repository link with xdg-open", function()
		World.with(function(world)
			local url = REPO .. "/pull/2"
			helpers.assert_eq(world.send({ action = "open_url", url = url }), { action = "open_url", opened = true })
			helpers.assert_eq(world.commands, { "/bin/xdg-open '" .. url .. "' >/dev/null 2>&1 &" })
			helpers.assert_true(world.logged("info", "Opened changelog release URL.") ~= nil)
		end)
	end)

	helpers.it("says why a link was not opened", function()
		World.with(function(world)
			helpers.assert_eq(world.send({ action = "open_url", url = "https://example.invalid/" }),
				{ action = "open_url", opened = false, error = "Release URL refused." })
			helpers.assert_true(world.logged("error", "Changelog rejected a non-repository URL.") ~= nil)
			world.xdg = false
			helpers.assert_eq(world.send({ action = "open_url", url = REPO }),
				{ action = "open_url", opened = false, error = "xdg-open is unavailable." })
			helpers.assert_true(world.logged("error", "the release URL cannot be opened") ~= nil)
			helpers.assert_eq(#world.commands, 0)
			world.xdg, world.run_answer = true, false
			helpers.assert_eq(world.send({ action = "open_url", url = REPO }),
				{ action = "open_url", opened = false, error = "Release URL could not be opened." })
			helpers.assert_true(world.logged("error", "The changelog release URL could not be opened.") ~= nil)
		end)
	end)

	helpers.it("allows no address while the repository is unknown", function()
		World.with(function(world)
			local name = "core.text.engine.toml_codec.writer"
			local restore = helpers.keep_loaded({ name })
			package.loaded[name] = { read_classified = function() return nil, "missing" end }
			local answer = world.send({ action = "open_url", url = REPO })
			restore()
			helpers.assert_eq(answer.error, "Release URL refused.")
			helpers.assert_true(world.logged("error",
				"Repository unknown, no URL is allowed: shared updater defaults are unreadable.") ~= nil)
		end)
	end)
end)

helpers.describe("versions window install requests", function()
	local function listed(world)
		world.send("ready")
		world.respond(200, World.list("v1.0.0"))
	end

	helpers.it("refuses an install before any list, naming a busy session", function()
		World.with(function(world)
			helpers.assert_eq(world.send({ action = "install_release", tag = "v1" }),
				{ action = "install_progress", tag = "v1", phase = "failed",
					reason_key = "changelog_window.install_error_unknown_release" })
			world.send({ action = "restore_backup" })
			world.busy = true
			helpers.assert_eq(world.send({ action = "install_release", tag = "v1" }).reason_key,
				"changelog_window.install_error_busy")
			helpers.assert_eq(#world.installed, 0)
		end)
	end)

	helpers.it("hands a listed release to one install session", function()
		World.with(function(world)
			listed(world)
			helpers.assert_nil(world.send({ action = "install_release", tag = "v1.0.0", channel = "dev" }))
			helpers.assert_nil(world.send({ action = "install_release", tag = "v2", channel = "main" }))
			helpers.assert_eq(world.installed, { { tag = "v1.0.0", channel = "dev" }, { tag = "v2", channel = "main" } })
			helpers.assert_eq(#world.created, 1)
		end)
	end)

	helpers.it("passes the waiting restart and failure buttons to that session", function()
		World.with(function(world)
			helpers.assert_nil(world.send({ action = "complete_install_restart" }))
			helpers.assert_nil(world.send({ action = "install_failure_action" }))
			helpers.assert_eq(world.bridge.complete_pending_install(), false)
			helpers.assert_nil(world.bridge.pending_install())
			helpers.assert_eq(#world.created, 0)
			listed(world)
			world.send({ action = "install_release", tag = "v1.0.0" })
			world.send({ action = "complete_install_restart" })
			helpers.assert_eq(world.restarts, 1)
			world.send({ action = "install_failure_action", operation = "op", epoch = 4, id = "retry" })
			helpers.assert_eq(world.actions, { { "op", 4, "retry" } })
			world.pending = { tag = "v1.0.0" }
			helpers.assert_eq(world.bridge.pending_install(), world.pending)
			helpers.assert_eq(world.bridge.complete_pending_install(), true)
			world.restart_answer = "yes"
			helpers.assert_eq(world.bridge.complete_pending_install(), false)
		end)
	end)

	helpers.it("tells the tray when the waiting release changes", function()
		World.with(function(world)
			helpers.assert_eq(pcall(world.bridge.set_pending_install_observer, "redraw"), false)
			local told = 0
			listed(world)
			world.send({ action = "install_release", tag = "v1.0.0" })
			world.ports.pending_changed()
			world.bridge.set_pending_install_observer(function() told = told + 1 end)
			world.ports.pending_changed()
			helpers.assert_eq(told, 1)
		end)
	end)
end)

helpers.describe("versions window restore", function()
	local function restore_over(world, restored, reason, pre)
		world.backup = { restore = function(id)
			world.restored_id = id
			return restored, reason, pre
		end, latest = function() return nil end }
		return world.send({ action = "restore_backup", id = "backup-1" })
	end

	helpers.it("restores, restarts on it and names the safety copy", function()
		World.with(function(world)
			helpers.assert_eq(restore_over(world, true, nil, { path = "/b/pre" }),
				{ action = "restore_progress", phase = "restored", backup_path = "/b/pre" })
			helpers.assert_eq(world.restored_id, "backup-1")
			helpers.assert_eq(world.daemon_restarts, { "configuration restored" })
			helpers.assert_eq(world.pushes[1].payload, { action = "restore_progress", phase = "restoring" })
			helpers.assert_eq(restore_over(world, true), { action = "restore_progress", phase = "restored" })
		end)
	end)

	helpers.it("names each failure and keeps the safety copy", function()
		for reason, key in pairs({ missing = "restore_error_missing", backup = "restore_error_backup",
			write = "restore_error_unexpected" }) do
			World.with(function(world)
				helpers.assert_eq(restore_over(world, false, reason, { path = "/b/pre" }),
					{ action = "restore_progress", phase = "failed", reason_key = "changelog_window." .. key,
						backup_path = "/b/pre" })
				helpers.assert_eq(#world.daemon_restarts, 0)
				helpers.assert_nil(restore_over(world, false, reason).backup_path)
			end)
		end
		World.with(function(world)
			helpers.assert_eq(world.send({ action = "restore_backup", id = "b" }), { action = "restore_progress",
				phase = "failed", reason_key = "changelog_window.restore_error_backup" })
			helpers.assert_eq(#world.pushes, 0)
		end)
	end)

	helpers.it("promises no restart the daemon did not accept", function()
		for _, restart in ipairs({ false, function() return false end, function() return "yes" end,
			function() error("busy", 0) end }) do
			World.with(function(world)
				world.daemon.restart = restart or nil
				helpers.assert_eq(restore_over(world, true, nil, { path = "/b/pre" }),
					{ action = "restore_progress", phase = "failed", backup_path = "/b/pre",
						reason_key = "changelog_window.restore_error_unexpected" })
				helpers.assert_true(world.logged("error",
					"The configuration is restored but the daemon could not restart on it: ") ~= nil)
			end)
		end
	end)

	helpers.it("waits while an installation runs", function()
		World.with(function(world)
			world.busy = true
			helpers.assert_eq(restore_over(world, true), { action = "restore_progress", phase = "failed",
				reason_key = "changelog_window.restore_error_unexpected" })
			helpers.assert_nil(world.restored_id)
		end)
	end)
end)
