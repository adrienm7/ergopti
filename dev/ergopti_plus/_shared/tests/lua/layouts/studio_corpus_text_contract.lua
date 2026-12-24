--- _shared/tests/lua/layouts/studio_corpus_text_contract.lua

--- ==============================================================================
--- MODULE: Studio Corpus Text Contract
--- DESCRIPTION:
--- The macOS and Linux drivers replay the same read of a built-in corpus's text
--- for Ergopti Studio (_shared/layouts/engine/composer/studio_corpus_text.lua)
--- through their layout registry's studio_corpus_text: the download from the
--- repository's corpus parent folder on the registry's branch, the temporary file
--- renamed into the cache folder under the text's SHA-256, the cached read
--- without a download, the fresh download on refresh or a damaged cache, the
--- refusal of a download of the wrong size or a failed one, of a malformed
--- request, and one download for two reads of the same text.
--- ==============================================================================

local M = {}

local BODY = "Longtemps, je me suis couché de bonne heure.\n"
local SHA256 = string.rep("ab", 32)
local CACHE = "/cache/"
local FILE = CACHE .. "studio_corpus/" .. SHA256 .. ".txt"
local PATH = "corpus/original/fr/swann.txt"

--- An in-memory cache folder and site.
--- @param served table|nil url suffix -> body (false: a failed download).
--- @return table fakes { files, downloads, dirs, deferred, ports }
local function fakes(served)
	local state = { files = {}, downloads = {}, dirs = {}, deferred = nil }
	state.served = served or { [PATH] = BODY }
	state.ports = {
		cache_dir = function() return CACHE end,
		size = function(path)
			local text = state.files[path]
			return type(text) == "string" and #text or nil
		end,
		read_bounded = function(path, max_bytes)
			local text = state.files[path]
			if text == nil then return nil, "absent", nil end
			if #text > max_bytes then return nil, "too_large", nil end
			return text, "ok", nil
		end,
		ensure_dir = function(dir)
			state.dirs[#state.dirs + 1] = dir
			return true, nil
		end,
		delete = function(path)
			state.files[path] = nil
			return true
		end,
		rename = function(from, to)
			if state.files[to] ~= nil then return false, "EEXIST" end
			state.files[to], state.files[from] = state.files[from], nil
			return true, nil
		end,
		download = function(url, path, max_bytes, done)
			state.downloads[#state.downloads + 1] = { url = url, path = path, max_bytes = max_bytes }
			local function answer()
				for suffix, body in pairs(state.served) do
					if url:sub(-#suffix) == suffix then
						if body == false then return done(false, "HTTP 404", state.report) end
						state.files[path] = body
						return done(true, nil)
					end
				end
				done(false, "no such URL")
			end
			if state.defer then state.deferred = answer else answer() end
		end,
	}
	return state
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
--- @param read function read(payload, ports, on_done): the driver's
---   layout_registry.studio_corpus_text with deps carrying these ports
---   (read_bounded and delete as the registry's, the others as its
---   studio_corpus_text table).
--- @param url_prefix string The download URL of the corpus folder's parent
---   on the driver's registry branch, with its trailing slash.
--- @param logger_name string Module name of the logger the driver's registry writes to.
function M.run(helpers, read, url_prefix, logger_name)
	local CorpusText = require("layouts.engine.composer.studio_corpus_text")

	local function ask(state, overrides)
		local payload = { path = PATH, sha256 = SHA256, bytes = #BODY, refresh = false }
		for key, value in pairs(overrides or {}) do payload[key] = value end
		local answer
		read(payload, state.ports, function(...) answer = { ... } end)
		return answer
	end

	helpers.describe("Ergopti Studio built-in corpus texts (studio-corpus-text)", function()
		helpers.it("downloads a text from the corpus folder into the cache folder, then reads it there", function()
			CorpusText._reset()
			local state = fakes()
			local answer = ask(state)
			helpers.assert_eq(answer, { true, BODY })
			helpers.assert_eq(#state.downloads, 1)
			helpers.assert_eq(state.downloads[1].url, url_prefix .. PATH)
			helpers.assert_eq(state.downloads[1].path, FILE .. ".download")
			helpers.assert_eq(state.downloads[1].max_bytes, #BODY)
			helpers.assert_eq(state.dirs, { CACHE .. "studio_corpus/" })
			helpers.assert_eq(state.files[FILE], BODY)
			helpers.assert_true(state.files[FILE .. ".download"] == nil, "the temporary file is renamed")
			helpers.assert_eq(ask(state), { true, BODY })
			helpers.assert_eq(#state.downloads, 1, "a cached text of the right size is read as it is")
		end)

		helpers.it("downloads again on refresh and over a cached file of another size", function()
			CorpusText._reset()
			local state = fakes()
			state.files[FILE] = BODY
			helpers.assert_eq(ask(state, { refresh = true }), { true, BODY })
			helpers.assert_eq(#state.downloads, 1, "refresh skips the cache")
			state.files[FILE] = "cut"
			helpers.assert_eq(ask(state), { true, BODY })
			helpers.assert_eq(#state.downloads, 2, "a cached file of another size is downloaded again")
		end)

		helpers.it("refuses a failed download and one of the wrong size, keeping no file", function()
			CorpusText._reset()
			local state = fakes({ [PATH] = false })
			local answer = ask(state)
			helpers.assert_eq(answer[1], false)
			helpers.assert_eq(answer[2], "corpus_text_unavailable")
			helpers.assert_contains(answer[3], "HTTP 404")
			state = fakes({ [PATH] = BODY .. "more" })
			answer = ask(state)
			helpers.assert_eq(answer[1], false)
			helpers.assert_eq(answer[2], "corpus_text_unavailable")
			helpers.assert_contains(answer[3], "bytes instead of")
			helpers.assert_true(state.files[FILE] == nil and state.files[FILE .. ".download"] == nil,
				"a text of the wrong size is neither cached nor left behind")
		end)

		-- Maintainer report 2026-12-18: an offline machine wrote an ERROR.
		for _, case in ipairs({ { kind = "offline", level = "info" }, { kind = "error", level = "error" },
			{ kind = "unavailable", level = "error" }, { level = "error" } }) do
			helpers.it("logs an unanswered download of kind " .. tostring(case.kind) .. " at " .. case.level
				.. " (offline-corpus-text)", function()
				CorpusText._reset()
				local state = fakes({ [PATH] = false })
				state.report = case.kind and { cause = "fixture", kind = case.kind } or nil
				local Logger = require(logger_name)
				local saved, levels = {}, {}
				for _, level in ipairs({ "info", "warn", "error" }) do
					saved[level] = Logger[level]
					Logger[level] = function(_, message)
						if message:find("was not downloaded", 1, true) then levels[#levels + 1] = level end
					end
				end
				local ran, answer = pcall(ask, state)
				for level, original in pairs(saved) do Logger[level] = original end
				if not ran then error(answer, 0) end
				helpers.assert_eq(answer[2], "corpus_text_unavailable", "the page still explains the missing text")
				helpers.assert_eq(levels, { case.level })
			end)
		end

		helpers.it("refuses a malformed request without a download", function()
			CorpusText._reset()
			local state = fakes()
			for _, overrides in ipairs({
				{ path = "corpus/../config.toml" },
				{ path = "corpus/original/fr/swann.exe" },
				{ path = "/etc/passwd.txt" },
				{ path = "corpus//swann.txt" },
				{ sha256 = string.rep("AB", 32) },
				{ sha256 = "abc" },
				{ bytes = 0 },
				{ bytes = 1.5 },
				{ bytes = 16777217 },
				{ refresh = "yes" },
			}) do
				local answer = ask(state, overrides)
				helpers.assert_eq(answer[1], false)
				helpers.assert_eq(answer[2], "corpus_text_unavailable")
			end
			helpers.assert_eq(#state.downloads, 0)
			local answer
			read("corpus", state.ports, function(...) answer = { ... } end)
			helpers.assert_eq(answer[2], "corpus_text_unavailable")
		end)

		helpers.it("answers two reads of one text from one download", function()
			CorpusText._reset()
			local state = fakes()
			state.defer = true
			local first, second
			read({ path = PATH, sha256 = SHA256, bytes = #BODY }, state.ports, function(...) first = { ... } end)
			read({ path = PATH, sha256 = SHA256, bytes = #BODY }, state.ports, function(...) second = { ... } end)
			helpers.assert_eq(#state.downloads, 1)
			helpers.assert_true(first == nil and second == nil)
			state.deferred()
			helpers.assert_eq(first, { true, BODY })
			helpers.assert_eq(second, { true, BODY })
		end)
	end)
end

return M
