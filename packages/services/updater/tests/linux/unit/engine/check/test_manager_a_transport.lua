--- tests/unit/updater/engine/check/test_manager_a_transport.lua

--- ==============================================================================
--- MODULE: One Delivery Per Release Read (Linux)
--- DESCRIPTION:
--- A list or feed read delivers its result once: a read that was replaced, is
--- still being set up or is already being delivered publishes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.engine.check.manager_a_fixture")
local Transport = require("tests.support.updater.release_transport")
local Json = require("core.text.engine.json")
local Parser = require("updater.engine.release_parser")

local page, ok = Transport.page, Transport.ok
local FEED = '<feed><entry><link href="https://github.com/o/r/releases/tag/v9"/></entry></feed>'
local GOOD_FEED = { status = 200, body = FEED }

local function feed(h)
	local answers = {}
	local admitted = h.manager._fetch_feed(function(list, reason) answers[#answers + 1] = { list, reason } end)
	return answers, admitted
end

--- A transport whose probe of the physical result calls hook first. The hook
--- gets the request and what the probe answers, and may change that answer.
local function probing(probe, hook, setup)
	local h
	setup = setup or {}
	setup.shape = { [probe] = function()
		local request = h.requests[1]
		local answer = request.settled
		if probe == "settled_result" then answer = request.result end
		if h.requests[#h.requests] == request or request.settled then return hook(h, request, answer) end
		return answer
	end }
	h = Transport.boot(setup)
	return h
end

--- Counts the calls of one probe while its first call re-delivers the listener.
local function reentered(probe, start)
	local calls, seen = 0, false
	local h = probing(probe, function(_, request, answer)
		if request.settled then
			calls = calls + 1
			if not seen then
				seen = true
				request.listener()
			end
		end
		return answer
	end)
	local answers = start(h)
	h.requests[1].finish(GOOD_FEED)
	return calls, answers
end

helpers.describe("a release page delivered once", function()
	helpers.it("(a-page-reentry) reads the result once when the listener re-enters the read", function()
		for _, probe in ipairs({ "is_settled", "settled_result" }) do
			local calls = reentered(probe, function(h)
				h.fetch()
				return h.answers
			end)
			helpers.assert_eq(calls, 1, probe)
		end
	end)

	helpers.it("(a-page-replaced) reads no result of a page replaced while it settled", function()
		local reads, replaced = 0, false
		local h
		h = Transport.boot({ shape = {
			is_settled = function()
				-- The reader that replaces it has its own request, which is not settled.
				if replaced then return false end
				if not h.requests[1].settled then return false end
				replaced = true
				h.manager._fetch_releases("dev", function() end)
				return true
			end,
			settled_result = function() reads = reads + 1; return h.requests[1].result end,
		} })
		h.fetch()
		h.requests[1].finish(ok(page(1)))
		helpers.assert_eq({ reads, #h.answers }, { 0, 0 })
	end)

	helpers.it("(a-page-lost) does not take a probe that raised for a settled result", function()
		local reads = 0
		local h
		h = Transport.boot({ shape = {
			is_settled = function() error(true) end,
			settled_result = function() reads = reads + 1; return h.requests[1].result end,
		} })
		h.fetch()
		h.requests[1].finish(ok(page(1)))
		helpers.assert_eq({ reads, #h.answers }, { 0, 0 })
	end)

	helpers.it("(a-page-superseded) does not admit a read replaced while it was built", function()
		local h = Transport.boot()
		local build, replaced = h.manager._build_fetch_request, false
		h.manager._build_fetch_request = function(...)
			if not replaced then
				replaced = true
				h.manager._fetch_releases("dev", function() end)
			end
			return build(...)
		end
		h.fetch()
		helpers.assert_eq({ h.admitted, #h.requests, #h.answers }, { false, 1, 0 })
	end)

	helpers.it("(a-page-unsent) does not admit an unsent read replaced while it was probed", function()
		local replaced = false
		local h
		h = Transport.boot({ sent = false, shape = { is_settled = function()
			if not replaced then
				replaced = true
				h.manager._fetch_releases("dev", function() end)
			end
			return false
		end } })
		h.fetch()
		helpers.assert_eq(h.admitted, false)
	end)

	helpers.it("(a-page-late) keeps a registration that was refused out of the answer", function()
		local h = Transport.boot({ shape = { on_settled = function(_, listener) listener(); return false end,
			is_settled = function() return true end, settled_result = function() return ok(page(1)) end } })
		local answers = feed(h)
		h.fetch()
		h.last().callback()
		helpers.assert_eq({ #answers, #h.answers }, { 0, 0 })
	end)
end)

helpers.describe("a release page replaced while it is read", function()
	--- Replaces the read of "main" by one of "dev" the first time owner[name] runs.
	local function replacing(owner, name, body)
		local h = Transport.boot()
		local real, replaced, later = owner[name], false, 0
		Fixture.with(owner, name, function(...)
			if not replaced then
				replaced = true
				h.manager._fetch_releases("dev", function() end)
			else
				later = later + 1
			end
			return real(...)
		end, function()
			h.fetch()
			h.requests[1].finish(ok(page(2)))
		end)
		body(h, later)
	end

	helpers.it("(a-parse-replaced) stops parsing a list another read replaced", function()
		replacing(Json, "decode_lossless", function(h)
			helpers.assert_eq({ #h.answers, #h.requests }, { 0, 2 })
		end)
		local split, splits = Parser.split_releases_array, 0
		Fixture.with(Parser, "split_releases_array", function(...) splits = splits + 1; return split(...) end, function()
			replacing(Json, "decode_lossless", function() end)
		end)
		helpers.assert_eq(splits, 0)
	end)

	helpers.it("(a-split-replaced) keeps no copy of a list another read replaced", function()
		replacing(Parser, "split_releases_array", function(h)
			h.requests[2].finish(ok(page(1)))
			local kept = h.storage.get(h.manager.LIST_CACHE_KEY)
			helpers.assert_true(kept["dev-page-1-size-20"] ~= nil)
			helpers.assert_nil(kept["main-page-1-size-20"])
		end)
	end)

	helpers.it("(a-parse-canceled) does not split a list canceled while it was decoded", function()
		local h = Transport.boot()
		local decode, split, splits = Json.decode_lossless, Parser.split_releases_array, 0
		Fixture.with(Parser, "split_releases_array", function(...) splits = splits + 1; return split(...) end, function()
			Fixture.with(Json, "decode_lossless", function(...)
				h.manager.cancel_update()
				return decode(...)
			end, function()
				h.fetch()
				h.requests[1].finish(ok(page(2)))
			end)
		end)
		helpers.assert_eq({ splits, #h.answers, h.answers[1].error }, { 0, 1, "cancelled" })
	end)

	helpers.it("(a-finish-replaced) never answers for a read that was replaced", function()
		local h = Transport.boot()
		Fixture.with(Json, "decode_lossless", function()
			h.manager._fetch_releases("dev", function() end)
			error("broken", 0)
		end, function()
			h.fetch()
			h.requests[1].finish(ok(page(2)))
		end)
		helpers.assert_eq(#h.answers, 0)
	end)
end)

helpers.describe("a finished release read", function()
	helpers.it("(a-finished-list) leaves nothing for a later Cancel to wait for", function()
		for _, source in ipairs({ "list", "feed" }) do
			local h, m = Fixture.boot()
			h.check()
			if source == "list" then
				h.last().finish(ok(Fixture.release_list(m, "v2.0.0")))
			else
				h.last().finish({ ok = false, status = 500 })
				h.last().finish(GOOD_FEED)
			end
			helpers.assert_eq(#h.answers, 1, source)
			m._test_set_cached_release({ tag = "v2.0.0" })
			helpers.assert_eq(m.cancel_update(), true, source)
			helpers.assert_eq(m.get_state(), "idle", source)
		end
	end)

	helpers.it("(a-sources-once) resolves the feed address once", function()
		local h = Transport.boot()
		local Sources = require("updater.engine.release_sources")
		local real, resolved = Sources.resolve, 0
		Fixture.with(Sources, "resolve", function(...) resolved = resolved + 1; return real(...) end, function()
			feed(h)
			h.last().finish(GOOD_FEED)
			feed(h)
		end)
		helpers.assert_eq({ resolved, #h.requests }, { 1, 2 })
	end)

	helpers.it("(a-carries) tells a release with a Linux artifact from one without", function()
		local m = Transport.boot().manager
		for _, name in ipairs({ m.LINUX_ASSET_NAME, m.LINUX_APPIMAGE_NAME }) do
			helpers.assert_eq(m._release_carries_linux('{"assets":[{"name":"' .. name
				.. '","browser_download_url":"https://x/y"}]}'), true, name)
		end
		helpers.assert_eq(m._release_carries_linux('{"assets":[]}'), false)
		helpers.assert_eq(m._release_carries_linux(nil), false)
	end)
end)

helpers.describe("the public feed delivered once", function()
	helpers.it("(a-feed-unprompted) cancels nothing that was not canceled", function()
		local h = Transport.boot()
		local answers = feed(h)
		helpers.assert_eq(h.last().cancels, 0)
		h.last().finish(GOOD_FEED)
		helpers.assert_eq({ h.last().cancels, #answers }, { 0, 1 })
	end)

	helpers.it("(a-feed-reentry) reads the result once when the listener re-enters the read", function()
		for _, probe in ipairs({ "is_settled", "settled_result" }) do
			local calls, answers = reentered(probe, function(h) return (feed(h)) end)
			helpers.assert_eq({ calls, #answers }, { 1, 1 }, probe)
		end
	end)

	helpers.it("(a-feed-lost) does not take a probe that raised for a settled result", function()
		local reads = 0
		local h
		h = Transport.boot({ shape = {
			is_settled = function() error(true) end,
			settled_result = function() reads = reads + 1; return h.requests[1].result end,
		} })
		local answers = feed(h)
		h.last().finish(GOOD_FEED)
		helpers.assert_eq({ reads, #answers }, { 0, 0 })
	end)

	helpers.it("(a-feed-superseded) reads a replaced feed's result once", function()
		local reads = 0
		local h
		h = Transport.boot({ shape = { settled_result = function()
			reads = reads + 1
			return h.requests[1].result
		end } })
		local answers = feed(h)
		h.manager._fetch_releases("main", function() end)
		h.requests[1].finish(GOOD_FEED)
		h.requests[1].listener()
		helpers.assert_eq({ reads, #answers }, { 1, 0 })
	end)

	helpers.it("(a-feed-unsent) admits nothing for an unsent feed replaced as it was read", function()
		local replaced = false
		local h
		h = Transport.boot({ sent = false, shape = {
			is_settled = function() return true end,
			settled_result = function()
				if not replaced then
					replaced = true
					h.manager._fetch_releases("main", function() end)
				end
				return GOOD_FEED
			end,
		} })
		local answers, admitted = feed(h)
		helpers.assert_eq({ admitted, #answers }, { false, 0 })
	end)

	helpers.it("(a-feed-sent) stays admitted when a sent feed is replaced as it was read", function()
		local replaced = false
		local h
		h = Transport.boot({ shape = {
			is_settled = function() return true end,
			settled_result = function()
				if not replaced then
					replaced = true
					h.manager._fetch_releases("main", function() end)
				end
				return GOOD_FEED
			end,
		} })
		local _, admitted = feed(h)
		helpers.assert_eq(admitted, true)
	end)
end)

helpers.describe("a 304 read replaced as it is reported", function()
	helpers.it("(a-304-replaced) drops the copy that could not answer, even when another read took over", function()
		local h = Transport.boot()
		h.fetch()
		h.last().finish(ok(page(1)))
		local replaced = false
		setmetatable(h.lines, { __newindex = function(lines, index, line)
			rawset(lines, index, line)
			if not replaced and line:find("without a usable cached release page", 1, true) then
				replaced = true
				h.manager._fetch_releases("dev", function() end)
			end
		end })
		h.fetch()
		h.last().finish(Transport.unchanged(function(r) r.etag_receipt.sent_validator = '"other"' end))
		helpers.assert_true(replaced)
		local _, _, options = h.manager._build_fetch_request("main", 1)
		helpers.assert_nil(options.etag_compare, "the next read of main asks without a validator")
	end)
end)
