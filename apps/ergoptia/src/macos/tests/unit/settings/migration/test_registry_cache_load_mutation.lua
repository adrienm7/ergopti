--- tests/unit/settings/migration/test_registry_cache_load_mutation.lua

--- ==============================================================================
--- MODULE: Registry Cache Identity, Load And Native Ports
--- DESCRIPTION:
--- Pins what the cache identity covers, the outcome and log line of every load,
--- and the behaviour of the Hammerspoon ports over real files. The registry
--- validator is a recorded neighbour here: its own suite covers its rules.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.registry_cache_fixture")
local TARGET = Fixture.TARGET
local REGISTRY = Fixture.REGISTRY
local CACHE = Fixture.CACHE
local SOURCE = Fixture.SOURCE
local PAYLOAD = Fixture.PAYLOAD
local CODEC_DIR = Fixture.CODEC_DIR
local module_path = Fixture.module_path
local with_cache = Fixture.with_cache
local memory_ports = Fixture.memory_ports
local TAG = Fixture.TAG
local MISS = Fixture.MISS
local PUBLISHED = Fixture.PUBLISHED
local FALLBACK = Fixture.FALLBACK
local with_native = Fixture.with_native





-- =================================
-- =================================
-- ======= 1/ Initialization =======
-- =================================
-- =================================

