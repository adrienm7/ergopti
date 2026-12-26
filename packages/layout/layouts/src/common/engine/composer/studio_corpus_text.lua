--- _shared/layouts/engine/composer/studio_corpus_text.lua

--- ==============================================================================
--- MODULE: Ergopti Studio Built-in Corpus Texts
--- DESCRIPTION:
--- Reads the text of a built-in corpus for the Studio page's « Typed with the
--- Ergopti+ shortcuts » (LAYOUT_ANALYSIS_HOST.loadCorpusText). The app ships the
--- corpus tables but no text (27 MB, packages/analysis/analyzer/docs/layout-analysis.md, « Built-in
--- texts in the app »), so the host downloads the text from this repository
--- (the parent of the paths manifest's corpus folder, which holds it at its
--- public URL corpus/<file>) into its cache folder, once, and hands the page its
--- bytes; the
--- page checks them against the size and SHA-256 the codegen pinned. Shared by
--- the macOS and Linux drivers through their layout registries; Windows'
--- editor_window.ahk applies the same rules.
---
--- FEATURES & RATIONALE:
--- 1. A strict request: the path can only name a .txt or .tsv file under
---    corpus/, the SHA-256 is 64 hex digits and the size a whole number within
---    the defaults' bound (_shared/layouts/data/defaults.json studio).
--- 2. One cache file per text, named by its SHA-256 (<cache>/<folder>/<sha256>
---    .<ext>): a text the site changes is a new file, never a stale one. Without
---    refresh a cached file of the right size is read as it is; the page asks
---    again with refresh when its digest does not match.
--- 3. A download goes to a temporary file, is checked for its size, then
---    renamed into place, so a cut download never becomes a cached text. Two
---    reads of the same text share one download.
--- 4. Fail fast: every refusal answers the defaults' corpus_text code with the
---    reason, and logs it; nothing falls back to another text.
--- 5. PURE Lua: the driver injects its file, URL and download ports.
--- ==============================================================================

local M = {}

local RepoPaths = require("core.text.engine.repo_paths")

-- The extensions a built-in corpus text has (tools/codegen/layouts/codegen-layout-analysis-data-js.cjs).
local EXTENSIONS = { txt = true, tsv = true }
-- A refusal code the page receives.
local CODE = "^[a-z_]+$"

-- The reads waiting for one download, by cache file: path -> { on_done, ... }.
local _waiting = {}





-- ===========================
-- ===========================
-- ======= 1/ Settings =======
-- ===========================
-- ===========================

--- Validates the corpus text fields of the studio table of the layout defaults.
--- @param layout_defaults table Decoded _shared/layouts/data/defaults.json.
--- @return table|nil settings { folder, cache_folder, max_bytes, failure }
--- @return string|nil error
function M.settings(layout_defaults)
	local studio = type(layout_defaults) == "table" and layout_defaults.studio or nil
	if type(studio) ~= "table" then return nil, "the layout defaults have no studio table" end
	local cache_folder = studio.corpus_text_cache_folder
	if type(cache_folder) ~= "string" or not cache_folder:match("^[a-z0-9_]+$") then
		return nil, "the studio corpus_text_cache_folder is not a plain name"
	end
	-- A text's path is its public URL, corpus/<file>: the repository folder it
	-- is downloaded from is the parent of the manifest's corpus folder.
	local folder = type(RepoPaths.ids.corpus) == "string" and RepoPaths.ids.corpus:match("^(.+)/corpus$") or nil
	if not folder then return nil, "the paths manifest's corpus folder is not named corpus" end
	local max_bytes = studio.max_corpus_text_bytes
	if type(max_bytes) ~= "number" or max_bytes <= 0 or max_bytes % 1 ~= 0 then
		return nil, "the studio max_corpus_text_bytes is not a positive integer"
	end
	local failures = studio.failures
	local failure = type(failures) == "table" and failures.corpus_text or nil
	if type(failure) ~= "string" or not failure:match(CODE) then
		return nil, "the studio failures name no corpus_text code"
	end
	return {
		folder = folder,
		cache_folder = cache_folder,
		max_bytes = max_bytes,
		failure = failure,
	}, nil
end

--- Checks one request of the page.
--- @param settings table From M.settings.
--- @param payload any { path, sha256, bytes, refresh }
--- @return table|nil request { path, sha256, bytes, ext, refresh }
--- @return string|nil detail Why it is refused.
function M.check(settings, payload)
	if type(payload) ~= "table" then return nil, "the corpus text request is not a table" end
	local path = payload.path
	local ext = type(path) == "string" and path:match("^corpus/[%w_%-/%.]+%.(%a+)$") or nil
	if not ext or not EXTENSIONS[ext] or path:find("..", 1, true) or path:find("//", 1, true) then
		return nil, "the path does not name a corpus text"
	end
	local sha256 = payload.sha256
	if type(sha256) ~= "string" or #sha256 ~= 64 or sha256:find("[^0-9a-f]") then
		return nil, "the SHA-256 is not 64 lower case hex digits"
	end
	local bytes = payload.bytes
	if type(bytes) ~= "number" or bytes < 1 or bytes % 1 ~= 0 or bytes > settings.max_bytes then
		return nil, "the size is not a whole number within the corpus text bound"
	end
	if payload.refresh ~= nil and type(payload.refresh) ~= "boolean" then
		return nil, "refresh is not a boolean"
	end
	return { path = path, sha256 = sha256, bytes = bytes, ext = ext, refresh = payload.refresh == true }, nil
