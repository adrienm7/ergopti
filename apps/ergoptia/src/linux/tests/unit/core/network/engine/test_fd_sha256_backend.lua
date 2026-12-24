--- tests/unit/core/network/engine/test_fd_sha256_backend.lua

--- ==============================================================================
--- MODULE: Retained Descriptor Digest Native Backend
--- DESCRIPTION:
--- Hashes unlinked files through the real libuv and OpenSSL backend against the
--- FIPS 180-4 examples, then replaces one native function at a time.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local uv = require("luv")
local ffi = require("ffi")
local Clock = require("core.logger.engine.monotonic")

local eq = helpers.assert_eq
local MODULE = "core.network.engine.fd_sha256"
local ABC = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
local MILLION = "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
local UNKNOWN = require("tests.support.core.fd_digest_fixture").UNKNOWN
-- The bound only ends a hang: every case ends on its own delivery.
local HANG_MS = 60000

--- Builds the native backend over replaced modules.
--- @param doubles table|nil Module doubles by name.
--- @return table factory
local function backend(doubles)
	local names = {}
	for name in pairs(doubles or {}) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, double in pairs(doubles or {}) do package.loaded[name] = double end
	local ok, factory = pcall(function() return helpers.fresh_module(MODULE).native() end)
	restore()
	if not ok then error(factory, 0) end
	return factory
end

--- An FFI whose crypto library has some functions replaced.
--- @param overrides table Function doubles by name, given the real library first.
--- @return table
local function crypto_over(overrides)
	return setmetatable({ load = function(soname)
		local real = ffi.load(soname)
		return setmetatable({}, { __index = function(_, name)
			local override = overrides[name]
			if not override then return real[name] end
			return function(...) return override(real, ...) end
		end })
	end }, { __index = ffi })
end

