--- tests/unit/updater/engine/check/test_review_manager_ports.lua

--- ==============================================================================
--- MODULE: Updater Ports Nobody Expects (Linux)
--- DESCRIPTION:
--- A transport whose request is not a function is never called, and a release
--- list that is back to the stored one is not written again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local STORED_PAGES = 16

--- A transport whose "get" answers a call without being a function.
local function callable_get(manager)
	local calls = { count = 0 }
	manager._http_client = {
		get = setmetatable({}, { __call = function() calls.count = calls.count + 1; return true end }),
		cancel = function() return true end,
	}
	return calls
end

--- Stored copies of whole pages, as a session on other channels leaves them.
local function stored_copies(prefix)
	local copies = {}
	for index = 1, STORED_PAGES do
		copies[prefix .. index .. "-page-1-size-20"] =
			{ url = Transport.ENDPOINT, etag = Transport.VALIDATOR, body = Transport.page(1) }
	end
	return copies
end

helpers.describe("the release transport", function()
	helpers.it("(get-function) is not called for a release page when it is no function", function()
		local h = Transport.boot()
		local calls = callable_get(h.manager)
		h.fetch("main")
		helpers.assert_eq(calls.count, 0)
	end)

	helpers.it("(feed-function) is not called for the public feed when it is no function", function()
		local h = Transport.boot()
		local calls = callable_get(h.manager)
		h.manager._fetch_feed(function() end)
		helpers.assert_eq(calls.count, 0)
	end)
end)

helpers.describe("the stored release list", function()
	helpers.it("(list-unchanged) is not written again once a refused addition is gone", function()
		for _, prefix in ipairs({ "a", "bravo", "charlie", "delta-echo" }) do
			local probe = Transport.boot()
			local h = Transport.boot({ stored = { [probe.manager.LIST_CACHE_KEY] = stored_copies(prefix) } })
			local writes = 0
			h.storage.set = function(key)
				if key == h.manager.LIST_CACHE_KEY then writes = writes + 1 end
				return false
			end
			h.fetch("dev")
			h.last().finish(Transport.ok(Transport.page(1)))
			helpers.assert_eq(writes, 1, "the added page is offered to storage")
			h.fetch("dev")
			h.last().finish({ ok = false, status = 500, error = "server error" })
			helpers.assert_eq(#h.answers, 1)
			helpers.assert_eq(writes, 1, "the copies are those storage holds, prefix " .. prefix)
		end
	end)
end)
