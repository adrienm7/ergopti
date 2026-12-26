--- _shared/tests/lua/layouts/studio/catalogue_refresh_acquire_contract.lua

--- ==============================================================================
--- MODULE: Catalogue Refresh and Acquire Contract
--- DESCRIPTION:
--- The two effects of _shared/layouts/engine/composer/catalogue.lua over its
--- injected ports: one conditional refresh of the index (cache read, request,
--- the single unvalidated retry, cache write and its warnings) and obtaining a
--- layout's verified bytes (shipped copy first, the registry otherwise, then
--- its extension), each ending in exactly one callback.
--- ==============================================================================

local M = {}

local Catalogue = require("layouts.engine.composer.catalogue")
local Json = require("core.text.engine.json")

local SETTINGS = { owner = "o", repo = "r", branch = "b", folder = "f", index_file = "index.json", timeout_ms = 1234,
	url_template = "https://r.test/{owner}/{repo}/{branch}/{folder}/{path}", max_file_bytes = 4096 }
local INDEX_URL = "https://r.test/o/r/b/f/index.json"
local SHA = string.rep("c", 64)

local function entry(id, overrides)
	local value = { id = id, file = id .. "/" .. id .. ".keylayout", sha256 = SHA, size = 4, version = "1.0" }
	for key, override in pairs(overrides or {}) do value[key] = override end
	return value
end

local FRESH = { layouts = { entry("fresh_one") } }
local CACHED = { layouts = { entry("cached_one") } }
local SHIPPED = { layouts = { entry("shipped_one") } }

