--- tests/unit/core/fs/adapters/storage/toml_cache/test_toml_cache_snapshot_contract.lua

--- ==============================================================================
--- MODULE: TOML Cache Snapshot Contract
--- DESCRIPTION:
--- The boot trusts a snapshot instead of parsing the user's hotstring files, so
--- a snapshot must give back exactly the parsed table, and any doubt about the
--- source, the folder or the snapshot must be a counted miss. These cases drive
--- real snapshot files in a private folder with scripted metadata and streams.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.toml_cache"
local LOGGER = "core.logger.engine.logger"
local SOURCE = "/Users/me/hotstrings/a-b_c.toml"
-- The djb2 hash of SOURCE, computed outside the adapter.
local SNAPSHOT_NAME = "a-b_c.toml_3975784086.lua"

--- A readable stream over a virtual source, ending as a native one does.
--- @param text string Source bytes.
--- @return table file
local function virtual_stream(text)
	local position = 1
	return {
		read = function(_, size)
			if position > #text then return nil end
			local chunk = text:sub(position, position + size - 1)
			position = position + #chunk
			return chunk
		end,
		close = function() return true end,
	}
end

--- Runs a fresh, not yet initialised cache over a private snapshot folder.
--- The source files are virtual: `state.files[path]` is their text and
--- `state.stat` may override their metadata.
--- @param body function Receives the cache and the state.
local function fixture(body)
	local saved_open, saved_hs, saved_lfs = io.open, rawget(_G, "hs"), rawget(_G, "lfs")
	local lfs, dir
	local ok, err = xpcall(function()
		helpers.with_fresh_modules({ MODULE, LOGGER, "lfs" }, function()
			rawset(_G, "lfs", nil)
			lfs = require("lfs")
			dir = os.tmpname()
			assert(os.remove(dir))
			assert(lfs.mkdir(dir))
			local state = { dir = dir, files = { [SOURCE] = "[[a]]\n" }, levels = {}, last = nil, opened = {} }
			local logger = helpers.make_logger_stub()
			for _, level in ipairs({ "start", "success", "debug", "warn", "error" }) do
				logger[level] = function(module, format, ...)
					assert(module == "core.fs.adapters.toml_cache", "a foreign log module: " .. tostring(module))
					state.levels[#state.levels + 1] = level
					state.last = format:format(...)
				end
			end
			--- Returns the levels logged since the previous call.
			function state.take()
				local levels = state.levels
				state.levels = {}
				return levels
			end
			package.loaded[LOGGER] = logger
			_G.hs = { fs = {
				attributes = function(path)
					if state.stat then return state.stat(path) end
					if state.files[path] then return { mode = "file", modification = 1000.25, size = #state.files[path] } end
					return lfs.attributes(path)
				end,
				mkdir = lfs.mkdir,
			} }
			io.open = function(path, mode)
				state.opened[#state.opened + 1] = path
				if state.open then return state.open(path, mode) end
				local text = state.files[path]
				if text == nil then return saved_open(path, mode) end
				return virtual_stream(text)
			end
			--- Writes a snapshot file by hand.
			function state.write_snapshot(text)
				local file = assert(saved_open(dir .. "/" .. SNAPSHOT_NAME, "wb"))
				assert(file:write(text)); assert(file:close())
			end
			function state.read_snapshot()
				local file = assert(saved_open(dir .. "/" .. SNAPSHOT_NAME, "rb"))
				local text = file:read("a"); file:close()
				return text
			end
			function state.names()
				local names = {}
				for name in lfs.dir(dir) do
					if name ~= "." and name ~= ".." then names[#names + 1] = name end
				end
				table.sort(names)
				return names
			end
			body(require(MODULE), state)
		end)
	end, debug.traceback)
	io.open, _G.hs = saved_open, saved_hs
	if dir then
		for name in lfs.dir(dir) do
			if name ~= "." and name ~= ".." then os.remove(dir .. "/" .. name) end
		end
		lfs.rmdir(dir)
	end
	rawset(_G, "lfs", saved_lfs)
	if not ok then error(err, 0) end
end

--- The same, initialised.
local function ready(body)
	fixture(function(cache, state)
		cache.init(state.dir)
		state.take()
		body(cache, state)
	end)
end

--- Exact counters.
local function stats(cache, hits, misses, writes, dir)
	helpers.assert_eq(cache.stats(),
		{ enabled = dir ~= nil, hits = hits, misses = misses, writes = writes, dir = dir })
end

helpers.describe("toml_cache snapshots give back the parsed value", function()
	helpers.it("keeps every scalar a TOML document can hold", function()
		ready(function(cache, state)
			local parsed = {
				text = "q\"\\\n\r\t\0é★", empty = "", yes = true, no = false,
				integer = -42, large = math.maxinteger, tenth = 0.1, negative = -2.5e-7,
				up = math.huge, down = -math.huge,
			}
			helpers.assert_eq(cache.store(SOURCE, parsed, cache.capture_source(SOURCE)), true)
			local loaded = cache.load(SOURCE)
			helpers.assert_eq(loaded, parsed)
			for _, key in ipairs({ "integer", "large" }) do
				helpers.assert_eq(math.type(loaded[key]), "integer", key .. " stays an integer")
			end
		end)
	end)

	helpers.it("keeps a NaN as a NaN", function()
		ready(function(cache)
			helpers.assert_eq(cache.store(SOURCE, { 0 / 0, "after" }, cache.capture_source(SOURCE)), true)
			local loaded = cache.load(SOURCE)
			helpers.assert_eq(math.type(loaded[1]), "float")
			helpers.assert_true(loaded[1] ~= loaded[1])
			helpers.assert_eq(loaded[2], "after")
		end)
	end)

	helpers.it("keeps arrays, sparse numeric keys and nested maps", function()
		ready(function(cache, state)
			local parsed = {
				{ "first entry", "second entry" }, "third",
				[0] = "zero", [-3] = { "minus" }, [9] = "nine", [1.5] = "half", ["1"] = "text one", ["a\"]b"] = { {} },
			}
			helpers.assert_eq(cache.store(SOURCE, parsed, cache.capture_source(SOURCE)), true)
			helpers.assert_eq(cache.load(SOURCE), parsed)
			-- An array entry written again under its index would double every snapshot.
			for _, text in ipairs({ "first entry", "second entry", "third" }) do
				local _, copies = state.read_snapshot():gsub(text, text)
				helpers.assert_eq(copies, 1, text)
			end
		end)
	end)

	helpers.it("drops what TOML cannot hold and keeps the rest loadable", function()
		ready(function(cache)
			helpers.assert_eq(cache.store(SOURCE, { [true] = "key", call = print, kept = "x", list = { print, 7 } },
				cache.capture_source(SOURCE)), true)
			helpers.assert_eq(cache.load(SOURCE), { kept = "x", list = { nil, 7 } })
		end)
	end)

	helpers.it("names a snapshot after the source, one file per path", function()
		for path, name in pairs({
			[SOURCE] = SNAPSHOT_NAME,
			["/Users/me/hotstrings/mes règles (1).toml"] = "mes_r__gles__1_.toml_1215454323.lua",
			["/Users/me/hotstrings/"] = "toml_2557467034.lua",
		}) do
			ready(function(cache, state)
				state.files[path] = "x"
				helpers.assert_eq(cache.store(path, {}, cache.capture_source(path)), true)
				helpers.assert_eq(state.names(), { name })
			end)
		end
	end)
end)

--- Initialises over a scripted tree and returns the mkdir calls.
local function init_over(dir, modes, mkdir)
	local calls, enabled, levels = {}, nil, nil
	fixture(function(cache, state)
		hs.fs.attributes = function(path)
			local mode = modes[path]
			if mode == "raises" then error("Operation not permitted") end
			return mode and { mode = mode } or nil
		end
		hs.fs.mkdir = function(path)
			calls[#calls + 1] = path
			return mkdir(path)
		end
		cache.init(dir)
		enabled, levels = cache.stats().enabled, state.take()
	end)
	return enabled, calls, levels
end

helpers.describe("toml_cache initialisation", function()
	helpers.it("starts disabled, with every counter at zero, and touches nothing", function()
		fixture(function(cache, state)
			stats(cache, 0, 0, 0, nil)
			helpers.assert_nil(cache.load(SOURCE))
			helpers.assert_nil(cache.capture_source(SOURCE))
			helpers.assert_nil(cache.read_snapshot(SOURCE, {}))
			helpers.assert_eq(cache.store(SOURCE, {}, {}), false)
			stats(cache, 0, 0, 0, nil)
			helpers.assert_eq(state.opened, {}, "a disabled cache reads no source")
			helpers.assert_eq(state.take(), {}, "and reports nothing")
		end)
	end)

	helpers.it("publishes its folder and pairs its lifecycle lines", function()
		fixture(function(cache, state)
			cache.init(state.dir)
			stats(cache, 0, 0, 0, state.dir)
			helpers.assert_eq(state.take(), { "start", "success" })
		end)
	end)

	helpers.it("resets its counters when it is initialised again", function()
		ready(function(cache, state)
			assert(cache.store(SOURCE, {}, cache.capture_source(SOURCE)))
			assert(cache.load(SOURCE))
			assert(cache.load("/absent.toml") == nil)
			stats(cache, 1, 1, 1, state.dir)
			cache.init(state.dir)
			stats(cache, 0, 0, 0, state.dir)
		end)
	end)

	helpers.it("refuses a folder that is no name, as an error", function()
		for _, dir in ipairs({ "", 42, false }) do
			fixture(function(cache, state)
				cache.init(dir or nil)
				stats(cache, 0, 0, 0, nil)
				helpers.assert_eq(state.take(), { "start", "error" })
			end)
		end
	end)
end)

helpers.describe("toml_cache folder creation", function()
	helpers.it("creates the missing levels only, absolute or relative", function()
		for _, case in ipairs({
			{ "/a/b/c", { ["/a"] = "directory" }, { "/a/b", "/a/b/c" } },
			{ "cache/toml", {}, { "./cache", "./cache/toml" } },
		}) do
			local modes = case[2]
			local enabled, calls = init_over(case[1], modes, function(path)
				modes[path], modes[(path:gsub("^%./", ""))] = "directory", "directory"
				return true
			end)
			helpers.assert_eq(calls, case[3])
			helpers.assert_eq(enabled, true, case[1])
		end
	end)

	helpers.it("stays disabled, with a warning, when the folder is not there at the end", function()
		local function refuse() return nil, "Permission denied" end
		local function raise() error("Read-only file system") end
		for _, case in ipairs({
			{ "refused creation", {}, refuse },
			{ "a file has the name", { ["/a"] = "directory", ["/a/b"] = "file" }, refuse },
			{ "metadata raises", { ["/a"] = "directory", ["/a/b"] = "raises" }, refuse },
			{ "creation raises", { ["/a/b"] = "directory" }, raise },
		}) do
			local enabled, _, levels = init_over("/a/b", case[2], case[3])
			helpers.assert_eq(enabled, false, case[1])
			helpers.assert_eq(levels, { "start", "warn" }, case[1])
		end
	end)
end)

helpers.describe("toml_cache misses are counted once each", function()
	helpers.it("misses without usable source metadata", function()
		for _, stat in ipairs({
			function() return nil end,
			function() error("stat refused") end,
			function() return { modification = 1 } end,
			function() return { size = 1 } end,
		}) do
			ready(function(cache, state)
				state.stat = stat
				helpers.assert_nil(cache.load(SOURCE))
				stats(cache, 0, 1, 0, state.dir)
				helpers.assert_nil(cache.capture_source(SOURCE), "and no receipt is issued")
				stats(cache, 0, 1, 0, state.dir)
			end)
		end
	end)

	helpers.it("misses on an absent, broken or foreign snapshot", function()
		local identity = "ver=10,mtime=1000.25,size=6,source=\"[[a]]\\n\""
		for label, text in pairs({
			absent = false,
			syntax = "return {",
			raises = "error('x')",
			number = "return 5",
			nothing = "return nil",
			["data is no table"] = "return {" .. identity .. ",data=5}",
			["no source bytes"] = "return {ver=10,mtime=1000.25,size=6,data={}}",
			["another version"] = "return {ver=11,mtime=1000.25,size=6,source=\"[[a]]\\n\",data={}}",
		}) do
			ready(function(cache, state)
				if text then state.write_snapshot(text) end
				helpers.assert_nil(cache.load(SOURCE), label)
				stats(cache, 0, 1, 0, state.dir)
			end)
		end
		ready(function(cache, state)
			state.write_snapshot("return {" .. identity .. ",data={\"kept\"}}")
			helpers.assert_eq(cache.load(SOURCE), { "kept" }, "the same identity with a table is a hit")
			stats(cache, 1, 0, 0, state.dir)
			helpers.assert_eq(state.take(), { "debug" })
		end)
	end)

	helpers.it("misses when the bytes changed or cannot be read again", function()
		for _, change in ipairs({ "bytes", "unreadable" }) do
			ready(function(cache, state)
				assert(cache.store(SOURCE, { "old" }, cache.capture_source(SOURCE)))
				state.take()
				if change == "bytes" then state.files[SOURCE] = "[[b]]\n"
				else state.open = function() return nil, "Permission denied" end end
				helpers.assert_nil(cache.load(SOURCE), change)
				stats(cache, 0, 1, 1, state.dir)
				helpers.assert_eq(state.take(), { "debug" })
			end)
		end
	end)

	helpers.it("ignores a path that is no string without counting it", function()
		ready(function(cache, state)
			local token = assert(cache.capture_source(SOURCE))
			local opened = #state.opened
			helpers.assert_nil(cache.load(42))
			helpers.assert_nil(cache.capture_source(42))
			helpers.assert_nil(cache.read_snapshot(42, token))
			helpers.assert_eq(cache.store(42, {}, token), false)
			helpers.assert_eq(cache.store(SOURCE, "no table", token), false)
			stats(cache, 0, 0, 0, state.dir)
			helpers.assert_eq(#state.opened, opened, "no file is opened for it")
			helpers.assert_eq(state.take(), {})
			helpers.assert_eq(state.names(), {})
		end)
	end)
end)

helpers.describe("toml_cache source receipts", function()
	helpers.it("reads the exact bytes of sources around the chunk size", function()
		local chunk = require("_generated.registry_limits").count("limits", "toml_source_chunk_bytes")
		for _, size in ipairs({ 0, 1, chunk - 1, chunk, chunk + 1, 2 * chunk }) do
			ready(function(cache, state)
				state.files[SOURCE] = string.rep("a", math.max(size - 1, 0)) .. (size > 0 and "z" or "")
				local token = cache.capture_source(SOURCE)
				helpers.assert_true(cache.read_snapshot(SOURCE, token) == state.files[SOURCE], "size " .. size)
			end)
		end
	end)

	helpers.it("belongs to one path and one issued token", function()
		ready(function(cache, state)
			local token = cache.capture_source(SOURCE)
			helpers.assert_eq(cache.read_snapshot(SOURCE, token), "[[a]]\n")
			helpers.assert_nil(cache.read_snapshot("/other.toml", token))
			helpers.assert_nil(cache.read_snapshot(SOURCE, {}))
			helpers.assert_nil(cache.read_snapshot(SOURCE, nil))
			helpers.assert_eq(cache.store(SOURCE, {}, nil), false, "no receipt, no snapshot")
			helpers.assert_eq(cache.store(SOURCE, {}, {}), false, "a forged receipt, no snapshot")
			helpers.assert_eq(state.take(), { "warn", "warn" })
			helpers.assert_eq(state.names(), {})
		end)
	end)

	helpers.it("is refused when the source cannot be opened or opening raises", function()
		for _, open in ipairs({ function() return nil, "Permission denied" end, function() error("open raised") end }) do
			ready(function(cache, state)
				state.open = open
				helpers.assert_nil(cache.capture_source(SOURCE))
			end)
		end
	end)

	helpers.it("is refused when the metadata moved while the bytes were read", function()
		local before = { modification = 10, size = 6 }
		for label, after in pairs({
			newer = { modification = 11, size = 6 }, longer = { modification = 10, size = 7 }, gone = false,
		}) do
			ready(function(cache, state)
				local stats_seen = 0
				state.stat = function()
					stats_seen = stats_seen + 1
					if stats_seen == 1 then return before end
					return after or nil
				end
				helpers.assert_nil(cache.capture_source(SOURCE), label)
				helpers.assert_eq(stats_seen, 2, label)
			end)
		end
	end)

	helpers.it("does not keep the bytes of a parse nobody finished", function()
		ready(function(cache, state)
			local size = 1024 * 1024
			collectgarbage(); collectgarbage()
			local before = collectgarbage("count")
			for index = 1, 8 do
				state.files[SOURCE] = string.rep(string.char(64 + index), size)
				assert(cache.capture_source(SOURCE))
			end
			state.files[SOURCE] = ""
			collectgarbage(); collectgarbage()
			-- Eight retained megabytes would show as 8192 KiB.
			helpers.assert_true(collectgarbage("count") - before < 2048, "dropped receipts are collected")
		end)
	end)
end)

helpers.describe("toml_cache store outcome", function()
	helpers.it("counts and logs one write", function()
		ready(function(cache, state)
			helpers.assert_eq(cache.store(SOURCE, {}, cache.capture_source(SOURCE)), true)
			stats(cache, 0, 0, 1, state.dir)
			helpers.assert_eq(state.take(), { "debug" })
		end)
	end)

	helpers.it("warns with the native cause when the snapshot cannot be written", function()
		local file = {}
		local function stream(write, close)
			return function() return { write = write or function(self) return self end, close = close or function() return true end } end
		end
		for _, case in ipairs({
			{ function() return nil, "Read-only" end, "open failed" },
			{ stream(function() error("write raised", 0) end), "write raised" },
			{ stream(function() return nil, "No space left" end), "No space left" },
			{ stream(function() return file end), "snapshot write receipt refused" },
			{ stream(nil, function() error("close raised", 0) end), "close raised" },
			{ stream(nil, function() return nil, "Input/output error" end), "Input/output error" },
			{ stream(nil, function() return nil end), "snapshot close receipt refused" },
		}) do
			ready(function(cache, state)
				local token = cache.capture_source(SOURCE)
				local virtual = io.open
				state.open = nil
				io.open = function(path, mode)
					if mode == "w" then return case[1](path, mode) end
					return virtual(path, mode)
				end
				helpers.assert_eq(cache.store(SOURCE, {}, token), false, case[2])
				stats(cache, 0, 0, 0, state.dir)
				helpers.assert_eq(state.take(), { "warn" }, case[2])
				helpers.assert_contains(state.last, "(" .. case[2] .. ")", "the cause alone, without the place that raised it")
			end)
		end
	end)
end)

return true