end





-- =====================================
-- =====================================
-- ======= 2/ Cache and download =======
-- =====================================
-- =====================================

--- Creates the read operation over a driver's ports.
--- env: settings (M.settings), cache_dir (the driver's cache folder, with a
---   trailing slash), url(path) -> the download URL of a path of settings.folder,
---   size(path) -> bytes|nil (nil when absent), read_bounded(path, max_bytes)
---   -> bytes|nil, status, detail, ensure_dir(dir) -> ok, err,
---   delete(path) -> ok, rename(from, to) -> ok, err (to is absent),
---   download(url, path, max_bytes, done(ok, detail, report)) writes the response to
---   path, report being the managed-network report of an unanswered request,
---   log(level, message, ...).
--- @param env table
--- @return table { read(payload, on_done), path(request) }
function M.new(env)
	local settings = env.settings
	for _, port in ipairs({ "url", "size", "read_bounded", "ensure_dir", "delete", "rename", "download", "log" }) do
		if type(env[port]) ~= "function" then error("studio_corpus_text.new: env." .. port .. " is required", 2) end
	end
	if type(env.cache_dir) ~= "string" or env.cache_dir:sub(-1) ~= "/" then
		error("studio_corpus_text.new: env.cache_dir must be a folder with a trailing slash", 2)
	end
	local operations = {}
	local folder = env.cache_dir .. settings.cache_folder .. "/"

	--- The cache file of a checked request.
	--- @param request table From M.check.
	--- @return string
	function operations.path(request)
		return folder .. request.sha256 .. "." .. request.ext
	end

	-- Reads the cache file, of the request's exact size.
	local function read_cached(file, request)
		local bytes, status, detail = env.read_bounded(file, request.bytes)
		if type(bytes) ~= "string" or status ~= "ok" or #bytes ~= request.bytes then
			return nil, string.format("%s could not be read (%s %s)", file, tostring(status), tostring(detail))
		end
		return bytes, nil
	end

	-- Answers every read waiting for this file.
	local function settle(file, ok, bytes_or_detail)
		local callbacks = _waiting[file] or {}
		_waiting[file] = nil
		for _, on_done in ipairs(callbacks) do
			if ok then on_done(true, bytes_or_detail) else on_done(false, settings.failure, bytes_or_detail) end
		end
	end

	-- Downloads the text to a temporary file, checks its size and renames it into place.
	local function download(file, request)
		local url = env.url(request.path)
		local temp = file .. ".download"
		local function fail(detail, report)
			env.delete(temp)
			-- A missing network is no fault (maintainer report 2026-12-18): the page
			-- says so, and INFO keeps the errors file for real failures.
			local offline = type(report) == "table" and report.kind == "offline"
			env.log(offline and "info" or "error", "The built-in corpus text %s was not downloaded: %s.", request.path, detail)
			settle(file, false, detail)
		end
		env.log("start", "Downloading the built-in corpus text %s.", request.path)
		local prepared, prepare_err = env.ensure_dir(folder)
		if not prepared then return fail("cannot create " .. folder .. ": " .. tostring(prepare_err)) end
		if not env.delete(temp) or not env.delete(file) then
			return fail("cannot clear the previous copy of " .. file)
		end
		env.download(url, temp, request.bytes, function(ok, detail, report)
			if not ok then return fail(tostring(detail or "the download failed") .. " (" .. url .. ")", report) end
			local size = env.size(temp)
			if size ~= request.bytes then
				return fail(string.format("%s has %s bytes instead of %d", url, tostring(size), request.bytes))
			end
			local renamed, rename_err = env.rename(temp, file)
			if not renamed then return fail("cannot rename " .. temp .. ": " .. tostring(rename_err)) end
			local bytes, read_err = read_cached(file, request)
			if not bytes then return fail(read_err) end
			env.log("success", "Downloaded the built-in corpus text %s (%d bytes).", request.path, #bytes)
			settle(file, true, bytes)
		end)
	end

	--- Reads the text of a built-in corpus: the cached file of the right size,
	--- else (or with refresh) a fresh download.
	--- @param payload table { path, sha256, bytes, refresh }
	--- @param on_done function on_done(true, bytes) or on_done(false, code, detail)
	function operations.read(payload, on_done)
		local request, refusal = M.check(settings, payload)
		if not request then
			env.log("warn", "Refused a built-in corpus text request: %s.", refusal)
			on_done(false, settings.failure, refusal)
			return
		end
		local file = operations.path(request)
		if _waiting[file] then
			table.insert(_waiting[file], on_done)
			return
		end
		if not request.refresh and env.size(file) == request.bytes then
			local bytes, read_err = read_cached(file, request)
			if bytes then
				on_done(true, bytes)
				return
			end
			env.log("warn", "The cached built-in corpus text is downloaded again: %s.", read_err)
		end
		_waiting[file] = { on_done }
		download(file, request)
	end

	return operations
end

--- Test seam: forgets the reads waiting for a download.
function M._reset()
	_waiting = {}
end

return M
