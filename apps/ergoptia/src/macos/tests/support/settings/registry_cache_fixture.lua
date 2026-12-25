--- tests/support/settings/registry_cache_fixture.lua

--- ==============================================================================
--- MODULE: Registry Cache Fixture
--- DESCRIPTION:
--- A fresh registry cache whose log lines, validator and parser are observed,
--- its in-memory ports and the log lines the suites expect.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local TARGET = "settings.engine.registry_cache"
local OWNED = {
	TARGET, "core.logger.engine.logger", "core.fs.engine.dir", "settings.engine.migration.migrate",
	"core.text.engine.toml_codec",
}
local REGISTRY = "/shared/migrations.toml"
local CACHE = "/state/cache/registry.cache"
local SOURCE = "answer = 42\n"
local PAYLOAD = "T\0\0\0\0\0\0\0\1\0\0\0\6answerI\0\0\0\0\0\0\0\42"

--- Resolves a production module as the identity must find it.
local function module_path(name) return assert(package.searchpath(name, package.path)) end

local CODEC_DIR = module_path("core.text.engine.toml_codec.codec"):match("^(.*)/[^/]+$")

--- Loads a fresh cache whose log lines, validator and parser are observed.
--- @param body function Receives the observation context.
--- @param f table|nil Context prepared by the caller.
local function with_cache(body, f)
	helpers.with_fresh_modules(OWNED, function()
		f = f or {}
		f.lines, f.validated, f.parses = {}, {}, 0
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn" }) do
			logger[level] = function(tag, message, ...)
				f.lines[#f.lines + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["settings.engine.migration.migrate"] = {
			validate_registry = function(model)
				f.validated[#f.validated + 1] = model
				if f.refuse_model and f.refuse_model(#f.validated) then return nil, "chain broken" end
				return { issued = #f.validated, model = model }
			end,
		}
		local Codec = require("core.text.engine.toml_codec")
		local decode = Codec.decode
		Codec.decode = function(...)
			f.parses = f.parses + 1
			return decode(...)
		end
		f.cache = require(TARGET)
		-- The codec facade returns a module other suites keep: put its parser back.
		local ok, err = pcall(body, f)
		Codec.decode = decode
		if not ok then error(err, 0) end
	end)
end

--- Adds in-memory ports with a recorded hash and a scripted clock.
local function memory_ports(f)
	f.files = { [REGISTRY] = SOURCE }
	f.hashed, f.reads, f.calls, f.ticks = {}, {}, {}, { 100, 112.5 }
	local digests, count = {}, 0
	f.ports = {
		hash = function(bytes)
			f.hashed[#f.hashed + 1] = bytes
			if not digests[bytes] then
				count = count + 1
				digests[bytes] = string.format("%064x", count)
			end
			return digests[bytes]
		end,
		read = function(path)
			f.reads[#f.reads + 1] = path
			local bytes = f.files[path]
			if bytes == nil and path:find("%.lua$") then bytes = "source of " .. path:match("[^/]+$") end
			if bytes == nil then return nil, "missing" end
			return bytes
		end,
		write = function(path, bytes)
			f.calls[#f.calls + 1] = "write " .. path
			if f.write_refusal then return nil, f.write_refusal end
			f.files[path] = bytes
			return true
		end,
		list_dir = function(dir)
			helpers.assert_eq(dir, CODEC_DIR)
			return f.listing or { "writer.lua", "codec.lua", "notes.txt", "codec.luac" }
		end,
		ensure_dir = function(dir)
			f.calls[#f.calls + 1] = "ensure " .. dir
			return f.folder ~= false
		end,
		clock = function() return table.remove(f.ticks, 1) end,
	}
	f.cache.init({ cache_path = CACHE, ports = f.ports })
	--- Loads with a fresh observation of 12.5 ms.
	function f.load()
		f.lines, f.validated, f.hashed, f.calls, f.parses = {}, {}, {}, {}, 0
		f.ticks = { 100, 112.5 }
		return f.cache.load_registry(REGISTRY)
	end
end

local TAG = "settings.engine.registry_cache Registry "
local MISS = "info " .. TAG .. "parse cache miss, authoritative parse validated in 12.5 ms."
local PUBLISHED = "info " .. TAG .. "parse cache published (" .. #PAYLOAD .. " payload bytes)."
local FALLBACK = "; parsing the authoritative source."

--- Runs one case over the default ports, a real scratch folder and an hs double.
local function with_native(body)
	local lfs = require("lfs")
	local previous_hs, open, rename = _G.hs, io.open, os.rename
	local root = os.tmpname()
	os.remove(root)
	assert(lfs.mkdir(root))
	local registry = root .. "/migrations.toml"
	local handle = assert(open(registry, "wb"))
	assert(handle:write(SOURCE))
	assert(handle:close())
	-- The folder wrapper captures hs when it loads, so the double comes first.
	local f = { root = root, registry = registry, made = {}, now = 5000000, cache_path = root .. "/a/b/registry.cache" }
	_G.hs = {
		hash = { SHA256 = function(bytes)
			return string.format("%064X", #bytes)
		end },
		timer = { absoluteTime = function()
			f.now = f.now + (f.step or 2500000)
			return f.now
		end },
		fs = {
			attributes = function(path) return lfs.attributes(path) end,
			mkdir = function(path)
				f.made[#f.made + 1] = path
				if f.mkdir_answer ~= nil then return f.mkdir_answer end
				return lfs.mkdir(path)
			end,
			dir = function(path)
				if f.unlisted then error("cannot open " .. path) end
				return lfs.dir(path)
			end,
		},
	}
	local ok, err = pcall(with_cache, function()
		f.cache.init({ cache_path = f.cache_path })
		function f.load()
			f.lines, f.made, f.validated = {}, {}, {}
			return f.cache.load_registry(registry)
		end
		function f.published()
			local file = open(f.cache_path, "rb")
			local bytes = file and file:read("a")
			if file then file:close() end
			return bytes
		end
		body(f)
	end, f)
	_G.hs, io.open, os.rename = previous_hs, open, rename
	assert(os.execute("rm -rf '" .. root .. "'"))
	if not ok then error(err, 0) end
end

M.TARGET = TARGET
M.REGISTRY = REGISTRY
M.CACHE = CACHE
M.SOURCE = SOURCE
M.PAYLOAD = PAYLOAD
M.CODEC_DIR = CODEC_DIR
M.module_path = module_path
M.with_cache = with_cache
M.memory_ports = memory_ports
M.TAG = TAG
M.MISS = MISS
M.PUBLISHED = PUBLISHED
M.FALLBACK = FALLBACK

M.with_native = with_native
return M
