--- tests/unit/updater/engine/check/test_only_fallback.lua

--- ==============================================================================
--- MODULE: Check-Only Fallback When The GitHub API Is Blocked (Linux)
--- DESCRIPTION:
--- Corporate proxies commonly block or throttle api.github.com while github.com
--- stays reachable, and the anonymous quota is 60 requests an hour. The update
--- check used to fail in both cases (macOS already read the public Atom feed).
--- It now reads the feed and announces the newer release, flagged check-only:
--- the feed names no asset and no digest, so nothing is downloaded from it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")

local FEED_PATH = helpers.driver_root() .. "/../_shared/tests/corpus/updater/releases_feed.atom"

local function read_feed()
	local handle = assert(io.open(FEED_PATH, "rb"), "cannot open the feed fixture")
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Loads a fresh manager over a Storage fake, as the installed build of channel main.
local function boot(current)
	local previous_storage, previous_manager = package.loaded["core.fs.adapters.storage"], package.loaded["updater.engine.manager"]
	package.loaded["core.fs.adapters.storage"] = Fakes.storage({ initial = {} })
	package.loaded["updater.engine.manager"] = nil
	local ok, manager = pcall(require, "updater.engine.manager")
	package.loaded["core.fs.adapters.storage"], package.loaded["updater.engine.manager"] = previous_storage, previous_manager
	helpers.assert_true(ok and type(manager) == "table", tostring(manager))
	manager.current_version = function() return current end
	manager.installed_channel = function() return "main" end
	return manager
end

