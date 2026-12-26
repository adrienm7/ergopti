--- tests/unit/updater/engine/check/test_manager_requests.lua

--- ==============================================================================
--- MODULE: Conditional Release Requests and Stored Copies (Linux)
--- DESCRIPTION:
--- A request is conditional only when the saved ETag still names the list held;
--- a stored copy that is not a whole release list is dropped and named.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local function copy(change)
	local entry = { url = Transport.ENDPOINT, etag = Transport.VALIDATOR, body = Transport.page(2) }
	for key, value in pairs(change or {}) do entry[key] = value end
	return entry
end

local KEY = "main-page-1-size-20"

local function boot(stored, etag)
	local h = Transport.boot({ etag = etag })
	if stored ~= nil then h.storage.set(h.manager.LIST_CACHE_KEY, stored) end
	return h
end

local function options(h)
	local _, _, built = h.manager._build_fetch_request("main", 1)
	return built
end

helpers.describe("conditional release request", function()
	helpers.it("(request-etag) compares only while the saved ETag names the stored list", function()
		local h = boot({ [KEY] = copy() }, Transport.VALIDATOR .. "\r\n")
		local built = options(h)
		helpers.assert_true(built.etag_affinity)
		helpers.assert_contains(built.etag_save, "updater_etag_" .. KEY .. ".txt")
		helpers.assert_eq({ built.etag_compare, built.etag_expected_value, built.etag_expected_url },
			{ built.etag_save, Transport.VALIDATOR, Transport.ENDPOINT })
		for _, saved in ipairs({ '"other"', false }) do
			local stale = boot({ [KEY] = copy() }, saved or nil)
			local request = options(stale)
			helpers.assert_nil(request.etag_compare)
			helpers.assert_true(stale.said("info The stored release list no longer matches the saved ETag"))
		end
		local cold = options(boot(nil))
		helpers.assert_eq({ cold.etag_affinity, cold.etag_compare }, { true })
	end)

	helpers.it("(request-url) asks the plain list without a page", function()
		local h = boot()
		local url = h.manager._build_fetch_request("main")
		helpers.assert_eq(url, h.manager.release_api_url())
	end)

	helpers.it("(stored-copies) drops and names what is not a whole release list", function()
		local h = boot({ [KEY] = copy({ body = "[{" }), ["a"] = copy({ body = Transport.page(21) }),
			["b"] = copy({ body = "{}" }), ["c"] = copy({ url = "" }), [3] = copy() }, Transport.VALIDATOR)
		helpers.assert_nil(options(h).etag_compare)
		local dropped = 0
		for _, line in ipairs(h.lines) do
			if line:find("warn Dropped a stored release-list copy: ", 1, true) then dropped = dropped + 1 end
		end
		helpers.assert_eq(dropped, 5)
		helpers.assert_true(h.said("warn Dropped a stored release-list copy: invalid release page JSON."))
		helpers.assert_true(h.said("warn Dropped a stored release-list copy: its key is not a text."))
		local text = boot("not a table")
		options(text)
		helpers.assert_true(text.said("warn Dropped the unusable stored copy of the release list."))
		local empty = boot()
		options(empty)
		helpers.assert_true(not empty.said("Dropped"))
	end)

	helpers.it("(stored-refused) keeps the session's copies when they cannot be saved", function()
		local h = boot()
		h.storage.set = function() return false end
		h.fetch()
		h.last().finish(Transport.ok(Transport.page(2)))
		helpers.assert_true(h.said("error The release-list copies could not be saved; this session keeps them."))
		h.fetch()
		h.last().finish(Transport.unchanged())
		helpers.assert_eq(h.answers[1].body, Transport.page(2))
	end)

	helpers.it("(label) names the step under way on the check row", function()
		local h = boot()
		local m = h.manager
		local i18n = require("core.i18n.engine.i18n")
		helpers.assert_eq(m.get_menu_label(), i18n.get("menu.about.check_for_updates"))
		m.check_for_updates("main")
		helpers.assert_eq(m.get_menu_label(), i18n.get("menu.about.update_checking"))
		m._test_set_cached_release({ tag = "v1" })
		helpers.assert_eq(m.get_menu_label(), i18n.get("menu.about.check_for_updates"))
	end)
end)

helpers.describe("authenticated download request", function()
	helpers.it("(download-offer) downloads only the offered release's own files", function()
		local h = boot()
		local m = h.manager
		local answers = {}
		local function download(url)
			return m.download_update(url, function(...) answers[#answers + 1] = { ... } end)
		end
		helpers.assert_eq(download(), false)
		for _, release in ipairs({ { tag = "v1", checksum_url = "c" }, { tag = "v1", download_url = "", checksum_url = "c" },
			{ tag = "v1", download_url = "u" }, { tag = "v1", download_url = "u", checksum_url = "" } }) do
			m._test_set_cached_release(release)
			helpers.assert_eq(download(), false)
		end
		m._test_set_cached_release({ tag = "v1", download_url = "u", checksum_url = "c" })
		helpers.assert_eq(download("elsewhere"), false)
		helpers.assert_eq(#answers, 6)
		helpers.assert_eq(answers[6], { nil, "authenticated release unavailable", "download" })
		helpers.assert_true(h.said("error No authenticated canonical Linux download is available."))
		helpers.assert_eq(m.download_update(), false)
		m.check_for_updates("main")
		helpers.assert_eq(download(), false)
		helpers.assert_eq(answers[7], { nil, "updater is not ready to download", "download" })
		helpers.assert_eq(m.download_release({ tag = "v1", download_url = "u", checksum_url = "c" },
			function(...) answers[#answers + 1] = { ... } end), false)
		helpers.assert_eq(answers[8], { nil, "updater is busy", "download" })
		helpers.assert_true(h.said("warn Refused to download v1 while the updater is checking."))
		helpers.assert_eq(m.download_release({ tag = "v1" }), false)
		helpers.assert_eq(m.download_release({ tag = "v1", download_url = "u", checksum_url = "c" }, nil, nil, "x"), false)
	end)
end)
