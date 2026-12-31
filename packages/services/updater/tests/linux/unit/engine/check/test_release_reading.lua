--- tests/unit/updater/engine/check/test_release_reading.lua

--- ==============================================================================
--- MODULE: Release Fields And Sources Edges
--- DESCRIPTION:
--- A release field is read from its own release or not at all, a release list
--- is cut into exactly its releases, and the list sources refuse a broken
--- configuration or a page served in their place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Parser = helpers.load_module("updater.engine.release_parser")
local Sources = helpers.load_module("updater.engine.release_sources")
local MinimumSystem = helpers.load_module("updater.engine.minimum_system")
local Identifiers = require("core.text._generated.identifiers")
local Json = require("core.text.engine.json")

local RELEASE = '{"tag_name":"v2","body":"a\\r\\nb","html_url":"https://h.test/v2","published_at":"2026-01-02",'
	.. '"prerelease":true,"assets":[7,{"name":"other","browser_download_url":"https://h.test/o","size":9},'
	.. '{"name":"app","browser_download_url":"https://h.test/a","size":1}]}'
local NOT_RELEASES = { "", "nonsense", "7", '"v1"' }

helpers.describe("release fields", function()
	helpers.it("(release-fields) each field is the release's own", function()
		helpers.assert_eq({ Parser.parse_tag(RELEASE), Parser.parse_tag("[" .. RELEASE .. ',{"tag_name":"v1"}]'),
			Parser.parse_notes(RELEASE), Parser.parse_html_url(RELEASE), Parser.parse_published_at(RELEASE),
			Parser.parse_prerelease_flag(RELEASE), Parser.parse_asset_url(RELEASE, "app"),
			Parser.parse_asset_size(RELEASE, "app") },
			{ "v2", "v2", "a\nb", "https://h.test/v2", "2026-01-02", true, "https://h.test/a", 1 })
	end)

	helpers.it("(release-fields) anything that is no release has no field", function()
		for _, body in ipairs({ 7, true, unpack(NOT_RELEASES) }) do
			helpers.assert_eq({ Parser.parse_tag(body), Parser.parse_notes(body), Parser.parse_html_url(body),
				Parser.parse_published_at(body), Parser.parse_prerelease_flag(body),
				Parser.parse_asset_url(body, "app") }, { "", "", "", "", false, "" }, tostring(body))
			helpers.assert_nil(Parser.parse_asset_size(body, "app"), tostring(body))
		end
		local odd = '{"tag_name":7,"body":7,"html_url":7,"published_at":7,"prerelease":"true","assets":7}'
		helpers.assert_eq({ Parser.parse_tag(odd), Parser.parse_notes(odd), Parser.parse_html_url(odd),
			Parser.parse_published_at(odd), Parser.parse_prerelease_flag(odd), Parser.parse_asset_url(odd, "app") },
			{ "", "", "", "", false, "" })
		helpers.assert_nil(Parser.parse_asset_size(odd, "app"))
	end)

	helpers.it("(release-asset) an asset is found by its exact name and its declared size is a whole one", function()
		helpers.assert_eq(Parser.parse_tag('[{"tag_name":"v3"}]'), "v3")
		for _, name in ipairs({ "", 7 }) do
			local odd = '{"assets":[{"name":' .. (name == "" and '""' or "7") .. ',"browser_download_url":"https://h.test/a","size":4}]}'
			helpers.assert_eq(Parser.parse_asset_url(odd, name), "", tostring(name))
			helpers.assert_nil(Parser.parse_asset_size(odd, name), tostring(name))
		end
		for _, name in ipairs({ "", "absent", 7 }) do
			helpers.assert_eq(Parser.parse_asset_url(RELEASE, name), "", tostring(name))
			helpers.assert_nil(Parser.parse_asset_size(RELEASE, name), tostring(name))
		end
		local nameless = '{"assets":[{"browser_download_url":"https://h.test/a","size":4}]}'
		helpers.assert_eq(Parser.parse_asset_url(nameless, nil), "")
		helpers.assert_nil(Parser.parse_asset_size(nameless, nil))
		helpers.assert_eq(Parser.parse_asset_url('{"assets":[{"name":"app","browser_download_url":7}]}', "app"), "")
		for _, size in ipairs({ "0", "-1", "1.5", '"3"', "null" }) do
			helpers.assert_nil(Parser.parse_asset_size('{"assets":[{"name":"app","size":' .. size .. "}]}", "app"), size)
		end
	end)

	helpers.it("(release-list) a list is cut into exactly its releases, strings included", function()
		local first = '{"":0,"tag_name":"}\\"{[","x":{"y":[{}]},"published_at":"1"}'
		local second = '{"tag_name":7,"body":"]\\\\"}'
		local list = "  \n[" .. first .. ", " .. second .. "]\n "
		helpers.assert_eq(Parser.split_releases_array(list), { first, second })
		local chunks, records = Parser.index_releases(list)
		helpers.assert_eq(chunks, { first, second })
		helpers.assert_eq(records, { { tag = '}"{[', published_at = "1" }, { tag = "", published_at = "" } })
	end)

	helpers.it("(release-list) a list that is not only releases offers none of them", function()
		for _, list in ipairs({ 7, "", "{}", '{"a":[{}]}', "[{}", "[1,{}]", "[{},1]", "[[{}]]", "[{},[{}]]" }) do
			helpers.assert_eq(Parser.split_releases_array(list), {}, tostring(list))
			helpers.assert_eq({ Parser.index_releases(list) }, { {}, {} }, tostring(list))
		end
	end)
end)

