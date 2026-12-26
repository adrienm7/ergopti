--- tests/unit/updater/engine/check/test_manager_check.lua

--- ==============================================================================
--- MODULE: One Update Check (Linux)
--- DESCRIPTION:
--- What a check answers its caller: a release already found stays offered until
--- a new list replaces it, a failure names its cause and the last good check,
--- and a caller always gets one answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local function boot()
	local h = Transport.boot()
	local m = h.manager
	m.current_version = function() return "v1.0.0" end
	m.installed_channel = function() return "main" end
	m._resolve_installation = function() return { kind = "standalone" } end
	m._signature_gate = { signature_name = function() return "bundle.sig" end, has_key = function() return true end }
	h.answers = {}
	function h.check(channel)
		return m.check_for_updates(channel, function(available, release, err, result)
			h.answers[#h.answers + 1] = { available = available, release = release, error = err, result = result }
		end)
	end
	return h, m
end

--- A transport answering at once: what each fetch hands the check.
local function fetching(m, ...)
	local answers = { ... }
	m._fetch_releases = function(_, callback) callback(unpack(answers, 1, 5)); return true end
end

local function release_list(m, tag)
	local function asset(name)
		return string.format('{"name":"%s","size":1,"browser_download_url":"%s/download/%s/%s"}', name,
			m.releases_page_url(), tag, name)
	end
	return string.format('[{"tag_name":"%s","assets":[%s,%s]}]', tag, asset(m.LINUX_ASSET_NAME),
		asset(m.LINUX_CHECKSUM_ASSET_NAME))
end

helpers.describe("one update check", function()
	helpers.it("(check-offer) answers the offered release from the list", function()
		local h, m = boot()
		fetching(m, release_list(m, "v2.0.0"), 200)
		helpers.assert_eq(h.check(), true)
		local answer = h.answers[1]
		helpers.assert_eq({ #h.answers, answer.available, answer.release.tag, answer.error, answer.result.state,
			answer.result.latest, answer.result.check_only, answer.result.current },
			{ 1, true, "v2.0.0", nil, "available", "v2.0.0", nil, "v1.0.0" })
		helpers.assert_true(h.said("info Update check requested on channel '" .. m.get_channel() .. "'."))
	end)

	helpers.it("(check-missing) answers why a release cannot be installed", function()
		local h, m = boot()
		fetching(m, '[{"tag_name":"v2.0.0","assets":[{"name":"' .. m.LINUX_ASSET_NAME
			.. '","browser_download_url":"' .. m.releases_page_url() .. '/download/v2.0.0/' .. m.LINUX_ASSET_NAME .. '"}]}]', 200)
		h.check()
		helpers.assert_eq({ h.answers[1].available, h.answers[1].result.state }, { false, "error" })
		helpers.assert_eq(h.answers[1].result.detail, "the release lacks the canonical Linux bundle or its checksum")
	end)

	helpers.it("(check-busy) refuses while another step runs", function()
		local h = boot()
		h.check()
		helpers.assert_eq(h.check(), false)
		local answer = h.answers[1]
		helpers.assert_eq({ answer.available, answer.release, answer.error, answer.result.state, answer.result.detail },
			{ false, nil, "updater busy", "error", "the updater is busy (checking)" })
		helpers.assert_eq(#h.requests, 1)
		helpers.assert_true(h.said("info Update check skipped: updater busy (checking)."))
	end)

	helpers.it("(check-known) keeps the release already offered through a failure", function()
		local h, m = boot()
		m._test_set_cached_release({ tag = "v2.0.0" })
		fetching(m, nil, 500, "boom", "parse_failed")
		helpers.assert_eq(h.check(), true)
		local answer = h.answers[1]
		helpers.assert_eq({ answer.available, answer.release.tag, answer.error, answer.result.state },
			{ true, "v2.0.0", "boom", "error" })
		helpers.assert_eq({ m.get_state(), m.get_cached_release().tag }, { "available", "v2.0.0" })
		helpers.assert_true(h.said("warn Check failed (error, HTTP 500): boom."))
		h.check(m.get_channel() == "dev" and "main" or "dev")
		helpers.assert_eq({ h.answers[2].available, h.answers[2].release, m.get_state() }, { false, nil, "idle" })
	end)

end)

helpers.describe("a failed check", function()
	helpers.it("(check-reason) reports a failure the fetch did not explain", function()
		local h, m = boot()
		fetching(m, nil, nil, nil, nil)
		h.check()
		local answer = h.answers[1]
		helpers.assert_eq({ answer.error, answer.result.detail }, { "empty body", "empty body" })
		helpers.assert_true(h.said("error The release fetch failed without a reason; the check reports it as unexpected."))
		helpers.assert_true(h.said("warn Check failed (error, HTTP 0): empty body."))
		fetching(m, nil, 200, "x", "parse_failed")
		h.lines = {}
		h.check()
		helpers.assert_true(not h.said("without a reason"))
	end)

	helpers.it("(check-health) says when a background check last succeeded", function()
		local h, m = boot()
		m._now = function() return 1000000 end
		m._load_check_state = function() return { last_success_at = 1000, last_check_at = 1000, failures = 9 } end
		fetching(m, nil, 500, "boom", "parse_failed")
		h.check()
		helpers.assert_eq(h.answers[1].result.last_success_at, 1000)
		m._load_check_state = function() return nil end
		h.check()
		helpers.assert_nil(h.answers[2].result.last_success_at)
	end)

	helpers.it("(check-dispatch) answers once when the fetch cannot be sent", function()
		local h, m = boot()
		m._test_set_cached_release({ tag = "v2.0.0" })
		m._fetch_releases = function() error("no transport") end
		helpers.assert_eq(h.check(), false)
		helpers.assert_eq({ h.answers[1].available, h.answers[1].release, m.get_state() }, { false, nil, "available" })
		helpers.assert_contains(h.answers[1].error, "no transport")
		helpers.assert_true(h.said("error Update request dispatch raised: "))
		m._test_set_cached_release(nil)
		m._fetch_releases = function() return "yes" end
		helpers.assert_eq(h.check(), false)
		helpers.assert_eq({ h.answers[2].error, h.answers[2].result.detail, m.get_state() },
			{ "update request was not dispatched", "the update request was not dispatched", "idle" })
		m._fetch_releases = function(_, callback) callback(nil, 0, "refused", "parse_failed"); return false end
		h.check()
		helpers.assert_eq(#h.answers, 3, "a fetch that answered is not answered twice")
	end)

	helpers.it("(check-callback) survives a caller that raises or gives no callback", function()
		local h, m = boot()
		fetching(m, release_list(m, "v2.0.0"), 200)
		helpers.assert_eq(m.check_for_updates(nil, function() error("window gone") end), true)
		helpers.assert_true(h.said("error Update check callback raised: "))
		helpers.assert_eq(m.check_for_updates(nil, "no"), true)
		helpers.assert_eq(m.get_state(), "available")
	end)
end)

helpers.describe("failure evidence", function()
	helpers.it("(evidence) keeps the rate limit and server facts and classifies a receipt", function()
		local _, m = boot()
		helpers.assert_nil(m._check_evidence(nil))
		helpers.assert_nil(m._check_evidence("x"))
		helpers.assert_eq(m._check_evidence({ rate_limited = 1, server_unavailable = 1 }),
			{ rate_limited = false, server_unavailable = false })
		helpers.assert_eq(m._check_evidence({ rate_limited = true, server_unavailable = true, receipt = {} }),
			{ rate_limited = true, server_unavailable = true })
		local classified = m._check_evidence({ receipt = { backend = "curl", exit_code = 60 } })
		helpers.assert_eq(type(classified.report), "table")
		helpers.assert_eq(type(classified.report.cause), "string")
	end)
end)
