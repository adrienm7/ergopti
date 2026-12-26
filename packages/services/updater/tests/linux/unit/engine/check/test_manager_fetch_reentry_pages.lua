--- tests/unit/updater/engine/check/test_manager_fetch_reentry_pages.lua

--- ==============================================================================
--- MODULE: Release Fetch Under Reentry (Linux)
--- DESCRIPTION:
--- A release fetch answers once, from a finished child only, and a fetch that
--- another one replaced sends nothing and answers nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local FEED = '<feed xmlns="x"><entry><link rel="alternate" href="https://github.com/o/r/releases/tag/v9.0.0"/>'
	.. "<updated>2026-01-02T03:04:05Z</updated></entry></feed>"
local ATOM = { status = 200, body = FEED }

--- Starts one feed read; answers holds every publication.
local function feed(h)
	h.answers = {}
	h.admitted = h.manager._fetch_feed(function(list, reason) h.answers[#h.answers + 1] = { list, reason } end)
	return h.answers
end

local FETCHES = {
	{ name = "pages", start = function(h) h.fetch() end, result = Transport.ok(Transport.page(1)) },
	{ name = "feed", start = feed, result = ATOM },
}

--- The transport reports the logical end; the child's own watch stays silent.
local function logical(request, result)
	request.result, request.settled = result, true
	request.callback()
end

helpers.describe("release fetch publication", function()
	helpers.it("(fetch-callback) answers from the callback of a finished child", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			fetch.start(h)
			logical(h.last(), fetch.result)
			helpers.assert_eq(#h.answers, 1, fetch.name)
		end
	end)

	helpers.it("(fetch-later) answers when the child finishes after its callback", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			fetch.start(h)
			local request = h.last()
			request.callback()
			helpers.assert_eq(#h.answers, 0, fetch.name)
			request.finish(fetch.result)
			helpers.assert_eq(#h.answers, 1, fetch.name)
		end
	end)

	helpers.it("(fetch-unreadable) never answers from a receipt it could not read first", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			fetch.start(h)
			local request = h.last()
			request.finish("nothing")
			request.finish(fetch.result)
			helpers.assert_eq(#h.answers, 0, fetch.name)
		end
	end)

	helpers.it("(fetch-unwatched) never publishes a child whose watch was refused", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot({ shape = { on_settled = function(_, listener) listener(); return false end,
				is_settled = function() return true end, settled_result = function() return fetch.result end } })
			fetch.start(h)
			h.last().callback()
			helpers.assert_eq(#h.answers, 0, fetch.name)
		end
	end)

	helpers.it("(fetch-cancel) publishes a finished child when the check is canceled", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			fetch.start(h)
			h.last().result, h.last().settled = fetch.result, true
			h.manager.cancel_update()
			helpers.assert_eq(#h.answers, 1, fetch.name)
		end
	end)

	helpers.it("(fetch-ended) leaves Cancel nothing to wait for once it answered", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			fetch.start(h)
			h.last().finish(fetch.result)
			helpers.assert_eq(h.manager.cancel_update(), true, fetch.name)
			helpers.assert_eq(h.manager.get_state(), "idle", fetch.name)
		end
	end)

	helpers.it("(fetch-refused) holds no child when the transport returns none", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			h.manager._http_client.get = function() return false end
			fetch.start(h)
			helpers.assert_eq(#h.answers, 0, fetch.name)
		end
	end)
end)

helpers.describe("replaced release fetch", function()
	helpers.it("(fetch-replaced) answers nothing once another fetch took its place", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			fetch.start(h)
			local first, first_answers = h.last(), h.answers
			fetch.start(h)
			first.finish(fetch.result)
			helpers.assert_eq(#first_answers, 0, fetch.name)
			h.last().finish(fetch.result)
			helpers.assert_eq(#h.answers, 1, fetch.name)
		end
	end)

	helpers.it("(fetch-replaced) reports the dispatch of a fetch replaced while it was built", function()
		for _, fetch in ipairs(FETCHES) do
			local h = Transport.boot()
			local get, depth = h.manager._http_client.get, 0
			h.manager._http_client.get = function(...)
				depth = depth + 1
				if depth == 1 then fetch.start(h) end
				return get(...)
			end
			fetch.start(h)
			helpers.assert_eq(h.admitted, true, fetch.name)
			helpers.assert_eq(#h.requests, 2, fetch.name)
		end
	end)

	helpers.it("(fetch-replaced) sends no page once replaced while it was prepared", function()
		local h = Transport.boot()
		local build, depth = h.manager._build_fetch_request, 0
		h.manager._build_fetch_request = function(...)
			depth = depth + 1
			if depth == 1 then h.fetch() end
			return build(...)
		end
		h.fetch()
		helpers.assert_eq(#h.requests, 1)
	end)
end)

helpers.describe("release fetch request and log", function()
	helpers.it("(fetch-etag) saves no validator without a cache folder", function()
		local absent = {}
		local h = Transport.boot({ absent = absent })
		h.fetch()
		local folder = h.last().options.etag_save:match("^(.*)/[^/]+$")
		absent[folder] = true
		h.fetch()
		helpers.assert_nil(h.last().options.etag_save)
		helpers.assert_nil(h.last().options.etag_affinity)
	end)

	helpers.it("(fetch-log) names a 403 only for a 403, and says when a page is reused", function()
		local h = Transport.boot()
		h.fetch()
		h.last().finish({ ok = false, status = 500, error = "boom" })
		helpers.assert_eq(h.said("HTTP 403"), false)
		h.fetch()
		h.last().finish(Transport.ok(Transport.page(1)))
		h.fetch()
		h.last().finish(Transport.unchanged())
		helpers.assert_true(h.said("unchanged (304)"))
	end)

	helpers.it("(feed-sources) refuses the feed the shared defaults do not describe", function()
		local path = "../_shared/updater/data/defaults.json"
		local handle = assert(io.open(path, "rb"))
		local declared = handle:read("*a")
		handle:close()
		local without, changed = declared:gsub('"atom_feed_url"', '"atom_feed_url_gone"')
		helpers.assert_eq(changed, 1)
		local h = Transport.boot({ defaults = without })
		feed(h)
		helpers.assert_eq({ h.admitted, #h.requests, h.answers[1][1], h.answers[1][2] },
			{ false, 0, nil, "release_sources has an invalid feed_url template" })
	end)
end)
