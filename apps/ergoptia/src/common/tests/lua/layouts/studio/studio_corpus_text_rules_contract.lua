--- common/tests/lua/layouts/studio/studio_corpus_text_rules_contract.lua

--- ==============================================================================
--- MODULE: Studio Corpus Text Rules Contract
--- DESCRIPTION:
--- The rules of common/layouts/engine/composer/studio_corpus_text.lua that the
--- registry replay does not reach: every setting and request bound on both
--- sides, each failed step of a download with its exact reason, what is deleted
--- and when, and who is answered when several reads wait for one file.
--- ==============================================================================

local M = {}

local CorpusText = require("layouts.engine.composer.studio_corpus_text")
local RepoPaths = require("core.text._generated.repo_paths")

local SHA = string.rep("0a", 32)
local OTHER = string.rep("1b", 32)
local FOLDER = "/cache/texts/"
local FILE = FOLDER .. SHA .. ".txt"
local TEMP = FILE .. ".download"
local URL = "https://r.test/corpus/a.txt"
local SETTINGS = { folder = "x", cache_folder = "texts", max_bytes = 10, failure = "e_text" }

local function defaults(field, value)
	local studio = { corpus_text_cache_folder = "texts_1", max_corpus_text_bytes = 10,
		failures = { corpus_text = "e_text" } }
	if field then studio[field] = value end
	return { studio = studio }
end

--- Runs a body with the paths manifest's corpus folder replaced.
local function with_corpus_folder(folder, body)
	local saved = RepoPaths.ids.corpus
	RepoPaths.ids.corpus = folder
	local ok, err = pcall(body)
	RepoPaths.ids.corpus = saved
	if not ok then error(err, 0) end
end

local function register_settings(helpers)
	helpers.describe("corpus text settings (studio-corpus-text-rules)", function()
		helpers.it("takes the folder that holds the corpus folder", function()
			with_corpus_folder("a/b/corpus", function()
				helpers.assert_eq({ CorpusText.settings(defaults()) },
					{ { folder = "a/b", cache_folder = "texts_1", max_bytes = 10, failure = "e_text" } })
			end)
			for _, folder in ipairs({ "corpus", "a/corpus/x", "a/texts", 7 }) do
				with_corpus_folder(folder, function()
					helpers.assert_eq({ CorpusText.settings(defaults()) },
						{ nil, "the paths manifest's corpus folder is not named corpus" })
				end)
			end
		end)

		helpers.it("refuses defaults it cannot use", function()
			local no_studio = "the layout defaults have no studio table"
			for _, data in ipairs({ {}, { studio = "x" } }) do
				helpers.assert_eq({ CorpusText.settings(data) }, { nil, no_studio })
			end
			helpers.assert_eq({ CorpusText.settings(nil) }, { nil, no_studio })
			helpers.assert_eq({ CorpusText.settings("x") }, { nil, no_studio })
			local bound = "the studio max_corpus_text_bytes is not a positive integer"
			local code = "the studio failures name no corpus_text code"
			local folder = "the studio corpus_text_cache_folder is not a plain name"
			for _, case in ipairs({
				{ "corpus_text_cache_folder", 7, folder }, { "corpus_text_cache_folder", "a/b", folder },
				{ "corpus_text_cache_folder", "", folder },
				{ "max_corpus_text_bytes", "10", bound }, { "max_corpus_text_bytes", 0, bound },
				{ "max_corpus_text_bytes", -2, bound }, { "max_corpus_text_bytes", 1.5, bound },
				{ "failures", "x", code }, { "failures", {}, code }, { "failures", { corpus_text = 7 }, code },
				{ "failures", { corpus_text = "Bad" }, code },
			}) do
				helpers.assert_eq({ CorpusText.settings(defaults(case[1], case[2])) }, { nil, case[3] })
			end
			helpers.assert_eq(CorpusText.settings(defaults("max_corpus_text_bytes", 1)).max_bytes, 1)
		end)
	end)
end

local function request(field, value)
	local payload = { path = "corpus/fr/a_b-1.v2.txt", sha256 = SHA, bytes = 10 }
	if field then payload[field] = value end
	return { CorpusText.check(SETTINGS, payload) }
end

