--- tests/unit/updater/ui/update_check/test_changelog_page.lua

--- ==============================================================================
--- MODULE: Versions Window Page Message Tests
--- DESCRIPTION:
--- Which page messages the release-notes bridge answers, what the first drawing
--- holds, and how subscriptions, links, restarts and restores are answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Version = require("updater.engine.version")
local World = require("tests.unit.updater.ui.update_check.changelog_world")

local REPO_PAGE = "https://github.com/adrienm7/ergopti/releases"

helpers.describe("versions window page admission", function()
	helpers.it("answers only the visible page of its own app and current document", function()
		local refusals = {
			function() return "none" end,
			function(world) return world.context({ app_name = "other" }) end,
			function(world) return world.context({ epoch = "3" }) end,
			function(world) return world.context({ epoch = 2 }) end,
			function(world) world.visible = "yes"; return world.context() end,
			function(world) world.document.current = false; return world.context() end,
			function(world) world.document.current = "yes"; return world.context() end,
			function(world)
				local context = world.context()
				context.document_owner = nil
				return context
			end,
			function(world) world.host.current_epoch = nil; return world.context() end,
			function(world) world.host.is_visible = nil; return world.context() end,
			function(world) world.host.document_owner_current = nil; return world.context() end,
			function(world)
				local context = world.context()
				package.loaded["core.ui.ui.webview_manager"] = nil
				local preload = package.preload["core.ui.ui.webview_manager"]
				package.preload["core.ui.ui.webview_manager"] = function() error("no window") end
				world.restore_preload = function() package.preload["core.ui.ui.webview_manager"] = preload end
				return context
			end,
		}
		for index, refusal in ipairs(refusals) do
			World.with(function(world)
				local context = refusal(world)
				local ok, answer = pcall(world.bridge.on_message, { action = "set_channel", channel = "main" },
					world.daemon, type(context) == "table" and context or nil)
				if world.restore_preload then world.restore_preload() end
				helpers.assert_true(ok, tostring(answer))
				helpers.assert_nil(answer, "refusal " .. index)
				helpers.assert_eq(#world.sets, 0, "refusal " .. index)
			end)
		end
	end)

	helpers.it("ignores messages that are neither a known word nor an action", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.bridge_name, "changelog_bridge")
			for _, payload in ipairs({ "hello", 4, true }) do
				helpers.assert_nil(world.send(payload))
			end
			helpers.assert_nil(world.send({ action = "dance" }))
			helpers.assert_true(world.logged("debug", "Unknown action: dance") ~= nil)
			helpers.assert_eq(world.logged("debug", "Unknown action").tag, "bridge.changelog")
			helpers.assert_eq(#world.requests + #world.pushes + #world.created, 0)
		end)
	end)
end)

