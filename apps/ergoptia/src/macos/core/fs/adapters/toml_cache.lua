--- core/fs/adapters/toml_cache.lua

--- ==============================================================================
--- MODULE: TOML Hotstring Cache Adapter (Hammerspoon)
--- DESCRIPTION:
--- Disk-backed snapshot cache for the shared TOML hotstring parser. The parser
--- (_shared/core/text/engine/toml_codec/reader.lua) walks every source byte by hand, which is
--- the single biggest contributor to the "Hotstring groups registered" boot
--- phase (~200 ms for the bundled files). This adapter serialises each parsed
--- result into a precompiled Lua chunk so that, on every boot where the source
--- file is unchanged, the parser loads the snapshot via the C-level Lua loader
--- (an order of magnitude faster) instead of re-parsing.
---
--- FEATURES & RATIONALE:
--- 1. Boundary isolation: lives in adapters/ — the only layer allowed to touch
---    the filesystem (io.open) and Hammerspoon APIs (hs.fs) — so the shared
---    reader stays pure. The reader sees only an injected load/store hook.
--- 2. Robust invalidation: a snapshot is written only when the source identity
---    captured before parsing still matches at store time, then served only when
---    the source file's modification time, size, AND exact source bytes match
---    that identity and the embedded schema version matches.
---    Exact byte equality guards against coarse timestamps and restores where an
---    edit + reload within the same wall-clock second would otherwise return a
---    stale snapshot when the file size happened to stay the same. Any mismatch
---    (or a missing / corrupt snapshot) is a silent miss that falls back to a
---    normal parse.
--- 3. Fail-safe: every filesystem call is wrapped in pcall. A read-only cache
---    dir, a partial write, or a syntax error in a snapshot degrades to a parse,
---    never to a crash or — worse — stale data.
--- 4. Data only: a snapshot is loaded as text, with no global in reach, so a file
---    another program plants in the cache folder cannot act with this driver's
---    rights.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")
local NativePath = require("core.fs.engine.native_path")
local LOG    = "core.fs.adapters.toml_cache"




-- =====================================
-- =====================================
-- ======= 1/ Constants & State ========
-- =====================================
-- =====================================

--- Schema version embedded in every snapshot. Bump this whenever the shape of
--- the table returned by reader.parse() changes, so stale snapshots written by
--- an older parser are rejected (treated as a miss) instead of fed back with a
--- now-incompatible structure.
--- Bumped from 1→2 when the content fingerprint field `fp` was added.
--- Bumped from 2→3 when parse_entry_line started carrying
--- `is_case_sensitive_strict`: a snapshot written by the older parser has the
--- field absent, and an absent flag reads as false — the exact silent
--- mis-registration the version stamp exists to prevent.
--- Version 4 invalidates snapshots from the BOM-blind parser. Version 3 may
--- contain a committed empty/partial result for an unchanged valid source.
--- Version 5 invalidates snapshots produced before duplicate definitions were
--- rejected transactionally by the shared reader.
--- Version 6 invalidates empty/partial snapshots from malformed source headers
--- that the previous reader acknowledged instead of retaining a healthy source.
--- Version 7 requires the exact source bytes instead of a colliding 32-bit hash.
--- Version 8 carries an entry's `conflicts` tag, which version 7 lost.
--- Version 9 keeps a whole float a float, which version 8 read back as an integer.
local CACHE_VERSION = 9

--- Read granularity for collecting complete source bytes. Equality is byte-exact;
--- neither timestamps nor a fixed-width digest can certify the parsed document.
--- The registry's generated table, not infra.timings: the timings reader parses
--- through this cache.
local SOURCE_CHUNK_BYTES = require("_generated.registry_limits").count("limits", "toml_source_chunk_bytes")

--- djb2 hash seed and modulus (32-bit) used to derive a collision-resistant
--- snapshot filename from the full source path.
local DJB2_SEED    = 5381
local DJB2_MULT    = 33
local DJB2_MODULUS = 4294967296  -- 2^32

--- Absolute cache directory; nil until init() succeeds. While nil every load()
--- returns a miss and every store() is a no-op, so the parser behaves exactly as
--- it did before the cache existed.
local _cache_dir = nil