local function defaults(change)
	local value = { github = { owner = "owner.name", repo = "repo_name" }, release_sources = {
		api_releases_url = "https://api.h.test/repos/{owner}/{repo}/releases",
		atom_feed_url = "https://h.test/{owner}/{repo}/releases.atom",
		releases_page_url = "https://h.test/{owner}/{repo}/releases",
		source_timeout_sec = 8, proxy_resolve_timeout_sec = 5, ui_watchdog_sec = 22 } }
	if change then change(value) end
	return value
end

helpers.describe("release list sources", function()
	helpers.it("(release-sources) the shared defaults expand into addresses and budgets", function()
		local sources, reason = Sources.resolve(defaults())
		helpers.assert_nil(reason)
		helpers.assert_eq(sources, { owner = "owner.name", repo = "repo_name",
			api_url = "https://api.h.test/repos/owner.name/repo_name/releases",
			feed_url = "https://h.test/owner.name/repo_name/releases.atom",
			page_url = "https://h.test/owner.name/repo_name/releases",
			source_timeout_ms = 8000, proxy_timeout_ms = 5000, watchdog_ms = 22000 })
	end)

	helpers.it("(release-sources) each broken default is refused with its reason", function()
		local bad_name = "updater defaults declare no valid github.owner/github.repo"
		local cases = {
			{ function(v) v.github = nil end, bad_name },
			{ function(v) v.github.owner = 7 end, bad_name },
			{ function(v) v.github.owner = "a/b" end, bad_name },
			{ function(v) v.github.repo = 7 end, bad_name },
			{ function(v) v.github.repo = "a b" end, bad_name },
			{ function(v) v.release_sources = nil end, "updater defaults declare no release_sources" },
		}
		for key, field in pairs({ api_url = "api_releases_url", feed_url = "atom_feed_url", page_url = "releases_page_url" }) do
			for _, template in ipairs({ 7, "https://h.test/{repo}", "http://h.test/{owner}/{repo}",
				"https://h.test:{owner}/{repo}" }) do
				cases[#cases + 1] = { function(v) v.release_sources[field] = template end,
					"release_sources has an invalid " .. key .. " template" }
			end
		end
		for _, field in ipairs({ "source_timeout_sec", "proxy_resolve_timeout_sec", "ui_watchdog_sec" }) do
			for _, budget in ipairs({ "8", 0, -1, 22.5 }) do
				cases[#cases + 1] = { function(v) v.release_sources[field] = budget end,
					"release_sources has an invalid timeout budget" }
			end
		end
		cases[#cases + 1] = { function(v) v.release_sources.ui_watchdog_sec = 21 end,
			"release_sources.ui_watchdog_sec does not outlast both sources" }
		for index, case in ipairs(cases) do
			helpers.assert_eq({ Sources.resolve(defaults(case[1])) }, { nil, case[2] }, "case " .. index)
		end
		helpers.assert_eq({ Sources.resolve(7) }, { nil, "updater defaults are not a table" })
		helpers.assert_true(Sources.resolve(defaults(function(v)
			v.release_sources.source_timeout_sec, v.release_sources.proxy_resolve_timeout_sec = 1, 1
			v.release_sources.ui_watchdog_sec = 4
		end)) ~= nil)
	end)

	helpers.it("(release-sources) only a release array or an Atom document is accepted", function()
		helpers.assert_eq({ Sources.classify_api(200, "\239\187\191 [1] \n") }, { true })
		helpers.assert_eq({ Sources.classify_api("200", "[]") }, { true })
		for _, body in ipairs({ "<html>[1]</html>", "[1", "1]", "x\239\187\191[1]" }) do
			helpers.assert_eq({ Sources.classify_api(200, body) }, { false, "HTTP 200 without a JSON release array" }, body)
		end
		helpers.assert_eq({ Sources.classify_api("403", "[]") }, { false, "HTTP 403" })
		helpers.assert_eq({ Sources.classify_api(0, nil, "timed out") }, { false, "timed out" })
		helpers.assert_eq({ Sources.classify_api(200, nil, "reset") }, { false, "reset" })
		helpers.assert_eq({ Sources.classify_api(nil, nil, "") }, { false, "no response" })
		helpers.assert_eq({ Sources.classify_feed(200, "<feed>") }, { true })
		helpers.assert_eq({ Sources.classify_feed(200, "<html>") }, { false, "HTTP 200 without an Atom feed" })
		helpers.assert_eq({ Sources.classify_feed(500, "<feed>") }, { false, "HTTP 500" })
		helpers.assert_eq({ Sources.opens_release_array("\239\187\191 [x"), Sources.opens_release_array("<p>[</p>"),
			Sources.opens_release_array(7) }, { true, false, false })
	end)
end)