helpers.describe("versions window first drawing", function()
	helpers.it("fetches the subscribed channel and seeds the page", function()
		for _, payload in ipairs({ "ready", "refresh" }) do
			World.with(function(world)
				world.cached = { tag = "v1.2.3-dev.4", notes = "Notes", published_at = "2026-01-02", prerelease = true }
				local answer = world.send(payload)
				helpers.assert_eq(#world.requests, 1)
				helpers.assert_eq(answer.action, "releases")
				helpers.assert_eq(answer.channel, "dev")
				helpers.assert_eq(answer.subscribed_channel, "dev")
				helpers.assert_eq(answer.cache_miss, false)
				helpers.assert_eq(answer.repo_url, REPO_PAGE)
				helpers.assert_eq(answer.version, "9.9.9")
				helpers.assert_eq(answer.releases, { { tag_name = "v1.2.3-dev.4", body = "Notes",
					html_url = REPO_PAGE .. "/tag/v1.2.3-dev.4", published_at = "2026-01-02", prerelease = true } })
				helpers.assert_eq(answer.install.installed, Version.VERSION)
				helpers.assert_true(world.logged("info", "Changelog UI " .. payload .. " (channel=dev).") ~= nil)
			end)
		end
	end)

	helpers.it("keeps only a plain tag in the release address and texts as texts", function()
		World.with(function(world)
			world.cached = { tag = "v1 <x>", notes = 4, published_at = 5, prerelease = "yes" }
			local release = world.send("ready").releases[1]
			helpers.assert_eq(release, { tag_name = "v1 <x>", body = "", html_url = REPO_PAGE, published_at = "",
				prerelease = false })
			world.cached = { tag = 7 }
			release = world.send("ready").releases[1]
			helpers.assert_eq(release.tag_name, "")
			helpers.assert_eq(release.html_url, REPO_PAGE)
		end)
	end)

	helpers.it("shows the cached release only on the channel it was checked on", function()
		World.with(function(world)
			world.cached = { tag = "v1" }
			local answer = world.send({ action = "fetch", channel = "main" })
			helpers.assert_eq(#answer.releases, 0)
			helpers.assert_eq(answer.cache_miss, true)
			helpers.assert_eq(answer.subscribed_channel, "dev")
			helpers.assert_eq(answer.channel, "main")
		end)
		for _, change in ipairs({ function(world) world.manager.get_cached_release = nil end,
			function(world) world.manager.get_cached_release = function() error("x") end end,
			function(world) world.cached = nil end }) do
			World.with(function(world)
				world.cached = { tag = "v1" }
				change(world)
				helpers.assert_eq(world.send("ready").cache_miss, true)
			end)
		end
	end)

	helpers.it("names the build's own version without a daemon one", function()
		World.with(function(world)
			world.daemon._version = nil
			helpers.assert_eq(world.send("ready").version, Version.VERSION)
			helpers.assert_eq(world.bridge.on_message("ready", "state", world.context()).version, Version.VERSION)
		end)
	end)

	helpers.it("says a network error for a channel outside the registry", function()
		World.with(function(world)
			world.channel = "nightly"
			helpers.assert_nil(world.send("ready"))
			helpers.assert_eq(world.last().payload,
				{ action = "releases_error", error_key = "changelog_window.error_network" })
			local answer = world.send({ action = "fetch", channel = "nightly" })
			helpers.assert_eq(answer, { action = "releases_error", error_key = "changelog_window.error_network" })
			helpers.assert_true(world.logged("error",
				"Refused a release fetch for a channel outside the registry.") ~= nil)
			helpers.assert_eq(#world.requests, 0)
		end)
	end)
end)

helpers.describe("versions window first drawing, part 2", function()
	helpers.it("works without an updater, saying so", function()
		World.with(function(world)
			package.loaded["updater.engine.manager"] = "broken"
			helpers.assert_nil(world.send("ready"))
			helpers.assert_eq(world.last().payload.action, "releases_error")
			helpers.assert_true(world.logged("error", "The updater is unavailable: broken.") ~= nil)
		end)
	end)

	helpers.it("retires the install session on close", function()
		World.with(function(world)
			helpers.assert_nil(world.send("close"))
			helpers.assert_eq(world.retired, 0)
			helpers.assert_true(world.logged("info", "Changelog close requested.") ~= nil)
			world.send({ action = "restore_backup" })
			world.send("close")
			helpers.assert_eq(world.retired, 1)
		end)
	end)
end)

helpers.describe("versions window first drawing, part 3", function()
	helpers.it("names the build's own version when no daemon state comes with the message", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.on_message("ready", nil, world.context()).version, Version.VERSION)
		end)
	end)

	helpers.it("reports no missing source when the sources are read", function()
		World.with(function(world)
			world.send("ready")
			helpers.assert_nil(world.logged("error", "Release sources unavailable"))
		end)
	end)

	helpers.it("draws an empty window when a release is cached but the sources cannot be read", function()
		World.with(function(world)
			world.cached = { tag = "v1" }
			local name = "core.text.engine.toml_codec.writer"
			local restore = helpers.keep_loaded({ name })
			package.loaded[name] = { read_classified = function() return nil, "missing" end }
			local answer = world.send("ready")
			restore()
			helpers.assert_eq(answer.releases, {})
			helpers.assert_eq(answer.cache_miss, true)
			helpers.assert_nil(answer.subscribed_channel)
		end)
	end)
end)
