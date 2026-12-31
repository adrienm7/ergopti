--- tests/unit/updater/engine/check/test_check_wording.lua

--- ==============================================================================
--- MODULE: Update Check Wording
--- DESCRIPTION:
--- What a user reads after a check: the sentence of each outcome, the version
--- and last-check rows, the rate-limit reason, and which pages of the
--- repository may be opened from a release's notes.
--- ==============================================================================

local helpers = require("tests.helpers")

local Notice = helpers.load_module("updater.engine.check_notice")
local Label = helpers.load_module("updater.engine.version_label")
local LastCheck = helpers.load_module("updater.engine.last_check")
local RateLimit = helpers.load_module("updater.engine.rate_limit")
local ListCache = helpers.load_module("updater.engine.list_cache")
local Url = helpers.load_module("updater.engine.repository_url")
local Identifiers = require("core.text._generated.identifiers")

local TEXTS = {
	["updater.tray_new_version_body"] = "new {1}", ["updater.up_to_date"] = "current {1}",
	["updater.no_release_on_channel"] = "nothing on {channel}", ["update_check.needs_system"] = "{tag} needs {requirement}",
	["update_check.check_only"] = "notes only", ["reason"] = "{channel}|{tag}|{current}|{other}",
}

local function get(key) return TEXTS[key] or key end
local function channel(id) return "[" .. tostring(id) .. "]" end