-- Tokens keep source receipts private without retaining terminal parse sessions.
local _source_tokens = setmetatable({}, { __mode = "k" })

--- Lightweight hit/miss counters, surfaced via M.stats() for diagnostics.
local _hits   = 0
local _misses = 0
local _writes = 0




-- =====================================
--- =====================================
-- ======= 2/ Internal helpers =========
--- =====================================
-- =====================================

--- Serialises an arbitrary parse-result value into a Lua literal appended to
--- `out`. Handles strings (via %q, byte-exact incl. UTF-8), integers, floats,
--- booleans, and nested array/map tables — the complete value space produced by
--- reader.parse(). Cycles and functions never occur in parsed TOML, so they are
--- not handled.
--- @param v any The value to serialise.
--- @param out table Accumulator of string fragments (table.concat'd by caller).
local function serialize(v, out)
	local t = type(v)
	if t == "string" then
		out[#out + 1] = string.format("%q", v)
	elseif t == "boolean" then
		out[#out + 1] = v and "true" or "false"
	elseif t == "number" then
		if v ~= v then
			out[#out + 1] = "(0/0)"          -- NaN (never produced, defensive)
		elseif v == math.huge then
			out[#out + 1] = "1e999"          -- Overflows to infinity: a snapshot names no global.
		elseif v == -math.huge then
			out[#out + 1] = "-1e999"
		elseif math.type(v) == "integer" then
			out[#out + 1] = string.format("%d", v)
		else
			-- %.17g round-trips an IEEE-754 double exactly, but writes 1.0 as "1",
			-- which would load back as an integer.
			local text = string.format("%.17g", v)
			out[#out + 1] = text:find("[.e]") and text or text .. ".0"
		end
	elseif t == "table" then
		out[#out + 1] = "{"
		local n = #v
		for i = 1, n do
			serialize(v[i], out)
			out[#out + 1] = ","
		end
		for k, val in pairs(v) do
			local is_array_index = (type(k) == "number" and k == math.floor(k) and k >= 1 and k <= n)
			if not is_array_index then
				if type(k) == "string" then
					out[#out + 1] = "[" .. string.format("%q", k) .. "]="
					serialize(val, out)
					out[#out + 1] = ","
				elseif type(k) == "number" then
					local key = (math.type(k) == "integer")
						and string.format("%d", k) or string.format("%.17g", k)
					out[#out + 1] = "[" .. key .. "]="
					serialize(val, out)
					out[#out + 1] = ","
				end
				-- Non-string/number keys never appear in parsed TOML; drop them.
			end
		end
		out[#out + 1] = "}"
	else
		out[#out + 1] = "nil"
	end
end

--- Reads the modification time and size of a source file.
--- @param path string Absolute source path.
--- @return table|nil ``{ mtime = number, size = number }`` or nil on any failure.
local function source_attr(path)
	local ok, a = pcall(hs.fs.attributes, path)
	if not ok or type(a) ~= "table" then return nil end
	if type(a.modification) ~= "number" or type(a.size) ~= "number" then return nil end
	return { mtime = a.modification, size = a.size }
end

--- Reads complete source bytes, admitting only a clean EOF and a true close ACK.
--- @param path string Absolute source path.
--- @return string|nil source Exact bytes, or nil when reading or retirement failed.
local function read_source_bytes(path)
	local ok, result = pcall(function()
		local f = io.open(path, "rb")
		if not f then return nil end
		local chunks = {}
		local read_ok, read_complete = pcall(function()
			while true do
				local chunk, read_error = f:read(SOURCE_CHUNK_BYTES)
				if chunk == nil then return read_error == nil end
				if #chunk == 0 then return true end
				chunks[#chunks + 1] = chunk
			end
		end)
		local close_ok, closed = pcall(f.close, f)
		if not read_ok or read_complete ~= true or not close_ok or closed ~= true then return nil end
		return table.concat(chunks)
	end)
	if not ok then return nil end
	return result
end

--- Captures one stable source identity around complete exact source bytes.
--- @param path string Absolute source path.
--- @return table|nil identity Opaque parse-to-store identity, or nil on failure.
local function capture_source_identity(path)
	local before = source_attr(path)
	if not before then return nil end
	local source = read_source_bytes(path)
	if source == nil then return nil end
	local after = source_attr(path)
	if not after
		or before.mtime ~= after.mtime
		or before.size ~= after.size then
		return nil
	end
	return { path = path, mtime = after.mtime, size = after.size, source = source }
end

--- Compares two complete source identities.
--- @param left table|nil First identity.
--- @param right table|nil Second identity.
--- @return boolean equal Whether every identity component matches.
local function same_source_identity(left, right)
	return type(left) == "table"
		and type(right) == "table"
		and type(left.path) == "string"
		and type(left.mtime) == "number"
		and type(left.size) == "number"
		and type(left.source) == "string"
		and left.path == right.path
		and left.mtime == right.mtime
		and left.size == right.size
		and left.source == right.source
end

--- 32-bit djb2 hash of a string, used to disambiguate snapshot filenames.
--- @param s string Input.
--- @return number Non-negative 32-bit integer.
local function djb2(s)
	local h = DJB2_SEED
	for i = 1, #s do
		h = (h * DJB2_MULT + s:byte(i)) % DJB2_MODULUS
	end
	return h
end

--- Maps a source path to its snapshot file path inside the cache dir. Combines a
--- sanitised basename (for human readability) with a path hash (for uniqueness).
--- @param path string Absolute source path.
--- @return string Absolute snapshot path.
local function snapshot_path(path)
	local base = NativePath.basename(path) or "toml"
	base = base:gsub("[^%w%.%-_]", "_")
	return _cache_dir .. "/" .. base .. "_" .. string.format("%d", djb2(path)) .. ".lua"
end

--- Recursively ensures a directory exists (hs.fs.mkdir is non-recursive).
--- @param dir string Absolute directory path.
--- @return boolean True when the directory exists or was created.
local function ensure_dir(dir)
	if type(dir) ~= "string" or dir == "" then return false end
	local ok = pcall(function()
		local accum = dir:sub(1, 1) == "/" and "" or "."
		for _, seg in ipairs(NativePath.components(dir)) do
			accum = accum .. "/" .. seg
			if not hs.fs.attributes(accum) then hs.fs.mkdir(accum) end
		end
	end)
	if not ok then return false end
	local ok_a, a = pcall(hs.fs.attributes, dir)
	return ok_a and type(a) == "table" and a.mode == "directory"
end




-- =====================================
--- =====================================
-- ======= 3/ Public API ===============
--- =====================================
-- =====================================

--- Initialises the cache against a writable directory. Must be called once at
--- boot before the reader's cache provider is wired. On any failure the cache
--- stays disabled and the parser silently falls back to full parsing.
--- @param cache_dir string Absolute directory for snapshot files.
function M.init(cache_dir)
	Logger.start(LOG, "Initializing TOML hotstring cache…")
	if type(cache_dir) ~= "string" or cache_dir == "" then
		Logger.error(LOG, "init(): cache_dir must be a non-empty string — cache disabled.")
		return
	end
	if not ensure_dir(cache_dir) then
		Logger.warn(LOG, "init(): could not create cache dir '%s' — cache disabled.", cache_dir)
		return
	end
	_cache_dir = cache_dir
	_hits, _misses, _writes = 0, 0, 0
	Logger.success(LOG, "TOML hotstring cache ready at '%s'.", cache_dir)
end

--- Loads a precompiled snapshot for an unchanged source file.
--- @param path string Absolute source TOML path.
--- @return table|nil The parsed table, or nil on any miss (caller re-parses).
function M.load(path)
	if not _cache_dir or type(path) ~= "string" then return nil end

	local attr = source_attr(path)
	if not attr then _misses = _misses + 1; return nil end

	local file = snapshot_path(path)
	-- Any program of the user can write in the cache folder, and this one holds
	-- the Accessibility rights: a snapshot is data. "t" refuses bytecode, which
	-- Lua does not verify, and the empty environment leaves a planted chunk no
	-- function to call.
	local ok_lf, chunk = pcall(loadfile, file, "t", {})
	if not ok_lf or type(chunk) ~= "function" then _misses = _misses + 1; return nil end

	local ok_run, snap = pcall(chunk)
	if not ok_run or type(snap) ~= "table" then _misses = _misses + 1; return nil end

	if snap.ver ~= CACHE_VERSION
		or snap.mtime ~= attr.mtime
		or snap.size ~= attr.size
		or type(snap.data) ~= "table"
		or type(snap.source) ~= "string" then
		_misses = _misses + 1
		return nil
	end

	-- Restores and synchronization can preserve mtime and size even when bytes
	-- change. The snapshot's write time cannot authorize a content-free hit.

	local source = read_source_bytes(path)
	if source == nil or source ~= snap.source then
		Logger.debug(LOG, "Source bytes changed for '%s' — invalidating stale snapshot.", path)
		_misses = _misses + 1
		return nil
	end

	_hits = _hits + 1
	Logger.debug(LOG, "Snapshot hit for '%s'.", path)
	return snap.data
end

--- Captures the exact source identity that a subsequent parse is authorized to
--- publish. The reader treats this as an opaque token and returns it to store().
--- @param path string Absolute source TOML path.
--- @return table|nil identity Opaque source identity, or nil when unavailable.
function M.capture_source(path)
	if not _cache_dir or type(path) ~= "string" then return nil end
	local identity = capture_source_identity(path)
	if not identity then return nil end
	local token = {}
	_source_tokens[token] = identity
	return token
end

--- Returns the exact bytes already read and closed for one issued source token.
--- @param path string Absolute TOML source path.
--- @param token table Opaque identity returned by capture_source().
--- @return string|nil source Captured bytes, or nil for a foreign token or path.
function M.read_snapshot(path, token)
	if not _cache_dir or type(path) ~= "string" or type(token) ~= "table" then return nil end
	local identity = _source_tokens[token]
	if not identity or identity.path ~= path then return nil end
	return identity.source
end

--- Writes (or refreshes) the snapshot for a freshly parsed source file.
--- @param path string Absolute source TOML path.
--- @param parsed table The table returned by reader.parse().
--- @param source_identity table Opaque token returned by capture_source().
--- @return boolean stored Whether a snapshot was published.
function M.store(path, parsed, source_identity)
	if not _cache_dir or type(path) ~= "string" or type(parsed) ~= "table" then return false end

	local expected = type(source_identity) == "table" and _source_tokens[source_identity] or nil
	local current_identity = capture_source_identity(path)
	if not same_source_identity(expected, current_identity) then
		Logger.warn(LOG, "Source changed while '%s' was parsed — stale snapshot refused.", path)
		return false
	end

	local parts = {}
	serialize(parsed, parts)
	local body = string.format(
		"return {ver=%d,mtime=%.17g,size=%.17g,source=%q,data=%s}\n",
		CACHE_VERSION,
		expected.mtime,
		expected.size,
		expected.source,
		table.concat(parts))

	local ok, failure = pcall(function()
		local fh = io.open(snapshot_path(path), "w")
		if not fh then error("open failed") end
		-- Lua reports ordinary I/O failures as nil, not exceptions. Retire the
		-- exact stream once even after a refused write; close consumes it before
		-- reporting a late flush failure, so retrying close would use a dead file.
		local write_ok, written, write_error = pcall(function() return fh:write(body) end)
		local close_ok, closed, close_error = pcall(function() return fh:close() end)
		if not write_ok then error(written, 0) end
		if written ~= fh then error(write_error or "snapshot write receipt refused", 0) end
		if not close_ok then error(closed, 0) end
		if closed ~= true then error(close_error or "snapshot close receipt refused", 0) end
	end)
	if ok then
		_writes = _writes + 1
		Logger.debug(LOG, "Snapshot written for '%s' (%d bytes).", path, #body)
		return true
	else
		Logger.warn(LOG, "Failed to write snapshot for '%s' — cache miss next boot (%s).", path, tostring(failure))
		return false
	end
end

--- Returns cache activity counters for diagnostics.
--- @return table ``{ enabled, hits, misses, writes, dir }``.
function M.stats()
	return { enabled = _cache_dir ~= nil, hits = _hits, misses = _misses, writes = _writes, dir = _cache_dir }
end

return M