--- Ports of one refresh. answers: the responses in order, each one a list of
--- { status, body, err, headers, report }; twice repeats a callback.
local function ports(options)
	local seen = { requests = {}, writes = {}, outcomes = {} }
	local answers = options.answers or {}
	seen.deps = {
		bundled_index = SHIPPED,
		decode_json = Json.decode,
		read_cache = function() return options.cache end,
		write_cache = function(text, etag)
			seen.writes[#seen.writes + 1] = { text, etag }
			if options.write_fails then return false, options.write_fails end
			return true
		end,
		transport = { get = function(url, headers, timeout_ms, callback)
			seen.requests[#seen.requests + 1] = { url = url, etag = headers["If-None-Match"], timeout_ms = timeout_ms }
			local answer = table.remove(answers, 1) or { 500 }
			for _ = 1, options.twice and 2 or 1 do
				callback(answer[1], answer[2], answer[3], answer[4], answer[5])
			end
		end },
	}
	return seen
end

local function refresh(options)
	local seen = ports(options)
	Catalogue.refresh(SETTINGS, seen.deps, function(outcome) seen.outcomes[#seen.outcomes + 1] = outcome end)
	return seen
end

local CACHE = { text = Json.encode(CACHED), etag = '"v1"' }
local TEXT = Json.encode(FRESH)

local function register_refresh(helpers)
	helpers.describe("catalogue refresh (catalogue-refresh-acquire)", function()
		helpers.it("asks the registry with the cached validator and stores what it serves", function()
			local seen = refresh({ cache = CACHE, answers = { { 200, TEXT, nil, { etag = '"v2"' } } } })
			helpers.assert_eq(seen.requests, { { url = INDEX_URL, etag = '"v1"', timeout_ms = 1234 } })
			helpers.assert_eq(seen.writes, { { TEXT, '"v2"' } })
			helpers.assert_eq(seen.outcomes,
				{ { index = FRESH, source = "network", etag = '"v2"', store = true, text = TEXT } })
		end)

		helpers.it("reports a cache that could not be written, keeping the fresh index", function()
			local seen = refresh({ write_fails = "disk full", answers = { { 200, TEXT } } })
			helpers.assert_eq(seen.outcomes[1].cache_error, "cannot store the registry index: disk full")
			helpers.assert_eq(seen.outcomes[1].source, "network")
		end)

		helpers.it("sets an unusable cache aside and names why, sending no validator", function()
			for _, case in ipairs({ { "{", "the registry index is not valid JSON" },
				{ string.rep(" ", 4097), "the registry index exceeds the download bound" } }) do
				local seen = refresh({ cache = { text = case[1], etag = '"v1"' }, answers = { { 503 } } })
				helpers.assert_eq(seen.requests[1].etag, nil)
				helpers.assert_eq(seen.outcomes[1].cache_warning, "the cached registry index is unusable: " .. case[2])
				helpers.assert_eq(seen.outcomes[1].source, "bundled")
				helpers.assert_eq(seen.writes, {})
			end
		end)

		helpers.it("treats a missing or non-table cache as no cache, without a warning", function()
			for _, cache in ipairs({ false, "text" }) do
				local seen = refresh({ cache = cache or nil, answers = { { 503 } } })
				helpers.assert_nil(seen.outcomes[1].cache_warning)
				helpers.assert_eq(seen.requests[1].etag, nil)
			end
		end)

		helpers.it("asks once more, without a validator, after a 304 nobody asked for", function()
			local seen = refresh({ answers = { { "304" }, { 200, TEXT } } })
			helpers.assert_eq(#seen.requests, 2)
			helpers.assert_eq(seen.outcomes[1].source, "network")
			seen = refresh({ answers = { { 304 }, { 304 }, { 200, TEXT } } })
			helpers.assert_eq(#seen.requests, 2, "only one retry")
			helpers.assert_eq(seen.outcomes[1].error.code, "not_modified_without_cache")
			seen = refresh({ answers = { { 500 }, { 200, TEXT } } })
			helpers.assert_eq(#seen.requests, 1, "only a 304 is retried")
		end)

		helpers.it("answers once however often the transport calls back", function()
			for _, answer in ipairs({ { 200, TEXT }, { 500 } }) do
				local seen = refresh({ twice = true, answers = { answer } })
				helpers.assert_eq(#seen.outcomes, 1)
				helpers.assert_eq(#seen.requests, 1)
			end
		end)

		helpers.it("hands the transport's error, headers and report to the decision", function()
			local seen = refresh({ answers = { { 0, nil, "dns down", nil, { kind = "offline" } } } })
			helpers.assert_eq(seen.outcomes[1].error, { code = "offline", detail = "dns down", kind = "offline" })
		end)

		helpers.it("shows the clone's own index with no cache or request", function()
			for _, case in ipairs({
				{ SHIPPED, { index = SHIPPED, source = "bundled", store = false } },
				{ { layouts = "x" }, { source = "none", store = false,
					error = { code = "invalid_index", detail = "the registry index has no layouts list" } } },
			}) do
				local outcome
				Catalogue.refresh(SETTINGS, { clone_registry = true, bundled_index = case[1] },
					function(result) outcome = result end)
				helpers.assert_eq(outcome, case[2])
			end
		end)
	end)
end

local function register_bundled_entry(helpers)
	helpers.describe("catalogue shipped entry (catalogue-refresh-acquire)", function()
		helpers.it("is the shipped one only for the very same file, size and checksum", function()
			local shipped = { layouts = { entry("a", { version = "shipped" }) } }
			helpers.assert_eq(Catalogue.bundled_entry(shipped, entry("a")), shipped.layouts[1])
			for _, other in ipairs({ entry("b"), entry("a", { file = "a/z.keylayout" }), entry("a", { size = 5 }),
				entry("a", { sha256 = string.rep("d", 64) }) }) do
				helpers.assert_nil(Catalogue.bundled_entry(shipped, other))
				helpers.assert_eq(select("#", Catalogue.bundled_entry(shipped, other)), 1)
			end
			helpers.assert_nil(Catalogue.bundled_entry(nil, entry("a")))
			helpers.assert_eq(select("#", Catalogue.bundled_entry("x", entry("a"))), 1)
		end)
	end)
end

--- Ports of one acquisition. options: bundled (text|nil), digest (value|false),
--- remote ({ status, body, err, report }), files (path -> body), twice.
local function acquire(subject, options)
	local seen = { reads = {}, requests = {}, answers = {} }
	local shipped = options.shipped == nil and { layouts = { subject } } or options.shipped or nil
	Catalogue.acquire(SETTINGS, subject, {
		bundled_index = shipped,
		read_bundled = function(path)
			seen.reads[#seen.reads + 1] = path
			return options.bundled and options.bundled[path] or nil
		end,
		transport = {
			get = function(url, _, _, callback)
				seen.requests[#seen.requests + 1] = url
				local answer = options.remote or { 404 }
				callback(answer[1], answer[2], answer[3], nil, answer[4])
			end,
			sha256 = function(text, callback)
				local digest = options.digests and options.digests[text] or SHA
				for _ = 1, options.twice and 2 or 1 do
					if digest == "fail" then callback(nil, "no openssl") else callback(digest) end
				end
			end,
		},
	}, function(...) seen.answers[#seen.answers + 1] = { ... } end)
	return seen
end

local FILE = "a/a.keylayout"

local function register_acquire(helpers)
	helpers.describe("catalogue layout bytes (catalogue-refresh-acquire)", function()
		helpers.it("takes the shipped copy, without the network", function()
			local seen = acquire(entry("a"), { bundled = { [FILE] = "body" } })
			helpers.assert_eq(seen.answers, { { true, { text = "body", source = "bundled" } } })
			helpers.assert_eq(seen.reads, { FILE })
			helpers.assert_eq(seen.requests, {})
		end)

		helpers.it("refuses a shipped copy it cannot digest or that is damaged", function()
			local seen = acquire(entry("a"), { bundled = { [FILE] = "body" }, digests = { body = "fail" } })
			helpers.assert_eq(seen.answers, { { false, "cannot digest the shipped layout: no openssl" } })
			seen = acquire(entry("a"), { bundled = { [FILE] = "bodyX" } })
			helpers.assert_eq(seen.answers,
				{ { false, "the shipped copy is damaged: the layout 'a' has 5 bytes instead of 4" } })
			helpers.assert_eq(seen.requests, {})
		end)

		helpers.it("downloads when the shipped copy is another file or unreadable", function()
			for _, options in ipairs({ { bundled = { [FILE] = "body" }, shipped = false }, {},
				{ bundled = { [FILE] = "body" }, shipped = { layouts = { entry("a", { size = 9 }) } } } }) do
				options.remote = { 200, "body" }
				local seen = acquire(entry("a"), options)
				helpers.assert_eq(seen.answers, { { true, { text = "body", source = "network" } } })
				helpers.assert_eq(#seen.requests, 1)
			end
		end)

		helpers.it("passes on a failed download with its report", function()
			local report = { kind = "offline" }
			local seen = acquire(entry("a"), { shipped = false, remote = { 0, nil, "dns", report } })
			helpers.assert_eq(seen.answers,
				{ { false, "dns for https://r.test/o/r/b/f/a/a.keylayout", report } })
		end)

		helpers.it("answers once however often the digest calls back", function()
			local seen = acquire(entry("a"), { bundled = { [FILE] = "body" }, twice = true })
			helpers.assert_eq(#seen.answers, 1)
		end)
	end)
end

local function extended()
	local function file(path, size) return { path = path, file = "a/" .. path, size = size, sha256 = SHA } end
	return entry("a", { extension = { id = "a", name = "A", sha256 = SHA,
		files = { file("manifest.toml", 2), file("a.keylayout", 4) } } })
end

local function register_extension(helpers)
	helpers.describe("catalogue layout extension (catalogue-refresh-acquire)", function()
		helpers.it("adds the extension files to the verified layout", function()
			local seen = acquire(extended(), { bundled = { [FILE] = "body", ["a/manifest.toml"] = "mf" } })
			helpers.assert_eq(seen.answers, { { true, { text = "body", source = "bundled",
				content = { ["manifest.toml"] = "mf", ["a.keylayout"] = "body" } } } })
		end)

		helpers.it("fails as a whole when an extension file cannot be fetched", function()
			local report = { kind = "error" }
			local seen = acquire(extended(), { bundled = { [FILE] = "body" }, remote = { 500, nil, "boom", report } })
			helpers.assert_eq(seen.answers, { { false, "boom", report } })
		end)

		helpers.it("does not fetch the extension of a layout that failed", function()
			local seen = acquire(extended(), { shipped = false, remote = { 404 } })
			helpers.assert_eq(#seen.requests, 1)
			helpers.assert_eq(seen.answers[1][1], false)
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_refresh(helpers)
	register_bundled_entry(helpers)
	register_acquire(helpers)
	register_extension(helpers)
end

return M