local PREFIX = "https://" .. Identifiers.hosts.github .. "/o/r/releases/tag/"

local function entry(links, rest)
	return "<entry>" .. links .. (rest or "") .. "</entry>"
end
local function link(tag, rel)
	return '<link ' .. (rel and ('rel="' .. rel .. '" ') or "") .. "href='" .. PREFIX .. tag .. "'/>"
end

helpers.describe("release list from the feed", function()
	helpers.it("(release-feed) lists the repository's tags, newest first, with their time and minimum system", function()
		local floor = MinimumSystem.LABEL .. " macOS 14.0"
		local feed = "<feed>"
			.. entry(link("self", "self") .. link("v1%2B2"), "<updated type='x'> 2026-01-02T03:04:05+01:00 </updated>"
				.. "<content>\n" .. floor .. "\n</content>")
			.. entry('<link rel="alternate"/>' .. link("v0.9", "alternate") .. link("later"), "<updated>soon \"</updated>")
			.. entry('<link data-href="' .. PREFIX .. 'v9" data-rel="self" href="' .. PREFIX .. 'v8"/>')
			.. entry(link("has space"))
			.. entry('<link href="https://h.test/o/r/releases/tag/v7"/>')
			.. entry("<title>no link</title>")
			.. "</feed>"
		local list, reason = Sources.feed_release_list(feed, "o", "r")
		helpers.assert_nil(reason)
		local rows = Json.decode(list)
		helpers.assert_eq(#rows, 3, list)
		helpers.assert_eq({ rows[1].tag_name, rows[1].published_at }, { "v1+2", "2026-01-02T03:04:05+01:00" })
		helpers.assert_eq(MinimumSystem.parse(rows[1].body), MinimumSystem.parse("\n" .. floor))
		helpers.assert_eq(rows[2], { tag_name = "v0.9", published_at = "" })
		helpers.assert_eq(rows[3].tag_name, "v8")
	end)

	helpers.it("(release-feed) says why a document gives no list", function()
		for _, body in ipairs({ 7, "<html/>" }) do
			helpers.assert_eq({ Sources.feed_release_list(body, "o", "r") }, { nil, "not an Atom feed" })
		end
		helpers.assert_eq({ Sources.feed_release_list("<feed>" .. entry(link("v1")) .. "</feed>", "o", "other") },
			{ nil, "an Atom feed without a release of o/other" })
	end)
end)

--- Runs one fetch whose two requests answer as scripted.
local function fetch(api, feed, classify)
	local run = { results = {}, requests = {}, logs = {}, classified = 0 }
	local logger = {}
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(_, message, ...) run.logs[#run.logs + 1] = level .. " " .. string.format(message, ...) end
	end
	Sources.fetch({ api_url = "api", feed_url = "feed", source_timeout_ms = 9 }, function(url, headers, timeout, done)
		run.requests[#run.requests + 1] = { url, headers, timeout }
		local answer = url == "api" and api or feed
		done(unpack(answer, 1, 4))
		done(200, url == "api" and "[]" or "<feed>")
	end, logger, "tag", function(result) run.results[#run.results + 1] = result end, function(receipt)
		run.classified = run.classified + 1
		return classify(receipt)
	end)
	return run
end

local function offline() return { kind = "offline", cause = "no_route" } end

helpers.describe("release list fetch", function()
	helpers.it("(release-fetch) the API answers once and the feed is not asked", function()
		local run = fetch({ 200, "[1]" }, {}, offline)
		helpers.assert_eq(run.results, { { source = "api", kind = "json", body = "[1]" } })
		helpers.assert_eq(#run.requests, 1)
		local url, headers, timeout = unpack(run.requests[1])
		helpers.assert_eq({ url, timeout, headers.Accept }, { "api", 9, "application/vnd.github+json" })
		helpers.assert_true(headers["User-Agent"]:match("^%a+%-Changelog/[%d%.]+$") ~= nil, headers["User-Agent"])
		helpers.assert_contains(run.logs[1], "info ")
	end)

	helpers.it("(release-fetch) the feed serves the list when the API refuses", function()
		local run = fetch({ 403 }, { 200, "<feed>" }, offline)
		helpers.assert_eq(run.results, { { source = "atom_feed", kind = "feed", body = "<feed>", api_failure = "HTTP 403" } })
		local url, headers, timeout = unpack(run.requests[2])
		helpers.assert_eq({ url, timeout, headers.Accept }, { "feed", 9, "application/atom+xml" })
		helpers.assert_eq(headers["User-Agent"], run.requests[1][2]["User-Agent"])
		helpers.assert_eq(Sources.SOURCE_FEED, run.results[1].source)
		helpers.assert_eq(Sources.SOURCE_API, "api")
	end)

	helpers.it("(release-fetch) a rate limit is named and never taken for a missing network", function()
		for _, status in ipairs({ 403, "429" }) do
			local run = fetch({ status }, { 0, nil, "timed out", { code = 1 } }, offline)
			helpers.assert_eq(run.results, { { error = "API: HTTP " .. status .. "; Atom feed: timed out",
				error_key = "changelog_window.error_rate_limited", offline = false } })
			helpers.assert_eq(run.classified, 0)
		end
	end)

	helpers.it("(release-fetch) only a classified receipt proves the network missing", function()
		local run = fetch({ 0 }, { 0, nil, "timed out", { code = 1 } }, offline)
		helpers.assert_eq(run.results, { { error = "API: no response; Atom feed: timed out",
			error_key = "changelog_window.error_network", offline = true } })
		helpers.assert_contains(run.logs[#run.logs], "info Release sources unreachable")
		helpers.assert_contains(run.logs[#run.logs], "no_route")
		for _, case in ipairs({ { nil, offline, 0 }, { {}, offline, 0 }, { "x", offline, 0 },
			{ { code = 1 }, function() return { kind = "proxy" } end, 1 }, { { code = 1 }, function() return "offline" end, 1 },
			{ { code = 1 }, function() error("broken contract") end, 1 } }) do
			local other = fetch({ 500 }, { 0, nil, "x", case[1] }, case[2])
			helpers.assert_eq({ other.results[1].offline, other.classified, #other.results }, { false, case[3], 1 })
			helpers.assert_contains(other.logs[#other.logs], "warn Release sources exhausted")
		end
		local raised = fetch({ 500 }, { 0, nil, "x", { code = 1 } }, function() error("broken contract") end)
		helpers.assert_contains(table.concat(raised.logs, "\n"), "error The release source's failure receipt")
	end)

	helpers.it("(release-fetch) refuses to start without the receipt classifier", function()
		local line
		local function call()
			Sources.fetch({}, function() end, {}, "tag", function() end, nil)
		end
		line = debug.getinfo(call, "S").linedefined
		local ok, reason = pcall(call)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, ":" .. (line + 1) .. ": release_sources.fetch needs")
	end)
end)