helpers.describe("registry cache initialization", function()
	--- Asserts a caller-level refusal: the position names this test file.
	local function refused(message, body)
		local ok, err = pcall(body)
		helpers.assert_eq(ok, false, message)
		helpers.assert_true(err:find("test_registry_cache_load_mutation.lua:%d+: ") ~= nil, "caller position: " .. err)
		helpers.assert_eq(err:match(": (registry .*)$"), message)
	end

	helpers.it("requires a cache path and callable ports, once", function()
		with_cache(function(f)
			local missing = "registry cache needs a cache_path"
			for _, options in ipairs({ "text", {}, { cache_path = 7 }, { cache_path = "" } }) do
				refused(missing, function() f.cache.init(options) end)
			end
			refused("registry cache port 'clock' is not a function", function()
				f.cache.init({ cache_path = CACHE, ports = { clock = 7 } })
			end)
			refused("registry cache is not initialized", function() f.cache.load_registry(REGISTRY) end)
			f.cache.init({ cache_path = CACHE })
			refused("registry cache is already initialized", function() f.cache.init({ cache_path = CACHE }) end)
			f.cache._reset()
			f.cache.init({ cache_path = CACHE })
		end)
	end)

	helpers.it("refuses a load without a registry path or source", function()
		with_cache(function(f)
			memory_ports(f)
			for _, path in ipairs({ "", 7, false }) do
				helpers.assert_eq({ f.cache.load_registry(path) }, { nil, "no registry path" })
			end
			f.files[REGISTRY] = nil
			local registry, detail = f.load()
			helpers.assert_nil(registry)
			helpers.assert_eq(detail, "the registry '" .. REGISTRY .. "' could not be read (missing)")
			helpers.assert_eq(f.hashed, {})
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Identity =======
-- ===========================
-- ===========================

--- What the identity hashes and reads.
local function identity_cases()
	helpers.it("covers the interpreter, every sorted parser source and the registry bytes", function()
		with_cache(function(f)
			memory_ports(f)
			helpers.assert_eq(f.load().issued, 1)
			local function digest(index) return string.format("%064x", index) end
			helpers.assert_eq(f.hashed, {
				"source of codec.lua", "source of writer.lua", "source of table_util.lua", "source of utils_core.lua",
				"source of registry_cache.lua",
				"typed-registry-cache-v1\n" .. _VERSION .. "\ncodec.lua:" .. digest(1) .. "\nwriter.lua:" .. digest(2)
					.. "\ntable_util.lua:" .. digest(3) .. "\nutils_core.lua:" .. digest(4) .. "\nregistry_cache.lua:" .. digest(5),
				SOURCE, digest(6) .. ":" .. digest(7), PAYLOAD,
			})
			helpers.assert_eq(f.reads, {
				REGISTRY, CODEC_DIR .. "/codec.lua", CODEC_DIR .. "/writer.lua", module_path("core.text.engine.table_util"),
				module_path("core.text.engine.utils_core"), module_path(TARGET), CACHE,
			})
			helpers.assert_eq(f.files[CACHE], digest(8) .. "\n" .. digest(9) .. "\n" .. PAYLOAD)
		end)
	end)
end

--- Every identity that cannot be proved.
local function identity_failure_cases()
	helpers.it("parses without the cache when the identity cannot be proved, and says why", function()
		local searchpath = package.searchpath
		local function hide(name)
			package.searchpath = function(module, ...)
				if module == name then return nil, "hidden" end
				return searchpath(module, ...)
			end
		end
		local settled, failure = pcall(with_cache, function(f)
			memory_ports(f)
			local utils = module_path("core.text.engine.utils_core")
			local native_read, native_hash = f.ports.read, f.ports.hash
			local function reads(answer)
				f.cache._reset()
				f.ports.read = function(path)
					if path == utils then return answer, "permission denied" end
					return native_read(path)
				end
				f.cache.init({ cache_path = CACHE, ports = f.ports })
			end
			local function hashes(refused_bytes)
				f.cache._reset()
				f.ports.read = native_read
				f.ports.hash = function(bytes) return bytes ~= refused_bytes and native_hash(bytes) or "no digest" end
				f.cache.init({ cache_path = CACHE, ports = f.ports })
			end
			for _, case in ipairs({
				{ function() f.listing = { "notes.txt", "lua" } end, "registry parser identity found no TOML parser source" },
				{ function() f.listing = nil; hide("core.text.engine.toml_codec.codec") end,
					"registry parser identity could not find the TOML codec" },
				{ function() hide("core.text.engine.table_util") end,
					"registry parser identity could not find core.text.engine.table_util" },
				{ function() package.searchpath = searchpath; reads(nil) end,
					"registry parser identity could not read '" .. utils .. "' (permission denied)" },
				{ function() hashes("source of utils_core.lua") end, "registry cache could not hash " .. utils },
				{ function() hashes(SOURCE) end, "registry cache could not hash " .. REGISTRY },
			}) do
				case[1]()
				f.files[CACHE] = "an older cache"
				helpers.assert_eq(f.load(), { issued = 1, model = { answer = 42 } })
				helpers.assert_eq(f.lines, { "warn " .. TAG .. "cache identity failed: " .. case[2] .. FALLBACK, MISS })
				helpers.assert_eq(f.calls, {}, "an unproved identity publishes no cache")
				helpers.assert_eq(f.files[CACHE], "an older cache", "and reads none")
			end
		end)
		package.searchpath = searchpath
		if not settled then error(failure, 0) end
	end)

	helpers.it("names the parser and registry digests that a hash port refuses", function()
		with_cache(function(f)
			memory_ports(f)
			local native_hash = f.ports.hash
			for prefix, what in pairs({ ["^typed%-registry"] = "the parser identity", ["^%x+:%x+$"] = "the registry identity" }) do
				f.cache._reset()
				f.ports.hash = function(bytes) return bytes:find(prefix) and "no digest" or native_hash(bytes) end
				f.cache.init({ cache_path = CACHE, ports = f.ports })
				helpers.assert_eq(f.load().issued, 1)
				helpers.assert_eq(f.lines[1], "warn " .. TAG .. "cache identity failed: registry cache could not hash " .. what .. FALLBACK)
			end
		end)
	end)
end

helpers.describe("registry cache identity", function()
	identity_cases()
	identity_failure_cases()
end)





-- ===========================
-- ===========================
-- ======= 3/ Outcomes =======
-- ===========================
-- ===========================

--- Misses, hits and rebuilt caches.
local function hit_cases()
	helpers.it("publishes a miss, then serves the validated hit without a parse", function()
		with_cache(function(f)
			memory_ports(f)
			helpers.assert_eq(f.load(), { issued = 1, model = { answer = 42 } })
			helpers.assert_eq(f.lines, { MISS, PUBLISHED })
			helpers.assert_eq(f.calls, { "ensure /state/cache", "write " .. CACHE })
			helpers.assert_eq(f.parses, 1)
			helpers.assert_eq(f.load(), { issued = 1, model = { answer = 42 } })
			helpers.assert_eq(f.lines, { "info " .. TAG .. "parse cache hit, validated in 12.5 ms." })
			helpers.assert_eq(f.calls, {})
			helpers.assert_eq(f.parses, 0)
		end)
	end)

	helpers.it("rebuilds a stale, corrupt or invalid cache with its own line", function()
		with_cache(function(f)
			memory_ports(f)
			f.load()
			local good = f.files[CACHE]
			f.files[CACHE] = string.rep("f", 64) .. good:sub(65)
			helpers.assert_eq(f.load().model, { answer = 42 })
			helpers.assert_eq(f.lines, { "info " .. TAG .. "parse cache is stale: registry cache was built from another "
				.. "parser or registry" .. FALLBACK, MISS, PUBLISHED })
			helpers.assert_eq(f.files[CACHE], good)

			f.files[CACHE] = "garbage"
			helpers.assert_eq(f.load().model, { answer = 42 })
			helpers.assert_eq(f.lines, { "warn " .. TAG .. "parse cache refused: registry cache envelope is malformed" .. FALLBACK,
				MISS, PUBLISHED })

			f.refuse_model = function(index) return index == 1 end
			helpers.assert_eq(f.load(), { issued = 2, model = { answer = 42 } })
			helpers.assert_eq(f.lines, { "warn " .. TAG .. "parse cache refused: its model fails validation (chain broken)" .. FALLBACK,
				MISS, PUBLISHED })
			helpers.assert_eq(f.parses, 1)
		end)
	end)
end

--- Sources and caches that are refused.
local function failure_cases()
	helpers.it("refuses a source that does not parse or validate and publishes nothing", function()
		with_cache(function(f)
			memory_ports(f)
			f.refuse_model = function() return true end
			helpers.assert_eq({ f.load() }, { nil, "chain broken" })
			helpers.assert_eq(f.lines, {})
			f.files[REGISTRY] = "not = [toml"
			local registry, detail = f.load()
			helpers.assert_nil(registry)
			helpers.assert_eq(detail, "the registry '" .. REGISTRY .. "' is not valid TOML")
			local Codec = require("core.text.engine.toml_codec")
			for _, answer in ipairs({ function() error("parser raised") end, function() return "text" end }) do
				Codec.decode = answer
				registry, detail = f.load()
				helpers.assert_nil(registry)
				helpers.assert_eq(detail, "the registry '" .. REGISTRY .. "' is not valid TOML")
			end
			helpers.assert_eq({ f.calls, f.validated }, { {}, {} })
		end)
	end)

	helpers.it("still returns the registry when it cannot be cached, and says why", function()
		with_cache(function(f)
			memory_ports(f)
			f.write_refusal = "disk full"
			helpers.assert_eq(f.load().issued, 1)
			helpers.assert_eq(f.lines, { MISS, "warn " .. TAG .. "cache could not be published: disk full." })
			f.write_refusal, f.folder = nil, false
			helpers.assert_eq(f.load().issued, 1)
			helpers.assert_eq(f.lines, { MISS, "warn " .. TAG .. "cache could not be published: the cache folder could not be created." })
			helpers.assert_eq(f.calls, { "ensure /state/cache" })

			local Codec = require("core.text.engine.toml_codec")
			Codec.decode = function() return { print } end
			helpers.assert_eq(f.load().issued, 1)
			helpers.assert_eq(f.lines, { MISS,
				"warn " .. TAG .. "cache could not be encoded: registry cache contains an unsupported function value." })
			helpers.assert_eq(f.calls, {})
		end)
	end)

	helpers.it("has no folder to create for a bare cache name", function()
		with_cache(function(f)
			memory_ports(f)
			f.cache._reset()
			f.cache.init({ cache_path = "registry.cache", ports = f.ports })
			helpers.assert_eq(f.load().issued, 1)
			helpers.assert_eq(f.lines[2], "warn " .. TAG .. "cache could not be published: the cache folder could not be created.")
			helpers.assert_eq(f.calls, {})
		end)
	end)
end

helpers.describe("registry cache load outcomes", function()
	hit_cases()
	failure_cases()
end)





-- ===============================
-- ===============================
-- ======= 4/ Native ports =======
-- ===============================
-- ===============================


--- The cache folder and its publication.
local function folder_cases()
	helpers.it("creates the folder, publishes through a stage and reads the hit back", function()
		with_native(function(f)
			local moved = {}
			local rename = os.rename
			os.rename = function(from, to) moved[#moved + 1] = { from, to }; return rename(from, to) end
			helpers.assert_eq(f.load().model, { answer = 42 })
			helpers.assert_eq(f.made, { f.root .. "/a", f.root .. "/a/b" }, "parents first")
			helpers.assert_eq(moved, { { f.cache_path .. ".stage", f.cache_path } })
			helpers.assert_eq(f.published():sub(-#PAYLOAD), PAYLOAD)
			helpers.assert_eq(f.lines[1], (MISS:gsub("12%.5", "2.5")), "the clock is read in nanoseconds")
			helpers.assert_eq(f.lines[2], PUBLISHED)
			f.step = 2500000000000
			helpers.assert_eq(f.load().model, { answer = 42 })
			helpers.assert_eq(f.lines, { "info " .. TAG .. "parse cache hit, validated in 2500000.0 ms." })
		end)
	end)

	helpers.it("refuses a cache folder that is a file or that cannot be made", function()
		local refusal = "warn " .. TAG .. "cache could not be published: the cache folder could not be created."
		with_native(function(f)
			for _, answer in ipairs({ false, "made" }) do
				f.mkdir_answer = answer
				helpers.assert_eq(f.load().issued, 1)
				helpers.assert_eq(f.lines[2], refusal)
				helpers.assert_eq(f.made, { f.root .. "/a" }, "a refused parent stops the walk")
			end
			f.mkdir_answer = nil
			local file = assert(io.open(f.root .. "/a", "wb"))
			assert(file:close())
			f.load()
			helpers.assert_eq(f.lines[2], refusal)
			helpers.assert_eq(f.made, {}, "no folder is made below a file")
		end)
	end)

	helpers.it("stops the folder walk at the filesystem root", function()
		with_native(function(f)
			hs.fs.attributes = function() return nil end
			f.mkdir_answer = false
			f.cache._reset()
			f.cache.init({ cache_path = "/top/registry.cache" })
			f.load()
			helpers.assert_eq(f.made, { "/top" })
			f.cache._reset()
			f.cache.init({ cache_path = "top/registry.cache" })
			f.load()
			helpers.assert_eq(f.made, { "top" })
		end)
	end)
end

--- Failed publications and reads.
local function stage_failure_cases()
	helpers.it("removes its stage after each failed publication and keeps the reason", function()
		with_native(function(f)
			local open, rename = io.open, os.rename
			local stage = f.cache_path .. ".stage"
			--- Opens the stage through a handle whose write or close may refuse.
			local function staged(write, close)
				io.open = function(path, mode)
					local handle, detail = open(path, mode)
					if path ~= stage or not handle then return handle, detail end
					helpers.assert_eq(mode, "wb")
					return {
						write = function(_, bytes)
							if write then return nil, write end
							return handle:write(bytes)
						end,
						close = function()
							handle:close()
							if close then return nil, close end
							return true
						end,
					}
				end
			end
			local function refused(reason)
				helpers.assert_eq(f.load().issued, 1)
				helpers.assert_eq(f.lines[2], "warn " .. TAG .. "cache could not be published: " .. reason .. ".")
				helpers.assert_nil(f.published())
				local left = open(stage, "rb")
				helpers.assert_nil(left, "no stage remains")
			end
			staged("disk full", nil)
			refused("disk full")
			staged(nil, "late flush failed")
			refused("late flush failed")
			io.open = function(path, mode)
				if path == stage then return nil, "stage refused" end
				return open(path, mode)
			end
			refused("stage refused")
			io.open = open
			os.rename = function() return nil, "rename refused" end
			refused("rename refused")
			os.rename = rename
			f.load()
			helpers.assert_true(f.published() ~= nil)
		end)
	end)
end

--- Unreadable registries and parser folders.
local function read_failure_cases()
	helpers.it("reports the reason a registry could not be read whole", function()
		with_native(function(f)
			local open = io.open
			local function read_through(answer)
				io.open = function(path, mode)
					if path ~= f.registry then return open(path, mode) end
					helpers.assert_eq(mode, "rb")
					return answer
				end
				local registry, detail = f.load()
				helpers.assert_nil(registry)
				return (detail:gsub("^the registry '" .. f.registry:gsub("%p", "%%%0") .. "' could not be read ", ""))
			end
			helpers.assert_eq(read_through({
				read = function(_, format) helpers.assert_eq(format, "a"); return nil, "is a directory" end,
				close = function() return true end,
			}), "(is a directory)")
			helpers.assert_eq(read_through({
				read = function() return SOURCE end, close = function() return nil end,
			}), "(close failed)")
			io.open = open
			assert(os.remove(f.registry))
			local registry, detail = f.load()
			helpers.assert_nil(registry)
			helpers.assert_contains(detail, "No such file")
		end)
	end)

	helpers.it("treats an unlisted parser folder as an unproved identity", function()
		with_native(function(f)
			f.unlisted = true
			helpers.assert_eq(f.load().issued, 1)
			helpers.assert_contains(f.lines[1],
				"cache identity failed: registry parser identity could not list '" .. CODEC_DIR .. "' (")
			helpers.assert_contains(f.lines[1], "cannot open " .. CODEC_DIR .. ")" .. FALLBACK)
			helpers.assert_nil(f.published())
		end)
	end)
end

helpers.describe("registry cache native ports", function()
	folder_cases()
	stage_failure_cases()
	read_failure_cases()
end)
