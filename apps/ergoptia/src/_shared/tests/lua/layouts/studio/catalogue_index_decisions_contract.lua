--- _shared/tests/lua/layouts/studio/catalogue_index_decisions_contract.lua

--- ==============================================================================
--- MODULE: Catalogue Index Decisions Contract
--- DESCRIPTION:
--- The decisions of _shared/layouts/engine/composer/catalogue.lua on a registry
--- index: which entries are usable, how one response is turned into the index
--- the manager shows (network, cache, shipped, none) with the exact reason the
--- network one is missing, which request headers ride along, and which registry
--- a clone run reads. Both sides of every bound, the exact outcome tables.
--- ==============================================================================

local M = {}

local Catalogue = require("layouts.engine.composer.catalogue")
local Registry = require("layouts.engine.registry.registry_core")
local Json = require("core.text.engine.json")

local MAX = 4096
local SHA = string.rep("c", 64)

local function entry(id, overrides)
	local value = { id = id, file = id .. "/" .. id .. ".keylayout", sha256 = SHA, size = 3, version = "1.0" }
	for key, override in pairs(overrides or {}) do value[key] = override end
	return value
end

local FRESH = { layouts = { entry("ergol") } }
local CACHED = { layouts = { entry("cached_one") } }
local SHIPPED = { layouts = { entry("shipped_one") } }

local function extended()
	local function file(path) return { path = path, file = "ext/" .. path, size = 1, sha256 = SHA } end
	return entry("ext", { extension = { id = "ext", name = "Ext", sha256 = SHA,
		files = { file("manifest.toml"), file("ext.keylayout") } } })
end

local function body(index) return Json.encode(index) end

