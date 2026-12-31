--- common/tests/lua/layouts/registry/registry_core_contract.lua

--- ==============================================================================
--- MODULE: Layout Registry Client Contract
--- DESCRIPTION:
--- Pins the shared registry client (layouts/engine/registry/registry_core.lua):
--- which defaults it accepts and the reason it refuses the others with, the
--- exact download URL, the lookup of an index entry, and a download that hands
--- back a layout only when its size and checksum match, answering once.
--- ==============================================================================

local RepoPaths = require("core.text._generated.repo_paths")
local Registry = require("layouts.engine.registry.registry_core")

local M = {}

local SHA = "ab12cd34"

--- Valid defaults, with one key of one table replaced.
local function defaults(key, value)
	local registry = {
		raw_url_template = "https://raw/{owner}/{repo}/{branch}/{folder}/{path}",
		folder_id = "layouts.registry", index_file = "index.json", branch = "main", local_folder = "layouts",
		installed_file = "installed.json", etag_file = "index.etag", session_selection_file = "selection.json",
		ergopti_family = "sample_family", download_timeout_sec = 7, max_file_bytes = 5,
	}
	local github = { owner = "Own.er", repo = "re-po_1" }
	if key == "owner" or key == "repo" then github[key] = value elseif key then registry[key] = value end
	return { registry = registry }, { github = github }
end

