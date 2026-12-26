--- tests/unit/updater/engine/check/test_manager_release_pages.lua

--- ==============================================================================
--- MODULE: Paged Release List (Linux)
--- DESCRIPTION:
--- The release list is read page by page. The check gets one whole list or one
--- named failure, and only once the transport of each page is really finished.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")
local Json = require("core.text.engine.json")

local page, ok, unchanged = Transport.page, Transport.ok, Transport.unchanged

local function one(h)
	helpers.assert_eq(#h.answers, 1, "exactly one answer")
	return h.answers[1]
end

local function failed(result, error_text, reason, status)
	local h = Transport.boot()
	h.fetch()
	h.last().finish(result)
	local answer = one(h)
	helpers.assert_eq({ answer.body, answer.error, answer.reason, answer.status },
		{ nil, error_text, reason, status }, error_text)
	return h, answer
end

helpers.describe("release pages", function()
	helpers.it("(release-pages) asks for bounded pages over HTTPS only", function()
		local h = Transport.boot()
		h.fetch()
		helpers.assert_eq(h.admitted, true)
		local request = h.last()
		helpers.assert_contains(request.url, "per_page=20&page=1")
		helpers.assert_eq(request.headers.Accept, "application/vnd.github+json")
		helpers.assert_true(request.headers["User-Agent"] ~= nil)
		helpers.assert_eq({ request.options.https_only, request.options.follow_redirects, request.options.owner,
			request.options.timeout_ms, request.options.failure_log_level }, { true, true, "updater", 15000, "info" })
		helpers.assert_true(request.options.max_body_bytes > 0)
	end)

	helpers.it("(release-pages) joins the pages until a short one", function()
		local h = Transport.boot()
		h.fetch()
		h.last().finish(ok(page(20, 1)))
		helpers.assert_contains(h.last().url, "page=2")
		helpers.assert_eq(#h.answers, 0)
		h.last().finish(ok(page(3, 21)))
		local answer = one(h)
		helpers.assert_eq(answer.status, 200)
		helpers.assert_eq(#Json.decode(answer.body), 23)
		helpers.assert_eq(#h.requests, 2)
	end)

	helpers.it("(release-pages) stops at the candidate count the address asks for", function()
		local h = Transport.boot()
		h.fetch()
		for number = 0, 4 do h.last().finish(ok(page(20, number * 20 + 1))) end
		helpers.assert_eq({ #h.requests, #Json.decode(one(h).body) }, { 5, 100 })
	end)

	helpers.it("(release-pages) refuses a count the pages cannot cover", function()
		for _, address in ipairs({ "https://x", "https://x?per_page=0", "https://x?per_page=30" }) do
			local h = Transport.boot()
			h.manager.release_api_url = function() return address end
			h.fetch()
			local answer = one(h)
			helpers.assert_eq({ h.admitted, answer.status, answer.reason, answer.error },
				{ false, 0, "unexpected", "release candidate count must be a multiple of the transport page size" })
			helpers.assert_eq(#h.requests, 0)
		end
	end)

	helpers.it("(release-pages) keeps the pages it can ask again conditionally", function()
		local h = Transport.boot()
		h.fetch()
		h.last().finish(ok(page(2)))
		local stored = h.storage.get(h.manager.LIST_CACHE_KEY)
		helpers.assert_eq(stored["main-page-1-size-20"].body, page(2))
		h.fetch()
		h.last().finish(unchanged())
		local answer = one(h)
		helpers.assert_eq({ answer.status, answer.body }, { 304, page(2) })
	end)

	helpers.it("(release-pages) keeps no copy of a page whose ETag evidence is incomplete", function()
		for _, change in ipairs({
			function(r) r.etag_receipt = nil end,
			function(r) r.etag_receipt.format = "other" end,
			function(r) r.etag_receipt.associated = false end,
			function(r) r.etag_receipt.validator = nil end,
			function(r) r.etag_receipt.effective_url = 7 end,
		}) do
			local h = Transport.boot()
			h.fetch()
			h.last().finish(ok(page(2)))
			h.fetch()
			h.last().finish(ok(page(2), change))
			helpers.assert_eq(one(h).status, 200)
			helpers.assert_nil(h.storage.get(h.manager.LIST_CACHE_KEY))
		end
	end)
end)

helpers.describe("release page revalidation", function()
	helpers.it("(release-304) trusts a 304 only for the page it revalidated", function()
		for index, change in ipairs({
			function(r) r.etag_receipt = nil end,
			function(r) r.etag_receipt.format = "other" end,
			function(r) r.etag_receipt.conditional_sent = false end,
			function(r) r.etag_receipt.effective_url = "https://other" end,
			function(r) r.etag_receipt.sent_validator = '"other"' end,
		}) do
			local h = Transport.boot()
			h.fetch()
			h.last().finish(ok(page(2)))
			h.fetch()
			h.last().finish(unchanged(change))
			local answer = one(h)
			helpers.assert_eq({ answer.body, answer.reason, answer.error },
				{ nil, "no_connection", "not modified, and no usable release page is cached" }, "case " .. index)
			helpers.assert_true(h.said("warn GitHub answered 304 for channel main page 1 without a usable cached"))
			helpers.assert_nil(h.storage.get(h.manager.LIST_CACHE_KEY), "the unusable copy is dropped")
		end
		failed(unchanged(), "not modified, and no usable release page is cached", "no_connection", 304)
	end)

	helpers.it("(release-304) refuses a 304 whose transfer did not complete", function()
		failed(unchanged(function(r) r.error_body = nil end), "incomplete conditional response", "no_connection", 304)
	end)

	helpers.it("(release-pages) a failed page is asked in full the next time", function()
		local h = Transport.boot()
		h.fetch()
		h.last().finish(ok(page(2)))
		h.fetch()
		h.last().finish({ ok = false, status = 500, error = "boom" })
		helpers.assert_nil(h.storage.get(h.manager.LIST_CACHE_KEY))
	end)
end)

helpers.describe("release page failures", function()
	helpers.it("(release-errors) names a failed request and what it proved", function()
		local h, answer = failed({ ok = false, status = 403, error = "forbidden" }, "forbidden", "no_connection", 403)
		helpers.assert_eq(answer.evidence, { rate_limited = false, server_unavailable = false })
		helpers.assert_true(h.said("warn GitHub refused the releases request (HTTP 403) for channel main page 1."))
		local receipt = { kind = "curl" }
		for status, unavailable in pairs({ [499] = false, [500] = true, [599] = true, [600] = false }) do
			local _, at = failed({ ok = false, status = status, error = "e", failure_receipt = receipt }, "e",
				"no_connection", status)
			helpers.assert_eq(at.evidence, { rate_limited = false, server_unavailable = unavailable, receipt = receipt })
		end
		failed({ ok = false }, "empty HTTP result", "no_connection", 0)
		failed({ status = "403" }, "empty HTTP result", "no_connection", 403)
	end)

	helpers.it("(release-errors) names an exhausted rate limit", function()
		local h, answer = failed({ ok = false, status = 403, error = "forbidden",
			rate_limit = { remaining = "0", reset = "1700000000" } },
			"HTTP 403: the GitHub API rate limit is exhausted, it resets at 2023-11-14 22:13:20 UTC", "no_connection", 403)
		helpers.assert_eq(answer.evidence.rate_limited, true)
		helpers.assert_true(h.said("warn GitHub releases for channel main page 1: "))
		helpers.assert_true(not h.said("HTTP 403) for channel"))
	end)

	helpers.it("(release-errors) reads the feed for a portal page, not for a broken list", function()
		for _, body in ipairs({ "<html>portal</html>", "" }) do
			local h = failed(ok(body), "HTTP 200 without a JSON release array", "no_connection", 200)
			helpers.assert_true(h.said("HTTP 200 without a JSON release array."))
		end
		for _, body in ipairs({ "[{", "[tru]" }) do
			failed(ok(body), "invalid release page JSON", "parse_failed", 200)
		end
		for _, body in ipairs({ "[1,2]", page(21) }) do
			failed(ok(body), "invalid release page entries", "parse_failed", 200)
		end
	end)
end)

helpers.describe("release page transport", function()
	helpers.it("(release-wait) answers only once the transport has settled with a result", function()
		local h = Transport.boot()
		h.fetch()
		local request = h.last()
		request.callback()
		request.listener()
		helpers.assert_eq(#h.answers, 0, "a logical answer is not a finished child")
		request.finish(ok(page(1)))
		request.listener()
		request.callback()
		one(h)
	end)

	helpers.it("(release-wait) never answers for a result it cannot read", function()
		for _, shape in ipairs(Transport.UNREADABLE_SHAPES) do
			local h = Transport.boot({ shape = shape })
			h.fetch()
			h.last().finish(ok(page(1)))
			h.last().callback()
			helpers.assert_eq({ #h.answers, h.admitted }, { 0, true })
		end
	end)

	helpers.it("(release-dispatch) says so when nothing was sent and nothing answered", function()
		local h = Transport.boot({ sent = false })
		h.fetch()
		h.last().finish({ ok = false })
		local answer = one(h)
		helpers.assert_eq({ answer.error, answer.reason, answer.status },
			{ "release page dispatch refused", "no_connection", 0 })
		local answered = Transport.boot({ sent = false })
		answered.fetch()
		answered.last().callback()
		answered.last().finish(ok(page(1)))
		helpers.assert_eq(one(answered).status, 200, "a transport that answered did run")
	end)

	helpers.it("(release-dispatch) refuses when the request cannot be prepared", function()
		local h = Transport.boot()
		h.manager._build_fetch_request = function() error("no folder") end
		h.fetch()
		local answer = one(h)
		helpers.assert_eq({ h.admitted, answer.error, answer.reason, #h.requests },
			{ false, "release request preparation failed", "unexpected", 0 })
		local gone = Transport.boot()
		gone.manager._http_client = {}
		gone.fetch()
		helpers.assert_eq(#gone.answers, 0, "an unknown construction keeps its debt")
	end)

	helpers.it("(release-cancel) signals the open page once and answers when it has ended", function()
		local h = Transport.boot()
		local answers = {}
		h.manager.check_for_updates("main", function(...) answers[#answers + 1] = { ... } end)
		helpers.assert_eq(h.manager.cancel_update(), true)
		helpers.assert_eq(h.manager.cancel_update(), true)
		helpers.assert_eq({ h.last().cancels, h.manager.get_state(), #answers }, { 1, "checking", 0 })
		h.last().finish(ok(page(1)))
		helpers.assert_eq({ #answers, answers[1][3], h.manager.get_state() }, { 1, "cancelled", "idle" })
		helpers.assert_eq(#h.requests, 1, "a cancelled check asks no further page or feed")
	end)
end)