local function register_check(helpers)
	helpers.describe("corpus text request (studio-corpus-text-rules)", function()
		helpers.it("accepts a text path, its digest and a size within the bound", function()
			helpers.assert_eq(request(), { { path = "corpus/fr/a_b-1.v2.txt", sha256 = SHA, bytes = 10, ext = "txt",
				refresh = false } })
			helpers.assert_eq(request("path", "corpus/b.tsv")[1].ext, "tsv")
			helpers.assert_eq(request("bytes", 1)[1].bytes, 1)
			helpers.assert_eq(request("refresh", true)[1].refresh, true)
			helpers.assert_eq(request("refresh", false)[1].refresh, false)
		end)

		helpers.it("says why it refuses one", function()
			local path = "the path does not name a corpus text"
			local sha = "the SHA-256 is not 64 lower case hex digits"
			local size = "the size is not a whole number within the corpus text bound"
			for _, case in ipairs({
				{ "path", 7, path }, { "path", "corpus/a.exe", path }, { "path", "x/corpus/a.txt", path },
				{ "path", "corpus/a.txt/", path }, { "path", "corpus/a b.txt", path },
				{ "path", "corpus/../a.txt", path }, { "path", "corpus//a.txt", path },
				{ "sha256", 7, sha }, { "sha256", SHA:sub(2), sha }, { "sha256", SHA .. "0", sha },
				{ "sha256", SHA:upper(), sha },
				{ "bytes", "5", size }, { "bytes", 0, size }, { "bytes", 2.5, size }, { "bytes", 11, size },
				{ "refresh", "yes", "refresh is not a boolean" },
			}) do
				helpers.assert_eq(request(case[1], case[2]), { nil, case[3] })
			end
			helpers.assert_eq({ CorpusText.check(SETTINGS, "x") }, { nil, "the corpus text request is not a table" })
		end)
	end)
end