--- Scripts the transport: the API answers api_result for every page, the feed feed_result.
--- Returns the list of requested URLs.
local function script(manager, api_result, feed_result)
	local urls = {}
	manager._http_client = require("tests.support.updater.release_http_fixture").attach({
		get = function(url, _, _, callback)
			urls[#urls + 1] = url
			if url:find("api.github.com", 1, true) then callback(api_result) else callback(feed_result) end
			return true
		end,
		cancel = function() return true end,
	})
	return urls
end

local function check(manager)
	local answer = {}
	manager.check_for_updates("main", function(available, release, err, result)
		answer = { available = available, release = release, err = err, result = result }
	end)
	return answer
end

helpers.describe("updater (linux): the check falls back on the public feed", function()

	helpers.it("check-only: a blocked API still announces the newer release", function()
		local manager = boot("2.3.0")
		local urls = script(manager, { ok = false, status = 0, body = "", error = "proxy refused" },
			{ ok = true, status = 200, body = read_feed() })
		local answer = check(manager)
		helpers.assert_eq(answer.result.state, "available")
		helpers.assert_eq(answer.result.latest, "v2.4.0")
		helpers.assert_eq(answer.result.check_only, true, "the page must not offer an install")
		helpers.assert_eq(answer.available, true)
		helpers.assert_eq(answer.release.check_only, true)
		helpers.assert_eq(answer.release.download_url, "", "nothing installable was named")
		helpers.assert_eq(manager.get_state(), "available")
		helpers.assert_true(urls[#urls]:find("github.com/adrienm7/ergopti/releases.atom", 1, true) ~= nil
			or urls[#urls]:find("atom", 1, true) ~= nil, "the last request was the feed: " .. tostring(urls[#urls]))
	end)

	helpers.it("check-only: an exhausted quota (HTTP 403) falls back too", function()
		local manager = boot("2.3.0")
		script(manager, { ok = false, status = 403, body = "", error = "HTTP 403",
			rate_limit = { remaining = "0", reset = "1700000000" } }, { ok = true, status = 200, body = read_feed() })
		local answer = check(manager)
		helpers.assert_eq(answer.result.state, "available")
		helpers.assert_eq(answer.result.check_only, true)
	end)

	helpers.it("check-only: an up-to-date build is told so, not offered anything", function()
		local manager = boot("2.4.0")
		script(manager, { ok = false, status = 0, body = "", error = "proxy refused" },
			{ ok = true, status = 200, body = read_feed() })
		local answer = check(manager)
		helpers.assert_eq(answer.result.state, "up_to_date")
		helpers.assert_nil(answer.result.check_only)
		helpers.assert_nil(manager.get_cached_release())
	end)

	helpers.it("check-only: both sources failing is one network failure naming both", function()
		local manager = boot("2.3.0")
		script(manager, { ok = false, status = 0, body = "", error = "proxy refused" },
			{ ok = false, status = 0, body = "", error = "feed refused" })
		local answer = check(manager)
		helpers.assert_eq(answer.result.state, "error")
		helpers.assert_eq(answer.result.reason_key, "updater.no_connection")
		helpers.assert_true(answer.result.detail:find("proxy refused", 1, true) ~= nil
			and answer.result.detail:find("feed refused", 1, true) ~= nil, answer.result.detail)
		helpers.assert_eq(manager.get_state(), "idle")
	end)

	-- UPD-06: a failed check said « Could not reach GitHub » whatever it knew
	local FEED_DOWN = { ok = false, status = 0, body = "", error = "feed refused" }
	for _, case in ipairs({
		{ id = "an exhausted rate limit", api = { ok = false, status = 403, body = "", error = "HTTP 403",
			rate_limit = { remaining = "0", reset = "86400" } }, expect = "update_check.error_rate_limited",
			state = "unavailable" },
		{ id = "a proxy that asks for authentication", api = { ok = false, status = 0, body = "", error = "proxy",
			failure_receipt = { stage = "proxy_connect", backend = "curl", failure_provenance = "verified",
				proxy_connect_status = 407, curl_exit = 56, tls_verification = "enforced" } },
			expect = "network.failure.proxy", state = "offline" },
		{ id = "a refused certificate", api = { ok = false, status = 0, body = "", error = "tls",
			failure_receipt = { stage = "tls", backend = "curl", failure_provenance = "verified", curl_exit = 60,
				tls_verification = "enforced" } }, expect = "network.failure.certificate", state = "error" },
		{ id = "an unproven cause", api = { ok = false, status = 0, body = "", error = "connect",
			failure_receipt = { stage = "connect", backend = "curl", failure_provenance = "unavailable", curl_exit = 7 } },
			expect = "updater.no_connection", state = "error" },
		-- Maintainer report 2026-12-18: an offline PC is a calm notice, a
		-- failing GitHub an unavailable service; neither is the app's error
		{ id = "a DNS failure (offline)", api = { ok = false, status = 0, body = "", error = "curl exited with code 6",
			failure_receipt = { stage = "connect", backend = "curl", failure_provenance = "verified", curl_exit = 6,
				http_status = 0, proxy_mode = "direct", tls_verification = "enforced" } },
			expect = "update_check.offline", state = "offline" },
		{ id = "a refused connection (offline)", api = { ok = false, status = 0, body = "", error = "curl exited with code 7",
			failure_receipt = { stage = "connect", backend = "curl", failure_provenance = "verified", curl_exit = 7,
				http_status = 0, proxy_mode = "direct", tls_verification = "enforced" } },
			expect = "update_check.offline", state = "offline" },
		{ id = "an HTTP 503 (unavailable)", api = { ok = false, status = 503, body = "", error = "HTTP 503" },
			expect = "update_check.unavailable", state = "unavailable" },
		{ id = "a timeout (unavailable)", api = { ok = false, status = 0, body = "", error = "curl exited with code 28",
			failure_receipt = { stage = "connect", backend = "curl", failure_provenance = "verified", curl_exit = 28,
				http_status = 0, proxy_mode = "direct", tls_verification = "enforced" } },
			expect = "update_check.unavailable", state = "unavailable" },
	}) do
		helpers.it("upd-06: names " .. case.id .. " once the feed failed too", function()
			local manager = boot("2.3.0")
			script(manager, case.api, FEED_DOWN)
			local answer = check(manager)
			helpers.assert_eq(answer.result.state, case.state, "offline-update-check: the phase")
			helpers.assert_eq(answer.result.reason_key, case.expect)
			local I18n = require("core.i18n.engine.i18n")
			helpers.assert_true(I18n.get(case.expect) ~= case.expect, case.expect .. " is localized")
		end)
	end

	helpers.it("check-only: a proxy page served as the feed is refused", function()
		local manager = boot("2.3.0")
		script(manager, { ok = false, status = 0, body = "", error = "proxy refused" },
			{ ok = true, status = 200, body = "<html>blocked by policy</html>" })
		local answer = check(manager)
		helpers.assert_eq(answer.result.state, "error")
		helpers.assert_true(answer.result.detail:find("Atom", 1, true) ~= nil, answer.result.detail)
	end)

end)