--- Hashes one unlinked file and waits for its delivery and its closed handles.
--- @param factory table
--- @param bytes string
--- @param length number|nil Committed length, #bytes by default.
--- @param fd number|nil Another descriptor to read instead.
--- @return string|nil digest
--- @return table|nil receipt
local function hash(factory, bytes, length, fd)
	local path = os.tmpname()
	local file = assert(uv.fs_open(path, "w+", 384))
	assert(uv.fs_unlink(path))
	assert(uv.fs_write(file, bytes, 0) == #bytes)
	local delivered
	local operation = assert(factory.start(fd or file, length or #bytes, function() return true end, Clock.now_ms() + HANG_MS,
		function(digest, receipt) delivered = { digest = digest, receipt = receipt } end))
	while not delivered or not operation:is_settled() do uv.run("once") end
	assert(uv.fs_close(file))
	return delivered.digest, delivered.receipt
end

helpers.describe("native descriptor digest", function()
	helpers.it("answers the published digests of an unlinked file over several reads", function()
		local factory = backend()
		for _, case in ipairs({ { "abc", ABC }, { ("a"):rep(1000000), MILLION } }) do
			local digest, receipt = hash(factory, case[1])
			eq(digest, case[2])
			eq(receipt, nil)
		end
	end)
	helpers.it("refuses a file whose length is not the committed one", function()
		local factory = backend()
		for _, length in ipairs({ 2, 4 }) do
			local digest, receipt = hash(factory, "abc", length)
			eq(digest, nil)
			eq(receipt, UNKNOWN)
		end
	end)
	helpers.it("types the native error of an unreadable descriptor", function()
		local folder = assert(uv.fs_open("/", "r", 0))
		local digest, receipt = hash(backend(), "abc", 3, folder)
		assert(uv.fs_close(folder))
		eq(digest, nil)
		eq(receipt.native_errno, "EISDIR")
		eq(receipt.failure_provenance, "verified")
	end)
	helpers.it("reads an errno only from the forms libuv prints", function()
		for _, case in ipairs({ { "EIO: i/o error", "EIO" }, { "EIO", "EIO" }, { "E2BIG: too big", "E2BIG" }, { "xEIO: error" }, { "EIO error" },
			{ "error" }, { 5 }, { { "EIO" } } }) do
			local luv = setmetatable({ fs_read = function(_, _, _, callback) callback(case[1]); return {} end }, { __index = uv })
			local digest, receipt = hash(backend({ luv = luv }), "abc")
			eq(digest, nil)
			eq(receipt.native_errno, case[2], helpers.inspect(case[1]))
		end
	end)
	helpers.it("frees each context once, a refused initialisation included", function()
		for _, case in ipairs({ { nil, 1, ABC }, { "EVP_DigestInit_ex", 1 }, { "EVP_DigestUpdate", 1 }, { "EVP_DigestFinal_ex", 1 } }) do
			for _, status in ipairs({ 0, -1, 2 }) do
				local frees = 0
				local overrides = { EVP_MD_CTX_free = function(real, context) frees = frees + 1; real.EVP_MD_CTX_free(context) end }
				if case[1] then overrides[case[1]] = function(real, ...) real[case[1]](...); return status end end
				local digest, receipt = hash(backend({ ffi = crypto_over(overrides) }), "abc")
				eq(digest, case[3])
				eq(receipt, not case[3] and UNKNOWN or nil)
				eq(frees, case[2], tostring(case[1]))
			end
		end
	end)
end)

helpers.describe("native descriptor digest construction", function()
	helpers.it("frees nothing when no context was allocated", function()
		for _, absent in ipairs({ function() return nil end, function() return ffi.cast("void *", 0) end }) do
			local frees = 0
			local digest, receipt = hash(backend({ ffi = crypto_over({ EVP_MD_CTX_new = absent, EVP_MD_CTX_free = function() frees = frees + 1 end }) }), "abc")
			eq(digest, nil)
			eq(receipt, UNKNOWN)
			eq(frees, 0)
		end
	end)
	helpers.it("refuses a digest of another length", function()
		for _, length in ipairs({ 31, 33, 0 }) do
			local digest = hash(backend({ ffi = crypto_over({ EVP_DigestFinal_ex = function(real, context, output, size)
				real.EVP_DigestFinal_ex(context, output, size)
				size[0] = length
				return 1
			end }) }), "abc")
			eq(digest, nil)
		end
	end)
	helpers.it("builds no backend without its generated descriptor, Linux or its declarations", function()
		local function descriptor(value) return { ["_generated.native_runtime"] = { archive_digest_runtime = value } } end
		assert(backend(descriptor({ schema_version = 1, soname = "libcrypto.so.3" })))
		for _, doubles in ipairs({ { ["_generated.native_runtime"] = true }, descriptor(nil), descriptor("libcrypto.so.3"),
			descriptor({ schema_version = 2, soname = "libcrypto.so.3" }), descriptor({ schema_version = 1, soname = "libcrypto.so.1" }),
			descriptor({ schema_version = 1 }), { ffi = setmetatable({ os = "BSD" }, { __index = ffi }) },
			{ ["core.network.engine.openssl_library"] = { declare = function() return false, "refused" end } } }) do
			eq(pcall(backend, doubles), false)
		end
		for message, doubles in pairs({ ["Generated FD digest runtime descriptor unavailable"] = descriptor(nil),
			["FD digest requires Linux"] = { ffi = setmetatable({ os = "BSD" }, { __index = ffi }) } }) do
			local _, err = pcall(backend, doubles)
			assert(tostring(err):find(message, 1, true), tostring(err))
		end
	end)
	helpers.it("declares every function it calls through the library owner", function()
		local declared
		backend({ ["core.network.engine.openssl_library"] = { declare = function(list) declared = table.concat(list, "\n"); return true end } })
		for _, name in ipairs({ "EVP_MD_CTX_new", "EVP_MD_CTX_free", "EVP_sha256", "EVP_DigestInit_ex", "EVP_DigestUpdate", "EVP_DigestFinal_ex",
			"evp_md_st", "evp_md_ctx_st", "engine_st" }) do
			assert(declared:find("%f[%w_]" .. name .. "%f[^%w_]"), name)
		end
	end)
end)