--- Ports over a memory disk. options change one port's outcome each.
local function world(options)
	options = options or {}
	local seen = { files = options.files or {}, deleted = {}, downloads = {}, dirs = {}, levels = {}, reads = {} }
	seen.env = {
		settings = SETTINGS, cache_dir = "/cache/",
		url = function(path) return "https://r.test/" .. path end,
		size = function(path) return seen.files[path] and #seen.files[path] or nil end,
		read_bounded = function(path, max_bytes)
			seen.reads[#seen.reads + 1] = { path, max_bytes }
			if options.read then return options.read(path) end
			return seen.files[path], "ok"
		end,
		ensure_dir = function(dir)
			seen.dirs[#seen.dirs + 1] = dir
			if options.no_dir then return false, "EACCES" end
			return true
		end,
		delete = function(path)
			seen.deleted[#seen.deleted + 1] = path
			if options.undeletable == path then return false end
			seen.files[path] = nil
			return true
		end,
		rename = function(from, to)
			if options.no_rename then return false, "EXDEV" end
			seen.files[to], seen.files[from] = seen.files[from], nil
			return true
		end,
		download = function(url, path, max_bytes, done)
			seen.downloads[#seen.downloads + 1] = { url, path, max_bytes, done }
			if not options.pending then
				if options.failed then return done(false, options.failed[1], options.failed[2]) end
				seen.files[path] = options.body or "body"
				done(true)
			end
		end,
		log = function(level) seen.levels[#seen.levels + 1] = level end,
	}
	seen.texts = CorpusText.new(seen.env)
	--- One read; returns the list its answers are appended to.
	function seen.read(overrides)
		local payload = { path = "corpus/a.txt", sha256 = SHA, bytes = 4 }
		for key, value in pairs(overrides or {}) do payload[key] = value end
		local answers = {}
		seen.texts.read(payload, function(...) answers[#answers + 1] = { ... } end)
		return answers
	end
	return seen
end

local function register_read(helpers)
	helpers.describe("corpus text read (studio-corpus-text-rules)", function()
		helpers.it("requires every port and a folder with a trailing slash", function()
			CorpusText._reset()
			for _, port in ipairs({ "url", "size", "read_bounded", "ensure_dir", "delete", "rename", "download", "log" }) do
				local env = world().env
				env[port] = nil
				local ok, err = pcall(CorpusText.new, env)
				helpers.assert_eq(ok, false, port)
				helpers.assert_contains(tostring(err), "env." .. port .. " is required")
			end
			for _, dir in ipairs({ "/cache", 7 }) do
				local env = world().env
				env.cache_dir = dir
				local ok, err = pcall(CorpusText.new, env)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "env.cache_dir must be a folder")
			end
			helpers.assert_eq(world().texts.path({ sha256 = SHA, ext = "tsv" }), FOLDER .. SHA .. ".tsv")
			for _, field in ipairs({ "log", "cache_dir" }) do
				local env = world().env
				env[field] = false
				local ok, err = pcall(function()
					local built = CorpusText.new(env)
					return built
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "studio_corpus_text_rules_contract.lua", "the wiring is blamed")
			end
		end)

		helpers.it("answers a refused request without touching the disk", function()
			CorpusText._reset()
			local seen = world()
			helpers.assert_eq(seen.read({ bytes = 0 }),
				{ { false, "e_text", "the size is not a whole number within the corpus text bound" } })
			helpers.assert_eq(seen.levels, { "warn" })
			helpers.assert_eq(seen.dirs, {})
		end)

		helpers.it("downloads through a temporary file, replacing the previous copy", function()
			CorpusText._reset()
			local seen = world()
			helpers.assert_eq(seen.read(), { { true, "body" } })
			helpers.assert_eq(seen.dirs, { FOLDER })
			helpers.assert_eq(seen.deleted, { TEMP, FILE })
			helpers.assert_eq({ seen.downloads[1][1], seen.downloads[1][2], seen.downloads[1][3] }, { URL, TEMP, 4 })
			helpers.assert_eq(seen.reads, { { FILE, 4 } })
			helpers.assert_eq(seen.levels, { "start", "success" })
		end)

		helpers.it("serves a cached file of the right size without a download", function()
			CorpusText._reset()
			local seen = world({ files = { [FILE] = "kept" } })
			helpers.assert_eq(seen.read(), { { true, "kept" } })
			helpers.assert_eq(seen.downloads, {})
			helpers.assert_eq(seen.levels, {})
		end)

		helpers.it("downloads again a cached file it cannot read, saying so", function()
			for _, bad in ipairs({ { nil, "denied" }, { "kept", "too_large" }, { "cut", "ok" }, { 4, "ok" } }) do
				CorpusText._reset()
				local first = true
				local seen
				seen = world({ files = { [FILE] = "kept" }, read = function(path)
					if first then
						first = false
						return bad[1], bad[2]
					end
					return seen.files[path], "ok"
				end })
				helpers.assert_eq(seen.read(), { { true, "body" } })
				helpers.assert_eq(seen.levels, { "warn", "start", "success" })
			end
		end)
	end)
end

local function register_failures(helpers)
	helpers.describe("corpus text failed download (studio-corpus-text-rules)", function()
		helpers.it("answers each failed step with its reason and removes the temporary file", function()
			local cleared = "cannot clear the previous copy of " .. FILE
			for _, case in ipairs({
				{ { no_dir = true }, "cannot create " .. FOLDER .. ": EACCES", 0 },
				{ { undeletable = TEMP }, cleared, 0 },
				{ { undeletable = FILE }, cleared, 0 },
				{ { failed = { "HTTP 500" } }, "HTTP 500 (" .. URL .. ")", 1 },
				{ { failed = {} }, "the download failed (" .. URL .. ")", 1 },
				{ { body = "bodies" }, URL .. " has 6 bytes instead of 4", 1 },
				{ { no_rename = true }, "cannot rename " .. TEMP .. ": EXDEV", 1 },
				{ { read = function() return nil, "denied", "why" end }, FILE .. " could not be read (denied why)", 1 },
			}) do
				CorpusText._reset()
				local seen = world(case[1])
				helpers.assert_eq(seen.read(), { { false, "e_text", case[2] } })
				helpers.assert_eq(#seen.downloads, case[3], case[2])
				helpers.assert_eq(seen.deleted[#seen.deleted], TEMP, case[2])
				helpers.assert_eq(seen.levels, { "start", "error" }, case[2])
			end
		end)

		helpers.it("names a missing size and logs an offline machine as information", function()
			CorpusText._reset()
			local seen = world({ pending = true })
			local answers = seen.read()
			seen.downloads[1][4](true)
			helpers.assert_eq(answers, { { false, "e_text", URL .. " has nil bytes instead of 4" } })
			CorpusText._reset()
			seen = world({ failed = { "dns", { kind = "offline" } } })
			seen.read()
			helpers.assert_eq(seen.levels, { "start", "info" })
		end)
	end)
end

local function register_waiting(helpers)
	helpers.describe("corpus text shared download (studio-corpus-text-rules)", function()
		helpers.it("answers every read of a file, once, in order, then forgets them", function()
			CorpusText._reset()
			local seen = world({ pending = true })
			local order = {}
			for index = 1, 3 do
				seen.texts.read({ path = "corpus/a.txt", sha256 = SHA, bytes = 4, refresh = index == 2 },
					function(ok, code) order[#order + 1] = { index, ok, code } end)
			end
			local other = seen.read({ sha256 = OTHER })
			helpers.assert_eq(#seen.downloads, 2, "one download per file")
			seen.downloads[1][4](false, "x")
			helpers.assert_eq(order, { { 1, false, "e_text" }, { 2, false, "e_text" }, { 3, false, "e_text" } })
			helpers.assert_eq(other, {})
			seen.read()
			helpers.assert_eq(#seen.downloads, 3, "a settled file is downloaded anew")
			seen.downloads[1][4](false, "again")
			helpers.assert_eq(#order, 3)
		end)

		helpers.it("forgets the waiting reads on reset", function()
			CorpusText._reset()
			local seen = world({ pending = true })
			seen.read()
			CorpusText._reset()
			seen.read()
			helpers.assert_eq(#seen.downloads, 2)
			CorpusText._reset()
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_settings(helpers)
	register_check(helpers)
	register_read(helpers)
	register_failures(helpers)
	register_waiting(helpers)
end

return M
