--- tests/unit/updater/engine/check/test_manager_fetch_reentry.lua

--- ==============================================================================
--- MODULE: Cancel While a Release List or Feed Is Being Read (Linux)
--- DESCRIPTION:
--- A Cancel arriving at any step of a read still ends the check as canceled,
--- once, and no further request leaves the computer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local page, ok = Transport.page, Transport.ok

local function canceled(h, requests)
	helpers.assert_eq(#h.answers, 1, "exactly one answer")
	helpers.assert_eq({ h.answers[1].body, h.answers[1].reason, h.answers[1].status }, { nil, "unexpected", 0 })
	helpers.assert_contains(h.answers[1].error, "cancel")
	helpers.assert_eq(#h.requests, requests)
end

helpers.describe("canceled release pages", function()
	helpers.it("(reentry-prepare) sends nothing when canceled while the request is built", function()
		local h = Transport.boot()
		local build = h.manager._build_fetch_request
		h.manager._build_fetch_request = function(...)
			h.manager.cancel_update()
			return build(...)
		end
		h.fetch()
		canceled(h, 0)
		helpers.assert_eq(h.admitted, false)
	end)

	helpers.it("(reentry-send) signals the request canceled while it was being sent", function()
		local h = Transport.boot()
		local get = h.manager._http_client.get
		h.manager._http_client.get = function(...)
			local sent, operation = get(...)
			h.manager.cancel_update()
			return sent, operation
		end
		h.fetch()
		helpers.assert_eq({ h.last().cancels, #h.answers, h.admitted }, { 1, 0, true })
		h.last().finish(ok(page(20)))
		canceled(h, 1)
	end)

	helpers.it("(reentry-settled) honors a Cancel made while the result is being read", function()
		for _, probe in ipairs({ "is_settled", "settled_result" }) do
			local h
			h = Transport.boot({ shape = { [probe] = function()
				local request = h.last()
				if request.settled then h.manager.cancel_update() end
				if probe == "is_settled" then return request.settled end
				return request.result
			end } })
			h.fetch()
			h.last().finish(ok(page(20)))
			canceled(h, 1)
		end
	end)

end)

helpers.describe("canceled release pages being read", function()
	helpers.it("(reentry-parse) honors a Cancel made while the page is being read", function()
		local Parser = require("updater.engine.release_parser")
		local Json = require("core.text.engine.json")
		for _, case in ipairs({ { Json, "decode_lossless" }, { Parser, "split_releases_array" } }) do
			local owner, name = case[1], case[2]
			local real = owner[name]
			local h = Transport.boot()
			owner[name] = function(...)
				h.manager.cancel_update()
				return real(...)
			end
			local passed, err = pcall(function()
				h.fetch()
				h.last().finish(ok(page(20)))
				canceled(h, 1)
			end)
			owner[name] = real
			assert(passed, err)
		end
	end)

	helpers.it("(reentry-between) asks no further page after a Cancel between pages", function()
		local h = Transport.boot()
		h.fetch()
		local build = h.manager._build_fetch_request
		h.manager._build_fetch_request = function(...)
			h.manager.cancel_update()
			return build(...)
		end
		h.last().finish(ok(page(20)))
		canceled(h, 1)
		h.manager._build_fetch_request = build
		h.fetch()
		helpers.assert_eq(#h.requests, 2, "a later check reads again")
	end)

	helpers.it("(reentry-idle) has nothing to cancel once a list was answered", function()
		local h = Transport.boot()
		h.fetch()
		h.last().finish(ok(page(1)))
		h.manager.cancel_update()
		helpers.assert_eq({ #h.answers, h.last().cancels }, { 1, 0 })
	end)
end)

helpers.describe("canceled public feed", function()
	local FEED = '<feed><entry><link href="https://github.com/o/r/releases/tag/v9"/></entry></feed>'

	local function feed(h)
		local answers = {}
		h.manager._fetch_feed(function(list, reason) answers[#answers + 1] = { list, reason } end)
		return answers
	end

	helpers.it("(reentry-feed) ends as canceled whenever the Cancel arrives", function()
		for _, probe in ipairs({ "is_settled", "settled_result" }) do
			local h
			h = Transport.boot({ shape = { [probe] = function()
				local request = h.last()
				if request.settled then h.manager.cancel_update() end
				if probe == "is_settled" then return request.settled end
				return request.result
			end } })
			local answers = feed(h)
			h.last().finish({ status = 200, body = FEED })
			helpers.assert_eq({ #answers, answers[1][1] }, { 1 }, probe)
			helpers.assert_contains(answers[1][2], "cancel")
		end
		local h = Transport.boot()
		local get = h.manager._http_client.get
		h.manager._http_client.get = function(...)
			local sent, operation = get(...)
			h.manager.cancel_update()
			return sent, operation
		end
		local answers = feed(h)
		helpers.assert_eq({ h.last().cancels, #answers }, { 1, 0 })
		h.last().finish({ status = 200, body = FEED })
		helpers.assert_eq({ #answers, answers[1][1] }, { 1 })
		helpers.assert_contains(answers[1][2], "cancel")
	end)

	helpers.it("(reentry-sources) names release sources it cannot resolve", function()
		local Sources = require("updater.engine.release_sources")
		local real = Sources.resolve
		local h = Transport.boot()
		Sources.resolve = function() return nil, "no feed address" end
		local passed, err = pcall(function()
			local answers = feed(h)
			helpers.assert_eq(answers, { { nil, "no feed address" } })
			helpers.assert_eq(#h.requests, 0)
			Sources.resolve = real
			feed(h)
			helpers.assert_eq(#h.requests, 1, "a later read resolves again")
		end)
		Sources.resolve = real
		assert(passed, err)
	end)
end)
