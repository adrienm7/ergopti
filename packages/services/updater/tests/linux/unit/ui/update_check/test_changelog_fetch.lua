--- tests/unit/updater/ui/update_check/test_changelog_fetch.lua

--- ==============================================================================
--- MODULE: Versions Window Fetch Tests
--- DESCRIPTION:
--- One release fetch of the release-notes window: what it asks, what it
--- publishes and when its answer no longer belongs to the page, plus the default
--- page channel and HTTP adapter.
--- ==============================================================================

local helpers = require("tests.helpers")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Json = require("core.text.engine.json")
local World = require("tests.unit.updater.ui.update_check.changelog_world")

local function ready(body)
	World.with(function(world)
		world.send("ready")
		body(world)
	end)
end

helpers.describe("versions window fetch", function()
	helpers.it("publishes the API list to the page that asked", function()
		ready(function(world)
			helpers.assert_true(world.requests[1].url:find("api.github.com", 1, true) ~= nil)
			local body = World.list("v1.0.0")
			world.respond(200, body)
			helpers.assert_eq(world.last().payload, { action = "releases", channel = "dev", json = body })
			helpers.assert_eq(world.last().document, world.document)
			helpers.assert_true(world.logged("start", "Fetching releases (channel=dev)…") ~= nil)
			helpers.assert_true(world.logged("success", "Releases fetched from ") ~= nil)
		end)
	end)

	helpers.it("publishes the feed when the API fails", function()
		ready(function(world)
			world.respond(403, "")
			local body = World.feed("v1.0.0")
			world.respond(200, body)
			helpers.assert_eq(world.last().payload, { action = "releases", channel = "dev", feed = body })
		end)
	end)

	helpers.it("publishes the error when both sources fail and forgets the list", function()
		ready(function(world)
			world.respond(200, World.list("v1.0.0"))
			world.send("refresh")
			world.respond(500, "")
			world.respond(500, "")
			helpers.assert_eq(world.last().payload, { action = "releases_error", channel = "dev",
				error_key = "changelog_window.error_network" })
			helpers.assert_true(world.logged("done", "Release fetch ended with an error (channel=dev).") ~= nil)
			helpers.assert_eq(world.send({ action = "install_release", tag = "v1.0.0" }).phase, "failed")
		end)
	end)

	helpers.it("forgets the earlier list as soon as a new fetch starts", function()
		ready(function(world)
			world.respond(200, World.list("v1.0.0"))
			world.send("refresh")
			helpers.assert_eq(world.send({ action = "install_release", tag = "v1.0.0" }).phase, "failed")
		end)
	end)

	helpers.it("numbers its fetches from one and refuses an unknown channel", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.start_fetch("dev"), 1)
			helpers.assert_eq(#world.requests, 0, "no page asked yet")
			world.send("ready")
			helpers.assert_eq(world.bridge.start_fetch("nightly"), 3)
			helpers.assert_eq(world.last().payload,
				{ action = "releases_error", error_key = "changelog_window.error_network" })
			helpers.assert_true(world.logged("error",
				"Refused a release fetch for a channel outside the registry.") ~= nil)
			helpers.assert_eq(#world.requests, 1)
			world.bridge._reset()
			helpers.assert_eq(world.bridge.start_fetch("dev"), 1)
		end)
	end)

	helpers.it("says a network error when the sources cannot be read", function()
		World.with(function(world)
			local name = "core.text.engine.toml_codec.writer"
			local restore = helpers.keep_loaded({ name })
			package.loaded[name] = { read_classified = function() return nil, "missing" end }
			local answer = world.send("ready")
			restore()
			helpers.assert_eq(world.last().payload, { action = "releases_error", channel = "dev",
				error_key = "changelog_window.error_network" })
			helpers.assert_eq(answer.cache_miss, true)
			helpers.assert_nil(answer.repo_url)
			helpers.assert_true(world.logged("error", "Release sources unavailable: ") ~= nil)
			helpers.assert_true(world.logged("error", "Release sources unavailable, no cached release is shown: ") ~= nil)
			helpers.assert_eq(#world.requests, 0)
		end)
	end)
end)

helpers.describe("versions window fetch, part 2", function()
	helpers.it("names what is wrong with unusable defaults", function()
		for reason, content in pairs({ ["shared updater defaults are not valid JSON"] = { "{", "ok" },
			["updater defaults are not a table"] = { "4", "ok" } }) do
			World.with(function(world)
				local name = "core.text.engine.toml_codec.writer"
				local restore = helpers.keep_loaded({ name })
				package.loaded[name] = { read_classified = function() return content[1], content[2] end }
				world.send("ready")
				restore()
				helpers.assert_true(world.logged("error", "Release sources unavailable: ") ~= nil, reason)
			end)
		end
		World.with(function(world)
			local name = "core.fs.engine.paths"
			local restore = helpers.keep_loaded({ name })
			package.loaded[name] = { shared = function() return nil end }
			world.send("ready")
			restore()
			helpers.assert_true(world.logged("error", "shared updater defaults path is unavailable") ~= nil)
		end)
	end)

	helpers.it("drops an answer once its page or request is gone", function()
		local changes = {
			function(world) world.send("refresh") end,
			function(world) world.document.current = false end,
			function(world) world.document.current = "yes" end,
			function(world) world.document.retained = false end,
			function(world)
				world.epoch = 4
				world.send({ action = "complete_install_restart" })
			end,
			function(world)
				world.document = world.document_owner()
				world.send({ action = "complete_install_restart" })
			end,
			function(world) package.loaded["core.ui.ui.webview_manager"] = {} end,
			function(world) world.host.document_owner_current = nil end,
			function(world) world.host.document_owner_retained = nil end,
		}
		for index, change in ipairs(changes) do
			ready(function(world)
				local first = #world.requests
				change(world)
				local sent, asked = #world.pushes, #world.requests
				world.respond(200, World.list("v1.0.0"), nil, first)
				helpers.assert_eq(#world.pushes, sent, "change " .. index)
				world.respond(500, "", nil, first)
				helpers.assert_eq(#world.requests, asked, "no feed fallback after change " .. index)
			end)
		end
	end)
end)

helpers.describe("versions window default ports", function()
	--- The bridge's own push and HTTP adapter, over world.host.
	local function defaults(body)
		World.with(function(world)
			world.bridge._reset()
			body(world, world.bridge._push, world.bridge._http_get)
		end)
	end

	helpers.it("writes the payload into the page, or its owning document", function()
		defaults(function(world, push)
			local payload = { action = "releases", channel = "dev" }
			helpers.assert_eq(push(payload), true)
			helpers.assert_eq(world.scripts[1].app, "changelog")
			local encoded = world.scripts[1].script:match(
				"^if%(window%.__hostBridgeResponse%)window%.__hostBridgeResponse%('changelog_bridge',true,'([^']+)'%)$")
			helpers.assert_eq(Json.decode(Base64.decode(encoded)), payload)
			local owner = {}
			helpers.assert_eq(push(payload, owner), true)
			helpers.assert_eq(world.scripts[2].document, owner)
			helpers.assert_eq(world.scripts[2].app, "changelog")
			world.eval_answer = "yes"
			helpers.assert_eq(push(payload), false)
			helpers.assert_eq(push(payload, owner), false)
			world.host.eval_owned_js = nil
			helpers.assert_eq(push(payload, owner), false)
		end)
	end)

	helpers.it("says the webview manager cannot receive", function()
		defaults(function(world, push)
			world.host.eval_js = nil
			helpers.assert_eq(push({}), false)
			helpers.assert_true(world.logged("error",
				"Cannot push releases: webview_manager.eval_js is unavailable.") ~= nil)
		end)
	end)

	helpers.it("bounds a secured request and answers it once", function()
		defaults(function(_, _, get)
			local asked, answers = nil, {}
			package.loaded["core.network.adapters.http_client"] = { get = function(url, headers, options, callback)
				asked = { url = url, headers = headers, options = options, callback = callback }
				return true
			end }
			get("https://x.invalid/a", { Accept = "json" }, 1234, function(...) answers[#answers + 1] = { ... } end)
			local Timings = require("core.timing.engine.timings")
			helpers.assert_eq(asked.options, { owner = "changelog", timeout_ms = 1234,
				max_body_bytes = Timings.count("limits", "changelog_source_bytes"), follow_redirects = true,
				https_only = true, failure_log_level = "info" })
			asked.callback({ ok = false, status = 500, body = "no", error = "bad", failure_receipt = "text" })
			asked.callback({ ok = true, status = 200, body = "[]" })
			helpers.assert_eq(answers, { { 500, "no", "bad" } })
		end)
	end)

	helpers.it("reports a request the adapter refused or answered badly", function()
		defaults(function(_, _, get)
			local answers = {}
			local function receive(status, body, err) answers[#answers + 1] = { status, body, err } end
			package.loaded["core.network.adapters.http_client"] = { get = function() return false end }
			get("https://x.invalid/a", {}, 1, receive)
			helpers.assert_eq(answers[1][3], "HTTP request refused")
			package.loaded["core.network.adapters.http_client"] = { get = function(_, _, _, callback) callback("x") end }
			get("https://x.invalid/a", {}, 1, receive)
			helpers.assert_eq(#answers, 2)
			helpers.assert_nil(answers[2][1])
		end)
	end)
end)
