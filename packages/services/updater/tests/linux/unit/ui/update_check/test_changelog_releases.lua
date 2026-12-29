--- tests/unit/updater/ui/update_check/test_changelog_releases.lua

--- ==============================================================================
--- MODULE: Versions Window Listed Release Tests
--- DESCRIPTION:
--- Which row of the shown list may be installed, from the GitHub API list and
--- from the public feed, and what the page is told this build can install.
--- ==============================================================================

local helpers = require("tests.helpers")
local Version = require("updater.engine.version")
local AppImage = require("updater.engine.appimage_update")
local ReleaseInstall = require("updater.engine.release_install")
local World = require("tests.unit.updater.ui.update_check.changelog_world")

local UNKNOWN = "changelog_window.install_error_unknown_release"

--- The install port over a shown list; feed selects the fallback source.
local function shown(body, tags, feed)
	World.with(function(world)
		world.send("ready")
		if feed then
			world.respond(403, "")
			world.respond(200, World.feed(unpack(tags)))
		else
			world.respond(200, World.list(unpack(tags)))
		end
		world.send({ action = "install_release", tag = tags[1] })
		body(world, function(tag, channel) return { world.ports.find_release(tag, channel) } end)
	end)
end

helpers.describe("versions window listed release", function()
	helpers.it("finds the listed row by its normalized tag", function()
		shown(function(_, find)
			local found = find("1.0.0")
			helpers.assert_true(found[1]:find('"v1.0.0"', 1, true) ~= nil, tostring(found[1]))
			helpers.assert_nil(found[2])
			helpers.assert_true(find("v2.0.0")[1]:find('"v2.0.0"', 1, true) ~= nil)
			helpers.assert_eq(find("v3.0.0")[2], UNKNOWN)
			helpers.assert_eq(find("nightly")[2], UNKNOWN)
		end, { "v2.0.0", "v1.0.0" })
	end)

	helpers.it("refuses a release this system cannot run, or without an updater", function()
		shown(function(world, find)
			world.refused = "v1.0.0"
			helpers.assert_eq(find("v1.0.0"), { nil, "changelog_window.install_error_system" })
			package.loaded["updater.engine.manager"] = "none"
			helpers.assert_eq(find("v1.0.0")[2], UNKNOWN)
		end, { "v1.0.0" })
	end)

	helpers.it("installs from the feed only the channel's newest offered release", function()
		shown(function(world, find)
			local found = find("v1.0.0-dev.5", "dev")
			helpers.assert_true(found[1]:find('"v1.0.0-dev.5"', 1, true) ~= nil, tostring(found[2]))
			helpers.assert_nil(found[2])
			helpers.assert_true(world.logged("info", "Release v1.0.0-dev.5 is the newest of channel dev") ~= nil)
			helpers.assert_eq(find("v1.0.0-dev.4", "dev"), { nil, "changelog_window.install_error_feed_not_newest" })
			helpers.assert_eq(find("v1.0.0-dev.9", "dev")[2], UNKNOWN)
		end, { "v1.0.0-dev.4", "v1.0.0-dev.5" }, true)
	end)

	helpers.it("passes a newer release this system cannot run", function()
		shown(function(world, find)
			world.refused = "v1.0.0-dev.5"
			helpers.assert_true(find("v1.0.0-dev.4", "dev")[1] ~= nil)
			helpers.assert_eq(find("v1.0.0-dev.5", "dev")[2], "changelog_window.install_error_feed_not_newest")
		end, { "v1.0.0-dev.4", "v1.0.0-dev.5" }, true)
	end)

	helpers.it("offers no feed row the offer rule refuses", function()
		shown(function(world, find)
			world.manager.current_version = function() return "1.0.0-dev.5" end
			helpers.assert_eq(find("v1.0.0-dev.5", "dev")[2], "changelog_window.install_error_feed_not_newest")
		end, { "v1.0.0-dev.5" }, true)
	end)

	helpers.it("needs a provisioned key, a channel and a readable list", function()
		local refusals = {
			function(world) world.feed_install = false end,
			function(world) world.feed_install = "yes" end,
			function(world) world.manager.feed_install_available = nil end,
			function() package.loaded["updater.engine.manager"] = "none" end,
		}
		for _, refuse in ipairs(refusals) do
			shown(function(world, find)
				refuse(world)
				helpers.assert_eq(find("v1.0.0-dev.5", "dev"), { nil, ReleaseInstall.REASON.no_details })
			end, { "v1.0.0-dev.5" }, true)
		end
		shown(function(world, find)
			helpers.assert_eq(find("v1.0.0-dev.5", nil)[2], UNKNOWN)
			helpers.assert_eq(find("nightly", "dev")[2], UNKNOWN)
			world.manager.repo_info = function() return { owner = "someone", repo = "else" } end
			helpers.assert_eq(find("v1.0.0-dev.5", "dev")[2], UNKNOWN)
		end, { "v1.0.0-dev.5" }, true)
	end)

	helpers.it("knows no release before a list", function()
		World.with(function(world)
			world.send({ action = "restore_backup" })
			helpers.assert_eq({ world.ports.find_release("v1.0.0") }, { nil, UNKNOWN })
		end)
	end)
end)

helpers.describe("versions window install context", function()
	helpers.it("names the build, the backup, the waiting release and the system", function()
		World.with(function(world)
			local context = world.bridge._install_context()
			helpers.assert_eq(context, { installed = Version.VERSION, blocked_key = "",
				system = { name = require("updater.engine.minimum_system").WEBKITGTK, version = "2.44" } })
			world.backup = { restore = function() return false, "missing" end, latest = function(kind)
				helpers.assert_eq(kind, "pre_install")
				return { id = "b1", created_at = "d", tag = "v1", path = "/secret" }
			end }
			world.send({ action = "restore_backup" })
			world.pending = { tag = "v1" }
			context = world.bridge._install_context()
			helpers.assert_eq(context.backup, { id = "b1", created_at = "d", tag = "v1" })
			helpers.assert_eq(context.pending, world.pending)
		end)
		World.with(function(world)
			package.loaded["updater.engine.manager"] = "none"
			local context = world.bridge._install_context()
			helpers.assert_eq(context.system.version, "")
			helpers.assert_eq(context.blocked_key, "")
		end)
	end)

	helpers.it("says why this installation cannot install", function()
		World.with(function(world)
			world.manager.installation_kind = function() return "flatpak" end
			local blocked = require("updater.engine.install_origin").update_blocked_key("flatpak")
			helpers.assert_true(blocked ~= nil)
			helpers.assert_eq(world.bridge._install_context().blocked_key, blocked)
			local refusal = next(AppImage.REFUSAL_KEYS)
			world.manager.installation_kind = function() return "appimage" end
			world.manager.installation_refusal = function() return refusal end
			helpers.assert_eq(world.bridge._install_context().blocked_key,
				AppImage.REFUSAL_KEYS[refusal])
			world.source_run = true
			helpers.assert_eq(world.bridge._install_context().blocked_key, "changelog_window.install_blocked_source")
		end)
	end)
end)
