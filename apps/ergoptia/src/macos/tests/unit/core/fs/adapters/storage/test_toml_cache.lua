--- tests/unit/core/fs/adapters/storage/test_toml_cache.lua

--- ==============================================================================
--- MODULE: TOML hotstring cache adapter (regression)
--- DESCRIPTION:
--- Validates the disk-snapshot cache that accelerates hotstring boot loading.
---
--- ROOT CAUSE ENCODED: two failure modes that a caching layer must never have.
--- 1. CORRUPTION — a snapshot must deserialise to a table structurally identical
---    to what reader.parse() produced, including lang-map description tables,
---    nested sections, quote/newline/UTF-8 strings, and integer vs float numbers.
---    The round-trip assertion below would fail if the serialiser ever drops or
---    mangles a field.
--- 2. STALENESS — a snapshot must be served ONLY when the source's mtime AND size
---    still match the values captured at write time. If invalidation regresses,
---    an edited hotstrings file would keep loading its old contents forever; the
---    mtime/size mismatch tests guard exactly that.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Use the OS temp directory: scratch_test_dir is gitignored and absent in CI,
-- so io.open(SRC, "w") would silently fail there, leaving content_fingerprint()
-- unable to read the file and causing store() to abort without writing a snapshot.
local CACHE_DIR = (os.getenv("TMPDIR") or os.getenv("TMP") or "/tmp"):gsub("[/\\]+$", "")
local SRC = CACHE_DIR .. "/fake_hotstrings_" .. tostring(os.time()) .. ".toml"

-- content_fingerprint() opens the source file in binary mode to hash its bytes;
-- without a real file on disk, io.open returns nil and store() aborts silently.
do
	local fh = io.open(SRC, "w")
	if fh then fh:write("# fake toml content for fingerprinting"); fh:close() end
end

-- Controllable source attributes, read by the adapter via the stubbed hs.fs.
local cur_mtime, cur_size = 1000.5, 4242

local fs_override = {
	dir            = function(_) return function() return nil end end,
	pathToAbsolute = function(p) return p end,
	displayName    = function(p) return p end,
	mkdir          = function(_) return true end,
	attributes     = function(p)
		if p == SRC then
			return { modification = cur_mtime, size = cur_size }
		end
		-- Every other path (the cache dir + ancestors) reports as an existing
		-- directory so ensure_dir() succeeds without real mkdir.
		return { mode = "directory" }
	end,
}

local cache = helpers.load_with_stubs("core.fs.adapters.toml_cache", { fs = fs_override })
cache.init(CACHE_DIR)

-- Mirror of the adapter's filename derivation so the test can clean up its
-- snapshot afterwards (kept in sync deliberately; documents the naming scheme).
local function snapshot_path(path)
	local h = 5381
	for i = 1, #path do h = (h * 33 + path:byte(i)) % 4294967296 end
	local base = (path:match("([^/\\]+)$") or "toml"):gsub("[^%w%.%-_]", "_")
	return CACHE_DIR .. "/" .. base .. "_" .. string.format("%d", h) .. ".lua"
end

--- Replays one historical schema without changing the source identity.
--- @param path string Cache snapshot path.
--- @param version integer Historical parser schema.
local function legacy_snapshot(path, version)
	local file = assert(io.open(path, "rb"))
	local payload = assert(file:read("*a")); assert(file:close())
	local legacy, replacements = payload:gsub("^(return%s*{%s*ver=)%d+", function(prefix) return prefix .. version end, 1)
	helpers.assert_eq(replacements, 1, "the snapshot must carry exactly one leading schema version")
	file = assert(io.open(path, "wb")); assert(file:write(legacy)); assert(file:close())
end

local SAMPLE = {
	meta = {
		description    = { fr = "Réductions \"★\"", en = "Reductions" },
		sections       = { red = { description = "x", delay = 0.5, priority = 10 } },
		sections_order = { "red", "-" },
		section_delays = { red = 2.0 },
		delay          = 1.0,
		color          = "#ff0000",
		show_tooltip   = true,
		priority       = 75,
	},
	sections_order = { "red", "-" },
	sections = {
		red = {
			description = "Reductions",
			entries = {
				{
					trigger = "t\"x",  output = "y\nz", is_word = true, auto_expand = false,
					is_case_sensitive = false, final_result = true, priority = 90,
				},
				{ trigger = "★a", output = "\u{2192}", is_word = false },
			},
			is_placeholder = false,
		},
	},
}

