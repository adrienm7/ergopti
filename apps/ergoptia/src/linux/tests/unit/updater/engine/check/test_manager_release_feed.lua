--- tests/unit/updater/engine/check/test_manager_release_feed.lua

--- ==============================================================================
--- MODULE: Public Feed Fallback (Linux)
--- DESCRIPTION:
--- When the API gives no list, the public feed still says whether a newer
--- release exists. It is read once, finished before it answers, and never
--- leads to an install.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local FEED = '<feed xmlns="x"><entry><link rel="alternate" href="https://github.com/%s/%s/releases/tag/v9.0.0"/>'
	.. "<updated>2026-01-02T03:04:05Z</updated></entry></feed>"

local function feed(h)
	local answers = {}
	local admitted = h.manager._fetch_feed(function(list, reason) answers[#answers + 1] = { list, reason } end)
	return answers, admitted
end

local function body(h) return FEED:format(h.manager.GH_OWNER, h.manager.GH_REPO) end

helpers.describe("public feed", function()
	helpers.it("(feed-read) asks github.com over HTTPS and lists the tags", function()
		local h = Transport.boot()
		local answers, admitted = feed(h)
		helpers.assert_eq(admitted, true)
		local request = h.last()
		helpers.assert_contains(request.url, "/releases.atom")
		helpers.assert_eq(request.headers.Accept, "application/atom+xml")
		helpers.assert_true(request.headers["User-Agent"] ~= nil)
		helpers.assert_eq({ request.options.https_only, request.options.follow_redirects, request.options.owner,
			request.options.timeout_ms }, { true, true, "updater", 15000 })
		helpers.assert_true(request.options.max_body_bytes > 0)
		request.callback()
		helpers.assert_eq(#answers, 0, "a logical answer is not a finished child")
		request.finish({ ok = true, status = 200, body = body(h) })
		request.listener()
		request.callback()
		helpers.assert_eq(#answers, 1)
		helpers.assert_contains(answers[1][1], '"tag_name":"v9.0.0"')
		helpers.assert_nil(answers[1][2])
	end)

	helpers.it("(feed-read) names why the feed gave nothing", function()
		for _, case in ipairs({
			{ { status = 500, body = "" }, "HTTP 500" },
			{ { status = 200, body = "<html>" }, "HTTP 200 without an Atom feed" },
			{ { status = 0, error = "no route" }, "no route" },
		}) do
			local h = Transport.boot()
			local answers = feed(h)
			h.last().finish(case[1])
			helpers.assert_eq({ #answers, answers[1][1], answers[1][2] }, { 1, nil, case[2] })
		end
	end)

	helpers.it("(feed-dispatch) says so when nothing was sent and nothing answered", function()
		local h = Transport.boot({ sent = false })
		local answers = feed(h)
		h.last().finish({ status = 200, body = body(h) })
		helpers.assert_eq(answers[1], { nil, "feed request dispatch refused" })
		local answered = Transport.boot({ sent = false })
		local listed = feed(answered)
		answered.last().callback()
		answered.last().finish({ status = 200, body = body(answered) })
		helpers.assert_true(listed[1][1] ~= nil)
	end)

end)

helpers.describe("public feed transport", function()
	helpers.it("(feed-wait) never answers for a result it cannot read", function()
		for _, shape in ipairs(Transport.UNREADABLE_SHAPES) do
			local h = Transport.boot({ shape = shape })
			local answers, admitted = feed(h)
			h.last().finish({ status = 200, body = body(h) })
			h.last().callback()
			helpers.assert_eq({ #answers, admitted }, { 0, true })
		end
		local gone = Transport.boot()
		gone.manager._http_client = {}
		local answers, admitted = feed(gone)
		helpers.assert_eq({ #answers, admitted }, { 0, true })
	end)

	helpers.it("(feed-cancel) signals the read once and answers cancelled", function()
		local h = Transport.boot()
		local answers = {}
		h.manager.check_for_updates("main", function(...) answers[#answers + 1] = { ... } end)
		h.last().finish({ ok = false, status = 0, error = "unreachable" })
		helpers.assert_contains(h.last().url, "/releases.atom")
		h.manager.cancel_update()
		h.manager.cancel_update()
		helpers.assert_eq({ h.last().cancels, #answers }, { 1, 0 })
		h.last().finish({ status = 200, body = body(h) })
		helpers.assert_eq(#answers, 1)
		helpers.assert_contains(answers[1][3], "cancelled")
		helpers.assert_eq(h.manager.get_state(), "idle")
	end)
end)

helpers.describe("check without an API list", function()
	local function check(h)
		local answers = {}
		local admitted = h.manager.check_for_updates("main", function(available, release, err, result)
			answers[#answers + 1] = { available = available, release = release, error = err, result = result }
		end)
		return answers, admitted
	end

	helpers.it("(check-feed) announces the feed's release as check only", function()
		local h = Transport.boot()
		local answers = check(h)
		h.last().finish({ ok = false, status = 403, error = "blocked" })
		h.last().finish({ status = 200, body = body(h) })
		local answer = answers[1]
		helpers.assert_eq({ #answers, answer.available, answer.release.tag, answer.release.check_only,
			answer.release.download_url, answer.result.check_only, answer.result.state },
			{ 1, true, "v9.0.0", true, "", true, "available" })
		helpers.assert_true(h.said("info The GitHub API gave no release list (blocked); reading the public Atom feed."))
		helpers.assert_eq(h.manager.get_state(), "available")
	end)

	helpers.it("(check-feed) names both failures when the feed fails too", function()
		local h = Transport.boot()
		local answers = check(h)
		h.last().finish({ ok = false, status = 0, error = "blocked" })
		h.last().finish({ status = 0, error = "no route" })
		helpers.assert_eq({ #answers, answers[1].available, answers[1].error, answers[1].result.state },
			{ 1, false, "blocked; Atom feed: no route", "error" })
		helpers.assert_true(h.said("warn Check failed (error, HTTP 0): blocked; Atom feed: no route."))
		helpers.assert_eq(h.manager.get_state(), "idle")
	end)

	helpers.it("(check-feed) keeps a missing network out of the errors", function()
		local h = Transport.boot()
		h.manager._check_evidence = function()
			return { report = { cause = "offline", message_key = "network.failure.offline", kind = "offline" } }
		end
		local answers = check(h)
		h.last().finish({ ok = false, status = 0, error = "blocked" })
		h.last().finish({ status = 0, error = "no route" })
		helpers.assert_eq(answers[1].result.state, "offline")
		helpers.assert_true(h.said("info Check failed: offline, GitHub unreachable (HTTP 0): blocked; Atom feed: no route."))
	end)

	helpers.it("(check-feed) reports a feed reader that raises", function()
		local h = Transport.boot()
		h.manager._fetch_feed = function() error("broken reader") end
		local answers = check(h)
		h.last().finish({ ok = false, status = 500, error = "blocked" })
		helpers.assert_eq(#answers, 1)
		helpers.assert_contains(answers[1].error, "blocked; Atom feed: ")
		helpers.assert_contains(answers[1].error, "broken reader")
	end)
end)