local function settings_cases(helpers)
	helpers.it("resolves the shared defaults into the registry settings", function()
		local settings, reason = Registry.resolve(defaults())
		helpers.assert_nil(reason)
		local expected = {
			owner = "Own.er", repo = "re-po_1", folder = RepoPaths.ids["layouts.registry"], index_file = "index.json",
			branch = "main", url_template = "https://raw/{owner}/{repo}/{branch}/{folder}/{path}",
			local_folder = "layouts", installed_file = "installed.json", etag_file = "index.etag",
			session_selection_file = "selection.json", ergopti_family = "sample_family", timeout_ms = 7000,
			max_file_bytes = 5,
		}
		for key, value in pairs(expected) do helpers.assert_eq(settings[key], value, key) end
		local layout, updater = defaults()
		helpers.assert_eq(Registry.resolve(layout, updater, "dev").branch, "dev", "the installed channel wins")
	end)

	helpers.it("accepts one-byte and one-second bounds", function()
		local layout, updater = defaults("download_timeout_sec", 1)
		layout.registry.max_file_bytes = 1
		local settings = assert(Registry.resolve(layout, updater))
		helpers.assert_eq(settings.timeout_ms, 1000)
		helpers.assert_eq(settings.max_file_bytes, 1)
	end)

	local NO_GITHUB = "updater defaults declare no valid github.owner/github.repo"
	local refusals = {
		{ "owner", "a b", NO_GITHUB }, { "owner", 7, NO_GITHUB }, { "owner", nil, NO_GITHUB },
		{ "repo", "a/b", NO_GITHUB }, { "repo", 7, NO_GITHUB },
		{ "raw_url_template", "http://raw/{owner}{repo}{branch}{folder}{path}", "registry.raw_url_template is not an https URL template" },
		{ "raw_url_template", 4, "registry.raw_url_template is not an https URL template" },
		{ "folder_id", "a b", "registry.folder_id names no folder of the paths manifest" },
		{ "folder_id", 4, "registry.folder_id is not a string" },
		{ "ergopti_family", "Sample", "registry.ergopti_family is not a registry id" },
		{ "download_timeout_sec", 0, "registry.download_timeout_sec is not a positive integer" },
		{ "download_timeout_sec", 1.5, "registry.download_timeout_sec is not a positive integer" },
		{ "download_timeout_sec", "7", "registry.download_timeout_sec is not a positive integer" },
		{ "max_file_bytes", -1, "registry.max_file_bytes is not a positive integer" },
		{ "max_file_bytes", nil, "registry.max_file_bytes is not a positive integer" },
	}
	for _, key in ipairs({ "index_file", "branch", "local_folder", "installed_file", "etag_file", "session_selection_file" }) do
		refusals[#refusals + 1] = { key, "a/b", "registry." .. key .. " is not a plain name" }
		refusals[#refusals + 1] = { key, 3, "registry." .. key .. " is not a plain name" }
	end
	for _, placeholder in ipairs({ "owner", "repo", "branch", "folder", "path" }) do
		local template = "https://raw/{owner}{repo}{branch}{folder}{path}"
		refusals[#refusals + 1] = { "raw_url_template", (template:gsub("{" .. placeholder .. "}", "")),
			"registry.raw_url_template lacks {" .. placeholder .. "}" }
	end

	helpers.it("refuses unusable defaults with the exact reason", function()
		for _, case in ipairs(refusals) do
			local settings, reason = Registry.resolve(defaults(case[1], case[2]))
			helpers.assert_nil(settings, case[3])
			helpers.assert_eq(reason, case[3])
		end
	end)

	helpers.it("refuses a missing document or table", function()
		local layout, updater = defaults()
		for _, case in ipairs({
			{ nil, updater, "layout defaults declare no registry table" },
			{ { registry = "x" }, updater, "layout defaults declare no registry table" },
			{ layout, nil, NO_GITHUB },
			{ layout, { github = "x" }, NO_GITHUB },
		}) do
			local settings, reason = Registry.resolve(case[1], case[2])
			helpers.assert_nil(settings)
			helpers.assert_eq(reason, case[3])
		end
	end)
end

local function lookup_cases(helpers)
	helpers.it("builds the raw URL, keeping every value literal", function()
		local settings = { url_template = "{owner}|{repo}|{branch}|{folder}|{path}|{path}", owner = "o%1", repo = "r.x",
			branch = "b", folder = "f/g" }
		helpers.assert_eq(Registry.raw_url(settings, "a/a.keylayout"), "o%1|r.x|b|f/g|a/a.keylayout|a/a.keylayout")
	end)

	helpers.it("accepts only a lowercase file name as an id", function()
		for id, valid in pairs({ ergol = true, a1_b = true, A = false, ["1a"] = false, ["a-b"] = false, [""] = false }) do
			helpers.assert_eq(Registry.is_valid_id(id), valid, id)
		end
		helpers.assert_eq(Registry.is_valid_id(12), false)
	end)

	helpers.it("finds the entry of a layout, or says why it cannot", function()
		local wanted = { id = "b" }
		local index = { layouts = { "junk", { id = "a" }, wanted } }
		local entry, reason = Registry.find_entry(index, "b")
		helpers.assert_true(entry == wanted)
		helpers.assert_nil(reason)
		for _, case in ipairs({
			{ index, "c", "the layout 'c' is not in the registry index" },
			{ nil, "c", "the registry index has no layouts list" },
			{ { layouts = "x" }, "c", "the registry index has no layouts list" },
		}) do
			entry, reason = Registry.find_entry(case[1], case[2])
			helpers.assert_nil(entry)
			helpers.assert_eq(reason, case[3])
		end
	end)

	helpers.it("accepts a file only at its indexed size and checksum", function()
		local entry = { id = "x", size = 3, sha256 = SHA }
		for _, case in ipairs({
			{ "abc", SHA, true }, { "abc", SHA:upper(), true },
			{ nil, SHA, false, "the layout was not downloaded" },
			{ "ab", SHA, false, "the layout 'x' has 2 bytes instead of 3" },
			{ "abcd", SHA, false, "the layout 'x' has 4 bytes instead of 3" },
			{ "abc", "ff", false, "the layout 'x' does not match its registry checksum" },
			{ "abc", nil, false, "the layout 'x' does not match its registry checksum" },
		}) do
			local ok, reason = Registry.verify(entry, case[1], case[2])
			helpers.assert_eq(ok, case[3])
			helpers.assert_eq(reason, case[4])
		end
	end)
end

--- Downloads entry over a transport answering `response`, returning the
--- requests, every on_done call and the digested bytes.
local function download(entry, response)
	local settings = { url_template = "u/{path}", owner = "o", repo = "r", branch = "b", folder = "f",
		timeout_ms = 900, max_file_bytes = 3 }
	local requests, answers, digested = {}, {}, {}
	Registry.fetch_layout(settings, entry, {
		get = function(url, headers, timeout_ms, callback)
			requests[#requests + 1] = { url = url, headers = headers, timeout_ms = timeout_ms }
			for _ = 1, response.times or 1 do
				callback(response.status, response.body, response.err, {}, response.report)
			end
		end,
		sha256 = function(text, callback)
			digested[#digested + 1] = text
			callback(response.digest, response.digest_err)
		end,
	}, function(...) answers[#answers + 1] = { n = select("#", ...), ... } end)
	return requests, answers, digested
end

local function good_entry()
	return { id = "x", file = "x/x.keylayout", size = 3, sha256 = SHA }
end

local function download_cases(helpers)
	helpers.it("downloads a layout once and hands back its verified text", function()
		local requests, answers, digested = download(good_entry(),
			{ status = 200, body = "abc", digest = SHA, times = 2 })
		helpers.assert_eq(#requests, 1)
		helpers.assert_eq(requests[1].url, "u/x/x.keylayout")
		-- The agent names the product: read it where production declares it.
		helpers.assert_eq(requests[1].headers["User-Agent"], Registry.USER_AGENT)
		helpers.assert_true(Registry.USER_AGENT:match("%-Layouts/1%.0$") ~= nil)
		helpers.assert_eq(requests[1].timeout_ms, 900)
		helpers.assert_eq(digested[1], "abc")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1][1], true)
		helpers.assert_eq(answers[1][2], "abc")
		helpers.assert_nil(answers[1][3])
	end)

	helpers.it("refuses an entry it cannot verify, without any request", function()
		local function spoiled(key, value)
			local entry = good_entry()
			entry[key] = value
			return entry
		end
		local unusable = "the registry entry of 'x' has no usable file, size or checksum"
		for _, case in ipairs({
			{ "junk", "the registry entry names no valid layout id" },
			{ spoiled("id", "../x"), "the registry entry names no valid layout id" },
			{ spoiled("size", "3"), unusable }, { spoiled("size", 4), unusable },
			{ spoiled("file", "y/x.keylayout"), unusable }, { spoiled("sha256", false), unusable },
		}) do
			local requests, answers = download(case[1], { status = 200, body = "abc", digest = SHA })
			helpers.assert_eq(#requests, 0)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1][1], false)
			helpers.assert_eq(answers[1][2], case[2])
		end
	end)

	helpers.it("names why a request gave no layout, with the network report", function()
		local report = { kind = "offline" }
		for _, case in ipairs({
			{ { status = 404, body = "nope" }, "HTTP 404 for u/x/x.keylayout" },
			{ { status = "500" }, "HTTP 500 for u/x/x.keylayout" },
			{ { status = 0, err = "timeout", report = report }, "timeout for u/x/x.keylayout" },
			{ { status = nil, err = "" }, "no HTTP response for u/x/x.keylayout (network, proxy or timeout)" },
			{ { status = "x", err = 3 }, "no HTTP response for u/x/x.keylayout (network, proxy or timeout)" },
			{ { status = 200, body = false }, "HTTP 200 for u/x/x.keylayout" },
		}) do
			local _, answers, digested = download(good_entry(), case[1])
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1][1], false)
			helpers.assert_eq(answers[1][2], case[2])
			helpers.assert_true(answers[1][3] == case[1].report)
			helpers.assert_eq(#digested, 0)
		end
	end)

	helpers.it("refuses bytes it cannot digest or that do not match", function()
		for _, case in ipairs({
			{ { digest_err = "no openssl" }, "cannot digest the downloaded layout: no openssl" },
			{ { digest = "ffff" }, "the layout 'x' does not match its registry checksum" },
		}) do
			local response = { status = 200, body = "abc", digest = case[1].digest, digest_err = case[1].digest_err }
			local _, answers = download(good_entry(), response)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1][1], false)
			helpers.assert_eq(answers[1][2], case[2])
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("layout registry client: settings (shared contract)", function()
		settings_cases(helpers)
	end)
	helpers.describe("layout registry client: index and download (shared contract)", function()
		lookup_cases(helpers)
		download_cases(helpers)
	end)
end

return M