helpers.describe("core.fs.adapters.toml_cache: snapshot round-trip + invalidation", function()
	helpers.it("stores then loads a structurally identical table", function()
		helpers.assert_eq(cache.store(SRC, SAMPLE, cache.capture_source(SRC)), true)
		local loaded = cache.load(SRC)
		helpers.assert_true(loaded ~= nil, "snapshot should load on an unchanged source")
		helpers.assert_true(helpers.deep_equal(loaded, SAMPLE),
			"loaded snapshot must deep-equal the original parsed table")
		-- Spot-check the trickiest fields survive byte-exact.
		helpers.assert_eq(loaded.sections.red.entries[1].trigger, "t\"x")
		helpers.assert_eq(loaded.sections.red.entries[1].output, "y\nz")
		helpers.assert_eq(loaded.sections.red.entries[2].trigger, "★a")
		helpers.assert_eq(loaded.meta.description.fr, "Réductions \"★\"")
		helpers.assert_eq(loaded.meta.priority, 75)
		helpers.assert_eq(loaded.meta.delay, 1.0)
		helpers.assert_eq(loaded.sections.red.entries[1].is_word, true)
		helpers.assert_eq(loaded.sections.red.entries[1].auto_expand, false)
	end)

	helpers.it("rejects the snapshot when the source mtime changed", function()
		cur_mtime = 1000.5
		helpers.assert_eq(cache.store(SRC, SAMPLE, cache.capture_source(SRC)), true)
		cur_mtime = 2000.7  -- simulate the user editing the file
		helpers.assert_nil(cache.load(SRC), "a stale (mtime) snapshot must be a miss")
		cur_mtime = 1000.5
	end)

	helpers.it("rejects the snapshot when the source size changed", function()
		cur_size = 4242
		helpers.assert_eq(cache.store(SRC, SAMPLE, cache.capture_source(SRC)), true)
		cur_size = 9999  -- different byte count → different content
		helpers.assert_nil(cache.load(SRC), "a stale (size) snapshot must be a miss")
		cur_size = 4242
	end)

	helpers.it("misses cleanly when no snapshot exists yet", function()
		local fresh = SRC .. ".never_written"
		helpers.assert_nil(cache.load(fresh), "absent snapshot must be a miss, not an error")
	end)

	helpers.it("rejects a version-3 snapshot produced before BOM parsing was fixed", function()
		cur_mtime, cur_size = 1000.5, 4242
		local path = snapshot_path(SRC)
		local fh = assert(io.open(path, "w"), "cannot create legacy snapshot fixture")
		fh:write("return {ver=3,mtime=1000.5,size=4242,fp=0,wrote_at=2000,data={legacy=true}}\n")
		fh:close()
		helpers.assert_nil(cache.load(SRC),
			"a cache generated by the BOM-blind parser must be invalidated")
	end)

	helpers.it("rejects a version-4 snapshot produced before duplicate definitions failed closed", function()
		cur_mtime, cur_size = 1000.5, 4242
		helpers.assert_eq(cache.store(SRC, { legacy_duplicate = true }, cache.capture_source(SRC)), true)
		local path = snapshot_path(SRC)
		legacy_snapshot(path, 4)

		helpers.assert_nil(cache.load(SRC),
			"a cache generated by the duplicate-accepting parser must be invalidated")
	end)

	helpers.it("(toml-hotstring-header-cache) rejects an unchanged partial source cached by version 5", function()
		helpers.with_fresh_modules({ "core.text.engine.toml_codec.reader" }, function()
			local Reader = helpers.load_with_stubs("core.text.engine.toml_codec.reader")
			local file = assert(io.open(SRC, "rb"))
			local original = assert(file:read("*a")); assert(file:close())
			local before_mtime, before_size = cur_mtime, cur_size
			local function write(content)
				local handle = assert(io.open(SRC, "wb")); assert(handle:write(content)); assert(handle:close())
			end
			local okay, detail = pcall(function()
				local partial = "[[probe"
				write(partial); cur_mtime, cur_size = 1000.5, #partial
				local empty = Reader.parse_text("")
				local _, cold_accepted = Reader.parse_text(partial)
				helpers.assert_eq(cold_accepted, false, "the new reader must already reject the uncached source")
				-- The previous parser acknowledged this exact empty document. Only
				-- its schema changes; fingerprint, bytes, size and mtime stay exact.
				helpers.assert_eq(cache.store(SRC, empty, cache.capture_source(SRC)), true)
				legacy_snapshot(snapshot_path(SRC), 5)
				Reader.set_cache_provider(cache)
				local hits = cache.stats().hits
				local rejected, accepted = Reader.parse(SRC)
				helpers.assert_eq(accepted, false, "an old cache must not bypass the new header validation")
				helpers.assert_eq(next(rejected.sections), nil)
				helpers.assert_eq(cache.stats().hits, hits, "a version-5 snapshot must be a miss")
				local repaired = '[[probe]]\n"a" = { output = "repaired" }\n'
				write(repaired); cur_size = #repaired
				local parsed, committed = Reader.parse(SRC)
				helpers.assert_eq(committed, true); helpers.assert_eq(parsed.sections.probe.entries[1].output, "repaired")
				local snapshot = assert(loadfile(snapshot_path(SRC)))()
				helpers.assert_eq(snapshot.ver, 10, "repaired sources must publish the current parser schema")
				hits = cache.stats().hits
				local warm, warm_accepted = Reader.parse(SRC)
				helpers.assert_eq(warm_accepted, true); helpers.assert_eq(warm.sections.probe.entries[1].output, "repaired")
				helpers.assert_eq(cache.stats().hits, hits + 1, "the repaired version-8 cache remains usable")
			end)
			Reader.set_cache_provider(nil)
			write(original); cur_mtime, cur_size = before_mtime, before_size
			os.remove(snapshot_path(SRC))
			if not okay then error(detail, 0) end
		end)
	end)

	helpers.it("(toml-entry-text-forms) rejects an unchanged file whose literal texts version 9 skipped", function()
		cur_mtime, cur_size = 1000.5, 4242
		helpers.assert_eq(cache.store(SRC, { sections = {} }, assert(cache.capture_source(SRC))), true)
		helpers.assert_true(cache.load(SRC) ~= nil, "the current schema is served")
		legacy_snapshot(snapshot_path(SRC), 9)
		helpers.assert_nil(cache.load(SRC), "an update must not keep the hotstrings the older parser lost")
	end)

	-- The cache folder is writable by any program of the user, and a snapshot ran
	-- as ordinary Lua with the driver's Accessibility rights.
	helpers.it("(toml-cache-data-only) runs nothing a planted snapshot calls and refuses bytecode", function()
		cur_mtime, cur_size = 1000.5, 4242
		helpers.assert_true(cache.store(SRC, SAMPLE, assert(cache.capture_source(SRC))))
		local path = snapshot_path(SRC)
		local file = assert(io.open(path, "rb"))
		local genuine = assert(file:read("*a")); assert(file:close())
		helpers.assert_true(cache.load(SRC) ~= nil, "the genuine snapshot is served")
		local function plant(content)
			local out = assert(io.open(path, "wb")); assert(out:write(content)); assert(out:close())
			_G.toml_cache_planted = nil
			local loaded = cache.load(SRC)
			local ran = rawget(_G, "toml_cache_planted")
			_G.toml_cache_planted = nil
			helpers.assert_nil(ran, "a planted snapshot reaches no global")
			return loaded
		end
		plant("toml_cache_planted = true " .. genuine)
		helpers.assert_nil(plant("_G.toml_cache_planted = true " .. genuine), "naming a global is a miss")
		helpers.assert_nil(plant('os.execute("true") ' .. genuine), "so is calling the system")
		helpers.assert_nil(plant(string.dump(assert(load(genuine)))), "bytecode is never loaded")
	end)

	helpers.it("keeps an infinite number without naming a global", function()
		cur_mtime, cur_size = 1000.5, 4242
		helpers.assert_true(cache.store(SRC, { up = math.huge, down = -math.huge }, assert(cache.capture_source(SRC))))
		local loaded = assert(cache.load(SRC), "the snapshot is served")
		helpers.assert_eq(loaded.up, math.huge)
		helpers.assert_eq(loaded.down, -math.huge)
	end)

	helpers.it("is a no-op when the cache was never initialised", function()
		local disabled = helpers.load_with_stubs("core.fs.adapters.toml_cache", { fs = fs_override })
		-- init() not called → _cache_dir nil.
		helpers.assert_nil(disabled.load(SRC), "disabled cache must always miss")
		helpers.assert_eq(disabled.store(SRC, SAMPLE), false)  -- must not raise
		helpers.assert_true(disabled.stats().enabled == false, "stats must report disabled")
	end)

	-- Cleanup: remove the snapshot and the temporary source file this run created.
	os.remove(snapshot_path(SRC))
	os.remove(SRC)
end)