helpers.describe("update check wording", function()
	helpers.it("(check-notice) each outcome has its sentence and names a withheld release", function()
		local withheld = { tag = "v3", name = "macOS", minimum = "13" }
		local cases = {
			{ { state = "available", latest = "v2" }, "new v2" },
			{ { state = "available", latest = "v2", withheld = withheld }, "new v2 v3 needs macOS 13" },
			{ { state = "up_to_date", current = "1.0" }, "current 1.0" },
			{ { state = "up_to_date", current = "1.0", withheld = withheld }, "current 1.0 v3 needs macOS 13" },
			{ { state = "no_release", channel = "dev" }, "nothing on [dev]" },
			{ { state = "no_release", channel = "dev", withheld = withheld }, "nothing on [dev] v3 needs macOS 13" },
			{ { state = "error", reason_key = "reason", channel = "main", latest = "v2", current = "1" },
				"[main]|v2|1|{other}" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Notice.body(case[1], get, channel), case[2])
		end
		helpers.assert_eq(Notice.release_body({ tag = "v2" }, get), "new v2")
		helpers.assert_eq(Notice.release_body({ tag = "v2", check_only = true }, get), "new v2 notes only")
		helpers.assert_eq(Notice.release_body({ tag = "v2", check_only = "yes" }, get), "new v2")
	end)

	helpers.it("(check-notice) an answer it cannot word is refused at the caller", function()
		local function refusal(call, message)
			local ok, reason = pcall(function() call() end)
			helpers.assert_eq(ok, false)
			local line = debug.getinfo(call, "S").linedefined
			helpers.assert_true(reason:find("test_check_wording%.lua:" .. line .. ": " .. message) ~= nil, reason)
		end
		refusal(function() Notice.body(nil, get, channel) end, "an update%-check notice needs the check's answer")
		refusal(function() Notice.body({ state = "error" }, get, channel) end, "a failed check carries no reason key")
		refusal(function() Notice.body({ state = "odd" }, get, channel) end, "unknown update%-check state: odd")
		refusal(function() Notice.release_body(nil, get) end, "a release announcement needs the release's tag")
		refusal(function() Notice.release_body({ tag = 2 }, get) end, "a release announcement needs the release's tag")
	end)

	helpers.it("(version-row) names the build, its commit and a pending release", function()
		local function words(key)
			return ({ ["menu.about.version_release"] = "r {version} {commit} {later}",
				["menu.about.version_local"] = "l {version}/{commit}", ["menu.about.version_unknown"] = "u {commit}",
				["menu.about.commit_unknown"] = "?", ["menu.about.version_pending"] = "{label} > {tag}" })[key]
		end
		helpers.assert_eq(Label.format("release", "1.2", "abc", words), "r 1.2 abc {later}")
		helpers.assert_eq(Label.format("local", nil, "abc", words), "l /abc")
		helpers.assert_eq(Label.format("unknown", nil, "", words), "u ?")
		helpers.assert_eq(Label.format("unknown", nil, nil, words), "u ?")
		helpers.assert_eq(Label.format("unknown", nil, 7, words), "u ?")
		helpers.assert_eq(Label.with_pending("row", "v2", words), "row > v2")
		helpers.assert_eq(Label.with_pending("row", "", words), "row")
		helpers.assert_eq(Label.with_pending("row", nil, words), "row")
		local function refusal(call, message)
			local ok, reason = pcall(function() call() end)
			helpers.assert_eq(ok, false)
			local line = debug.getinfo(call, "S").linedefined
			helpers.assert_true(reason:find("test_check_wording%.lua:" .. line .. ": " .. message) ~= nil, reason)
		end
		refusal(function() Label.format("nightly", "1", "c", words) end, "unknown build kind 'nightly'")
		refusal(function() Label.format("local", "1", "c", nil) end, "the version row needs a translator")
		refusal(function() Label.format("release", "", "c", words) end, "a release row needs its version")
		refusal(function() Label.format("release", nil, "c", words) end, "a release row needs its version")
	end)
end)

helpers.describe("update check wording", function()
	helpers.it("(last-check) a check is failed unless it succeeded since it ran", function()
		local function words(key)
			return ({ ["menu.about.last_check_never"] = "never", ["menu.about.last_check"] = "ok {date}",
				["menu.about.last_check_failed"] = "failed {date}",
				["menu.about.date_time"] = "{year}-{month}-{day} {hour}:{minute}" })[key]
		end
		local function time(at)
			return { year = at, month = 2, day = 3, hour = 4, min = 5 }
		end
		local function row(record) return LastCheck.format(record, time, words) end
		helpers.assert_eq(row(nil), "never")
		helpers.assert_eq(row({ last_check_at = "9" }), "never")
		helpers.assert_eq(row({ last_check_at = 9, last_success_at = 9 }), "ok 0009-02-03 04:05")
		helpers.assert_eq(row({ last_check_at = 9, last_success_at = 10 }), "ok 0009-02-03 04:05")
		helpers.assert_eq(row({ last_check_at = 9, last_success_at = 8 }), "failed 0009-02-03 04:05")
		helpers.assert_eq(row({ last_check_at = 9, last_success_at = "9" }), "failed 0009-02-03 04:05")
	end)

	helpers.it("(rate-limit) only an exhausted quota is reported, with its reset when readable", function()
		local base = "HTTP 403: the GitHub API rate limit is exhausted"
		helpers.assert_eq(RateLimit.exhausted_detail(403, 0, 0), base .. ", it resets at 1970-01-01 00:00:00 UTC")
		helpers.assert_eq(RateLimit.exhausted_detail(403, "0", "60"), base .. ", it resets at 1970-01-01 00:01:00 UTC")
		helpers.assert_eq(RateLimit.exhausted_detail(429, 0, nil),
			"HTTP 429: the GitHub API rate limit is exhausted")
		for _, reset in ipairs({ "soon", -1, 1.5 }) do
			helpers.assert_eq(RateLimit.exhausted_detail(403, 0, reset), base)
		end
		helpers.assert_eq(RateLimit.exhausted_detail(403, 0, "253402300799"), base .. ", it resets at 9999-12-31 23:59:59 UTC")
		helpers.assert_eq(RateLimit.exhausted_detail(403, 0, "253402300800"), base, "the year 10000 is noise")
		helpers.assert_nil(RateLimit.exhausted_detail(500, 0, 0))
		helpers.assert_nil(RateLimit.exhausted_detail(403, 1, 0))
		helpers.assert_nil(RateLimit.exhausted_detail(403, nil, 0))
		helpers.assert_nil(RateLimit.exhausted_detail(403, "1", 0))
	end)

	helpers.it("(list-cache) a stored list is replayed only whole and for its own address", function()
		local entry = { url = "u", etag = "e", body = " \n[1]" }
		helpers.assert_eq(ListCache.validate(entry), entry)
		helpers.assert_eq(ListCache.validate(entry, "u"), entry)
		helpers.assert_eq(ListCache.entry("u", "e", " \n[1]"), entry)
		local function refused(stored, expected, reason)
			helpers.assert_eq({ ListCache.validate(stored, expected) }, { nil, reason })
		end
		refused("list", nil, "the stored copy is not a table")
		refused({ etag = "e", body = "[" }, nil, "the stored copy has no URL")
		refused({ url = "", etag = "e", body = "[" }, nil, "the stored copy has no URL")
		refused({ url = 1, etag = "e", body = "[" }, nil, "the stored copy has no URL")
		refused(entry, "other", "the stored copy answers another URL")
		refused({ url = "u", etag = "", body = "[" }, nil, "the stored copy has no ETag")
		refused({ url = "u", etag = 1, body = "[" }, nil, "the stored copy has no ETag")
		refused({ url = "u", etag = "e", body = "{}" }, nil, "the stored copy is not a release array")
		refused({ url = "u", etag = "e", body = "x[" }, nil, "the stored copy is not a release array")
		refused({ url = "u", etag = "e" }, nil, "the stored copy is not a release array")
		local full = "[" .. string.rep(" ", ListCache.MAX_BODY_BYTES - 1)
		helpers.assert_true(ListCache.entry("u", "e", full) ~= nil, "the transport's own bound is kept")
		refused({ url = "u", etag = "e", body = full .. " " }, nil, "the stored copy exceeds the response bound")
	end)

	helpers.it("(repository-url) only a page of this repository may be opened", function()
		local root = "https://" .. Identifiers.hosts.github .. "/own.er/re-po"
		local function is(url) return Url.is_repository_url(url, "own.er", "re-po") end
		for _, rest in ipairs({ "", "/releases", "?q=a&b#c", "#top", "/a%20b", "/..a/b..", "?next=/..", "#/../x" }) do
			helpers.assert_eq(is(root .. rest), true, rest)
		end
		for _, rest in ipairs({ "x", ".git", "/..", "/a/../b", "/%2e%2e/b", "/%2E./b", "/a%5cb", "/a%0ab",
			"/a b", "/<" }) do
			helpers.assert_eq(is(root .. rest), false, rest)
		end
		helpers.assert_eq(is("https://evil.example/" .. root), false)
		helpers.assert_eq(is(7), false)
		helpers.assert_eq(Url.is_repository_url(root, nil, "re-po"), false)
		helpers.assert_eq(Url.is_repository_url(root, "own.er", 1), false)
		helpers.assert_eq(Url.is_repository_url(root, "o w", "re-po"), false)
		helpers.assert_eq(Url.is_repository_url(root, "own.er", "r/p"), false)
	end)
end)

helpers.describe("update check wording", function()
	helpers.it("(repository-url) a document is read at the running release, else on dev", function()
		local root = "https://" .. Identifiers.hosts.github .. "/o/r/blob/"
		local function url(identity) return Url.document_url("o", "r", identity, "page.md") end
		helpers.assert_eq(url({ kind = "release", version = "1.2.3" }), root .. "v1.2.3/page.md")
		helpers.assert_eq(url({ kind = "release", version = "v1.2.3" }), root .. "v1.2.3/page.md")
		for _, identity in ipairs({ { kind = "local", version = "1" }, { kind = "release", version = "" },
			{ kind = "release" }, {}, "release" }) do
			helpers.assert_eq(url(identity), root .. "dev/page.md")
		end
		helpers.assert_eq(url(nil), root .. "dev/page.md")
		local ok, reason = pcall(Url.document_url, "o", "r", nil, "a b")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "not a page of this repository: " .. root .. "dev/a b")
		helpers.assert_true(Url.NETWORK_DOCUMENT:find("network%-connections%.md$") ~= nil)
	end)
end)

helpers.describe("update check wording edges", function()
	helpers.it("(rate-limit) an odd reset time is as readable as an even one", function()
		helpers.assert_eq(RateLimit.exhausted_detail(403, 0, 61),
			"HTTP 403: the GitHub API rate limit is exhausted, it resets at 1970-01-01 00:01:01 UTC")
	end)

	helpers.it("(repository-url) an owner or a name holding a separator opens nothing", function()
		local host = "https://" .. Identifiers.hosts.github .. "/"
		for _, case in ipairs({ { "a/b", "r" }, { "o", "r?x" }, { "a b", "r" }, { "o", "" } }) do
			local url = host .. case[1] .. "/" .. case[2]
			helpers.assert_eq(Url.is_repository_url(url, case[1], case[2]), false, url)
		end
	end)
end)