local function register_index(helpers)
	helpers.describe("catalogue index validation (catalogue-index-decisions)", function()
		helpers.it("accepts usable indexes", function()
			for _, index in ipairs({ { layouts = {} }, { layouts = { entry("a"), entry("b") } }, { layouts = { extended() } } }) do
				helpers.assert_eq({ Catalogue.validate_index(index) }, { true })
			end
		end)

		helpers.it("refuses an index or an entry it cannot use, naming it", function()
			local no_list = "the registry index has no layouts list"
			local bad_fields = "the registry entry of 'x' has no usable file, checksum, size or version"
			for _, case in ipairs({
				{ nil, no_list }, { "text", no_list }, { {}, no_list }, { { layouts = "x" }, no_list },
				{ { layouts = { entry("a"), "b" } }, "layout 2 of the registry index has no valid id" },
				{ { layouts = { entry("Bad") } }, "layout 1 of the registry index has no valid id" },
				{ { layouts = { entry("a"), entry("a") } }, "the registry index lists 'a' twice" },
				{ { layouts = { entry("x", { file = 1 }) } }, bad_fields },
				{ { layouts = { entry("x", { sha256 = 1 }) } }, bad_fields },
				{ { layouts = { entry("x", { size = "3" }) } }, bad_fields },
				{ { layouts = { entry("x", { version = 2 }) } }, bad_fields },
				{ { layouts = { entry("x", { extension = {} }) } }, "invalid layout extension inventory" },
			}) do
				helpers.assert_eq({ Catalogue.validate_index(case[1]) }, { false, case[2] })
			end
		end)

		helpers.it("decodes a text up to its bound and says why it refuses one", function()
			local text = body(FRESH)
			local index, code, detail = Catalogue.decode_index(text, Json.decode, #text)
			helpers.assert_eq(index, FRESH)
			helpers.assert_nil(code)
			helpers.assert_nil(detail)
			local function refused(input, decode, max_bytes)
				return { Catalogue.decode_index(input, decode, max_bytes) }
			end
			local invalid = Catalogue.ERROR_INVALID_INDEX
			helpers.assert_eq(refused(nil, Json.decode, MAX), { nil, invalid, "no index text" })
			helpers.assert_eq(refused(12, Json.decode, MAX), { nil, invalid, "no index text" })
			helpers.assert_eq(refused(text, Json.decode, #text - 1),
				{ nil, Catalogue.ERROR_TOO_LARGE, "the registry index exceeds the download bound" })
			local not_json = { nil, invalid, "the registry index is not valid JSON" }
			helpers.assert_eq(refused("<html>", function() error("boom") end, MAX), not_json)
			helpers.assert_eq(refused("7", function() return 7 end, MAX), not_json)
			helpers.assert_eq(refused("{}", Json.decode, MAX),
				{ nil, invalid, "the registry index has no layouts list" })
		end)
	end)
end

local function register_headers(helpers)
	helpers.describe("catalogue headers (catalogue-index-decisions)", function()
		helpers.it("finds a response header whatever its case, never an empty or non-text one", function()
			helpers.assert_eq(Catalogue.header({ ETag = "v" }, "etag"), "v")
			helpers.assert_eq(Catalogue.header({ etag = "v" }, "ETAG"), "v")
			for _, headers in ipairs({ { etag = "" }, { etag = 5 }, { other = "v" }, { [1] = "v" }, {} }) do
				helpers.assert_nil(Catalogue.header(headers, "etag"))
			end
			helpers.assert_nil(Catalogue.header(nil, "etag"))
			helpers.assert_nil(Catalogue.header("etag: v", "etag"))
			helpers.assert_eq(select("#", Catalogue.header(nil, "etag")), 1, "a missing header is one nil value")
			helpers.assert_eq(select("#", Catalogue.header({}, "etag")), 1)
		end)

		helpers.it("sends the user agent and the cached validator only when there is one", function()
			helpers.assert_eq(Catalogue.request_headers('"v1"'),
				{ ["User-Agent"] = Registry.USER_AGENT, ["If-None-Match"] = '"v1"' })
			for _, etag in ipairs({ "", 4 }) do
				helpers.assert_eq(Catalogue.request_headers(etag), { ["User-Agent"] = Registry.USER_AGENT })
			end
			helpers.assert_eq(Catalogue.request_headers(nil), { ["User-Agent"] = Registry.USER_AGENT })
		end)
	end)
end

local function resolve(response, cached, bundled)
	return Catalogue.resolve_index(response, cached, bundled, Json.decode, MAX)
end

local function register_success(helpers)
	helpers.describe("catalogue response: an index to show (catalogue-index-decisions)", function()
		helpers.it("stores a fresh index with its ETag and the exact bytes", function()
			local text = body(FRESH)
			local response = { status = "200", body = text, headers = { ETag = '"v2"' } }
			helpers.assert_eq(resolve(response, { index = CACHED, etag = '"v1"' }, SHIPPED),
				{ index = FRESH, source = "network", etag = '"v2"', store = true, text = text })
		end)

		helpers.it("reuses the cached index on a 304, storing nothing", function()
			helpers.assert_eq(resolve({ status = 304 }, { index = CACHED, etag = '"v1"' }, SHIPPED),
				{ index = CACHED, source = "cache", etag = '"v1"', store = false })
		end)

		helpers.it("falls back to cache, then shipped, then nothing, with the reason", function()
			local response = { status = 500 }
			local failure = { code = "http", detail = "HTTP 500" }
			helpers.assert_eq(resolve(response, { index = CACHED, etag = '"v1"' }, SHIPPED),
				{ index = CACHED, source = "cache", etag = '"v1"', store = false, error = failure })
			for _, cached in ipairs({ false, { index = "broken" } }) do
				helpers.assert_eq(resolve(response, cached or nil, SHIPPED),
					{ index = SHIPPED, source = "bundled", store = false, error = failure })
			end
			helpers.assert_eq(resolve(response, nil, "broken"), { source = "none", store = false, error = failure })
			helpers.assert_eq(resolve(response, nil, nil), { source = "none", store = false, error = failure })
		end)
	end)
end

local function register_failures(helpers)
	helpers.describe("catalogue response: why the network index is missing (catalogue-index-decisions)", function()
		helpers.it("names every failure with its stable code", function()
			local silent = "no HTTP response (network, proxy or timeout)"
			local uncached = { code = "not_modified_without_cache",
				detail = "the registry answered 304 although no index is cached" }
			for _, case in ipairs({
				{ { status = 200, body = "{" }, { code = "invalid_index", detail = "the registry index is not valid JSON" } },
				{ { status = 200, body = string.rep(" ", MAX + 1) },
					{ code = "too_large", detail = "the registry index exceeds the download bound" } },
				{ { status = 304 }, uncached },
				{ { status = 404 }, { code = "http", detail = "HTTP 404" } },
				{ { status = 201 }, { code = "http", detail = "HTTP 201" } },
				{ nil, { code = "offline", detail = silent } },
				{ { err = "" }, { code = "offline", detail = silent } },
				{ { status = "x", err = 9 }, { code = "offline", detail = silent } },
				{ { status = 0, err = "dns" }, { code = "offline", detail = "dns" } },
				{ { status = 0, err = "dns", report = { kind = "offline" } },
					{ code = "offline", detail = "dns", kind = "offline" } },
				{ { status = 0, err = "dns", report = { kind = 3 } }, { code = "offline", detail = "dns" } },
				{ { status = 0, err = "dns", report = "offline" }, { code = "offline", detail = "dns" } },
			}) do
				helpers.assert_eq(resolve(case[1], nil, nil).error, case[2])
			end
		end)

		helpers.it("does not take a 304 for a cache that holds no index", function()
			local outcome = resolve({ status = 304 }, { index = "broken", etag = '"v1"' }, SHIPPED)
			helpers.assert_eq(outcome.source, "bundled")
			helpers.assert_eq(outcome.error.code, Catalogue.ERROR_NOT_MODIFIED_WITHOUT_CACHE)
		end)
	end)
end

local function register_source(helpers)
	helpers.describe("catalogue clone source (catalogue-index-decisions)", function()
		helpers.it("lists a folder's changes without taking the index lock", function()
			helpers.assert_eq(Catalogue.registry_changes_args("/c/layouts"), { "--no-optional-locks", "-C", "/c/layouts",
				"status", "--porcelain", "--untracked-files=all", "--", "." })
		end)

		helpers.it("reads the clone only when its folder differs or git cannot say", function()
			for _, case in ipairs({
				{ false, " M a", nil, false, "release" },
				{ true, "  \n", nil, false, "unmodified" },
				{ true, " M a\n", nil, true, "modified" },
				{ true, nil, nil, true, "git_failed" },
				{ true, "", "no git", true, "git_failed" },
			}) do
				helpers.assert_eq({ Catalogue.registry_source(case[1], case[2], case[3]) }, { case[4], case[5] })
			end
		end)

		helpers.it("tells an entry of the home family from the others", function()
			helpers.assert_eq(Catalogue.is_ergopti({ family = "house" }, "house"), true)
			helpers.assert_eq(Catalogue.is_ergopti({ family = "bepo" }, "house"), false)
			helpers.assert_eq(Catalogue.is_ergopti(nil, "house"), false)
			helpers.assert_eq(Catalogue.is_ergopti("house", nil), false)
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_index(helpers)
	register_headers(helpers)
	register_success(helpers)
	register_failures(helpers)
	register_source(helpers)
end

return M
