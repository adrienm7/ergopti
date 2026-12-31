--- tests/unit/updater/ui/changelog/test_release_sources.lua

--- ==============================================================================
--- MODULE: Changelog Bounded Release Sources
--- DESCRIPTION:
--- On a corporate network api.github.com can be blocked or held open by a proxy
--- while github.com works. Each request must be bounded by a deadline, a failed
--- API must fall back to the public releases Atom feed, and an exhausted fetch
--- must publish a translated error instead of leaving the window spinning.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local with_changelog = require("tests.support.changelog_fixture").with_changelog

local FEED_PATH = helpers.shared("tests/corpus/updater/releases_feed.atom")
local API_URL = "https://api.github.com/repos/adrienm7/ergopti/releases?per_page=20"
local FEED_URL = "https://github.com/adrienm7/ergopti/releases.atom"

--- Reads the shared fixture feed.
--- @return string
local function feed()
	local handle = assert(io.open(FEED_PATH, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Opens a ready changelog and requests one channel.
local function start(window, post, channel)
	hs.json.decode = json.decode
	helpers.assert_true(window.open({ channel = channel }))
	post("ready")
	post({ action = "fetch", channel = channel })
end

helpers.describe("changelog: bounded release sources", function()
	helpers.it("requests the shared API URL with a deadline from the shared defaults", function()
		with_changelog(function(window, state, post)
			start(window, post, "main")
			helpers.assert_eq(#state.urls_requested, 1)
			helpers.assert_eq(state.urls_requested[1].url, API_URL)
			helpers.assert_eq(state.urls_requested[1].headers["User-Agent"],
				require("core.text.engine.identifiers").product_names.app .. "-Changelog/1.0")
			helpers.assert_eq(#state.deadlines, 1, "every request must arm a deadline")
			helpers.assert_eq(state.deadlines[1].seconds, 15)
		end)
	end)

	helpers.it("falls back to the Atom feed when the API never answers", function()
		with_changelog(function(window, state, post)
			start(window, post, "dev")
			state.deadlines[1].callback()
			helpers.assert_eq(#state.urls_requested, 2, "a timed-out API must try the feed")
			helpers.assert_eq(state.urls_requested[2].url, FEED_URL)
			helpers.assert_eq(#state.deadlines, 2, "the feed request must be bounded too")
			state.callbacks[1](200, "[]", {})
			helpers.assert_eq(#state.evaluations, 0, "a late API answer must be ignored after its deadline")
			local text = feed()
			state.callbacks[2](200, text, {})
			helpers.assert_eq(#state.evaluations, 1)
			local script = state.evaluations[1]
			helpers.assert_true(script:find("^injectReleasesFeed%(\"<%?xml") ~= nil,
				"the feed must reach the page reader as a string")
			helpers.assert_true(script:find(',"dev")', 1, true) ~= nil)
			helpers.assert_true(script:find("releases/tag/v0.0.0-dev.130", 1, true) ~= nil)
			helpers.assert_eq(script:find("\n", 1, true), nil, "the feed text must be escaped into one JS literal")
		end)
	end)

	helpers.it("treats a failed transfer without a receipt as a network failure", function()
		with_changelog(function(window, state, post)
			start(window, post, "main")
			state.callbacks[1](0, "native unavailable (exit 74)", {})
			helpers.assert_eq(#state.urls_requested, 2)
			state.callbacks[2](0, "native unavailable (exit 74)", {})
			helpers.assert_eq(#state.evaluations, 1)
			helpers.assert_true(state.evaluations[1]:find('injectError("changelog_window.error_network")', 1, true) ~= nil)
		end)
	end)

	-- Maintainer report 2026-12-18: an offline Mac logged WARNING « Release
	-- sources exhausted », which reaches the errors file, although no part of the
	-- app had failed. The worker's receipt now proves the network missing.
	for _, case in ipairs({
		{ reason = "offline", offline = true },
		{ reason = "connect", offline = true },
		{ reason = "certificate", offline = false },
	}) do
		helpers.it("offline-versions-window: a " .. case.reason .. " receipt logs at "
			.. (case.offline and "INFO" or "WARNING"), function()
			with_changelog(function(window, state, post)
				local Protocol = require("core.network.engine.managed_http_protocol")
				local logger = package.loaded["core.logger.engine.logger"]
				local lines = { info = {}, warn = {} }
				logger.info = function(_, message, ...) lines.info[#lines.info + 1] = string.format(message, ...) end
				logger.warn = function(_, message, ...) lines.warn[#lines.warn + 1] = string.format(message, ...) end
				start(window, post, "main")
				helpers.assert_eq(state.worker_options[1].timeout_sec, 15, "the worker gets the source budget")
				helpers.assert_eq(type(state.worker_options[1].classify), "function",
					"the worker gets the managed-network classifier")
				local receipt = Protocol.failure_receipt(case.reason)
				state.callbacks[1](0, "native " .. case.reason .. " (exit 74)", {}, receipt)
				state.callbacks[2](0, "native " .. case.reason .. " (exit 74)", {}, receipt)
				helpers.assert_eq(#state.evaluations, 1)
				helpers.assert_true(state.evaluations[1]:find('injectError("changelog_window.error_network")', 1, true)
					~= nil, "the page shows its network sentence")
				local warned = false
				for _, line in ipairs(lines.warn) do
					if line:find("Release sources exhausted", 1, true) then warned = true end
				end
				helpers.assert_eq(warned, not case.offline, "only a fault is a WARNING")
				local calm = false
				for _, line in ipairs(lines.info) do
					if line:find("the network is offline", 1, true) then calm = true end
				end
				helpers.assert_eq(calm, case.offline, "an offline Mac is logged at INFO")
			end)
		end)
	end

	helpers.it("reports a GitHub rate limit when the feed cannot replace it", function()
		with_changelog(function(window, state, post)
			start(window, post, "main")
			state.callbacks[1](403, "", {})
			state.deadlines[2].callback()
			helpers.assert_eq(#state.evaluations, 1)
			helpers.assert_true(state.evaluations[1]:find("changelog_window.error_rate_limited", 1, true) ~= nil)
		end)
	end)

	helpers.it("never publishes a superseded feed result", function()
		with_changelog(function(window, state, post)
			start(window, post, "dev")
			state.callbacks[1](500, "", {})
			post({ action = "fetch", channel = "main" })
			state.callbacks[2](200, feed(), {})
			helpers.assert_eq(#state.evaluations, 0, "the dev feed must not overwrite the newer stable request")
			state.callbacks[3](200, "[]", {})
			helpers.assert_eq(#state.evaluations, 1)
			helpers.assert_true(state.evaluations[1]:find('"main"', 1, true) ~= nil)
		end)
	end)
end)


helpers.describe("changelog: the worker follows no redirect (changelog-redirects-2026-10-23)", function()
	helpers.it("requests through the launcher's worker, never hs.http", function()
		with_changelog(function(window, state, post)
			start(window, post, "main")
			helpers.assert_eq(state.urls_requested[1].transport, "managed_http_worker")
		end)
	end)

	helpers.it("an HTTPS redirect is a failed source and the feed is tried next", function()
		with_changelog(function(window, state, post)
			start(window, post, "main")
			state.callbacks[1](301, "", { Location = "https://api.example.org/releases" })
			helpers.assert_eq(#state.urls_requested, 2)
			helpers.assert_eq(state.urls_requested[2].url, FEED_URL,
				"the worker hands a 3xx back, as for the manual check")
		end)
	end)

	helpers.it("a redirect from HTTPS to HTTP is never followed", function()
		with_changelog(function(window, state, post)
			start(window, post, "main")
			state.callbacks[1](302, "", { Location = "http://insecure.example.org/releases" })
			helpers.assert_eq(#state.urls_requested, 2)
			helpers.assert_eq(state.urls_requested[2].url, FEED_URL,
				"a downgrade is a failed source, so the feed is tried next")
		end)
	end)
end)
