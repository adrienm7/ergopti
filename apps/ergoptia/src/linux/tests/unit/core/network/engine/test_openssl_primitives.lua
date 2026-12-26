--- tests/unit/core/network/engine/test_openssl_primitives.lua

--- ==============================================================================
--- MODULE: Native OpenSSL Primitives
--- DESCRIPTION:
--- Runs the digest, cipher and Base64 bindings over the real library against
--- published vectors, and replaces one native function at a time to prove that a
--- refused call never becomes a result and always releases its secrets.
---
--- FEATURES & RATIONALE:
--- 1. Vectors: FIPS 180-4 examples (abc, two blocks, one million a), NIST
---    SP 800-38A F.2.5 (CBC-AES256) and RFC 4648 section 10.
--- 2. C types outlive a reloaded module, so the reload double answers a second
---    struct declaration as the first one: the order of test files cannot change
---    which functions a fresh binding admits.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local ffi = require("ffi")
local Native = require("core.network.engine.openssl_library")

local eq = helpers.assert_eq
local LIBRARY, DIGEST = "core.network.engine.openssl_library", "core.network.engine.openssl_digest"
local CIPHER = "core.network.engine.openssl_cipher"
local ABC = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
local EMPTY = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
local TWO_BLOCKS = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
local TWO_BLOCKS_DIGEST = "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
local MILLION_DIGEST = "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"


-- =====================================
-- =====================================
-- ======= 1/ Library Doubles ==========
-- =====================================
-- =====================================

--- Bytes of a hexadecimal text.
--- @param hex string
--- @return string
local function bytes_of(hex)
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- Loads one private binding over the real library with some functions replaced.
--- @param module string DIGEST or CIPHER.
--- @param overrides table|nil Function doubles by name; false makes a symbol absent.
--- @param cdef function|nil Replaces the declaration.
--- @return table binding
local function binding_of(module, overrides, cdef)
	overrides = overrides or {}
	local library = setmetatable({}, { __index = function(_, name)
		if overrides[name] == false then error("missing symbol " .. name) end
		return overrides[name] or Native.library[name]
	end })
	local declared = setmetatable({ cdef = cdef or function(text)
		local ok, err = pcall(ffi.cdef, text)
		if not ok and not tostring(err):find("attempt to redefine", 1, true) then error(err, 0) end
	end }, { __index = ffi })
	return helpers.load_module_with_dependency(module, LIBRARY, { ffi = declared, library = library })
end

--- Runs one case and puts back the module a private load leaves cached.
--- @param body function
local function isolated(body)
	local restore = helpers.keep_loaded({ DIGEST, CIPHER, LIBRARY })
	local ok, err = pcall(body)
	restore()
	if not ok then error(err, 0) end
end


-- =====================================
-- =====================================
-- ======= 2/ Library Ownership ========
-- =====================================
-- =====================================

--- Loads the library owner over a scripted FFI.
--- @param double table|false FFI double, or false for a runtime without FFI.
--- @return table owner
local function owner_over(double)
	return helpers.load_module_with_dependency(LIBRARY, "ffi", double)
end

helpers.describe("OpenSSL library owner", function()
	helpers.it("retains the first admitted OpenSSL generation and stops there", function()
		isolated(function()
			for _, case in ipairs({ { present = { ["libcrypto.so.3"] = true, ["libcrypto.so.4"] = true }, soname = "libcrypto.so.3", loads = 1 },
				{ present = { ["libcrypto.so.4"] = true }, soname = "libcrypto.so.4", loads = 2 }, { present = {}, loads = 2 } }) do
				local loads, handle = 0, {}
				local double = { load = function(soname)
					loads = loads + 1
					if not case.present[soname] then error("cannot open " .. soname) end
					return handle
				end }
				local owner = owner_over(double)
				eq(loads, case.loads)
				eq(owner.soname, case.soname)
				eq(rawequal(owner.library, handle), case.soname ~= nil)
				eq(rawequal(owner.ffi, double), case.soname ~= nil)
			end
		end)
	end)
	helpers.it("declares one at a time, accepts a redefinition and stops at a refusal", function()
		isolated(function()
			local seen = {}
			local owner = owner_over({ load = function() return {} end, cdef = function(text)
				seen[#seen + 1] = text
				if text == "again" then error("attempt to redefine 'again'", 0) end
				if text == "bad" then error("declaration specifier expected") end
			end })
			local ok, err = owner.declare({ "first", "again", "last" })
			eq(ok, true)
			eq(err, nil)
			ok, err = owner.declare({ "bad", "never" })
			eq(ok, false)
			assert(err:find("declaration specifier expected", 1, true), err)
			eq(seen, { "first", "again", "last", "bad" })
		end)
	end)
	helpers.it("answers no library and refuses declarations without FFI", function()
		isolated(function()
			local owner = owner_over(false)
			eq(owner.library, nil)
			local ok, err = owner.declare({ "int f(void);" })
			eq(ok, false)
			eq(err, "ffi unavailable")
		end)
	end)
end)


-- =====================================
-- =====================================
-- ======= 3/ SHA-256 ==================
-- =====================================
-- =====================================

helpers.describe("OpenSSL SHA-256 binding", function()
	helpers.it("answers the published digests, NUL bytes included", function()
		isolated(function()
			local digest = binding_of(DIGEST)
			eq(digest.available, true)
			eq(digest.streaming, true)
			for _, case in ipairs({ { "abc", ABC }, { "", EMPTY }, { TWO_BLOCKS, TWO_BLOCKS_DIGEST }, { ("a"):rep(1000000), MILLION_DIGEST } }) do
				local value, reason = digest.sha256(case[1])
				eq(value, case[2])
				eq(reason, nil)
			end
			assert(digest.sha256("abc\0") ~= ABC, "a trailing NUL is a byte of the input")
			local value, reason = digest.sha256(7)
			eq(value, nil)
			eq(reason, "expected a byte string")
		end)
	end)
	helpers.it("extends a stream after a digest and never through a copy", function()
		isolated(function()
			local digest = binding_of(DIGEST)
			local stream, reason = digest.stream()
			eq(reason, nil)
			eq(stream.digest(), EMPTY)
			eq(stream.update("a"), true)
			local copy = stream.copy()
			eq(stream.update(""), true)
			eq(stream.update("bc"), true)
			eq(stream.digest(), ABC)
			eq(stream.digest(), ABC, "a digest leaves the stream as it was")
			eq(copy.update(TWO_BLOCKS:sub(2)), true)
			eq(copy.digest(), TWO_BLOCKS_DIGEST)
			eq(stream.digest(), ABC)
			for _, value in ipairs({ 7, {}, false }) do
				local accepted, refusal = pcall(stream.update, value)
				eq(accepted, false, "a digest takes bytes only")
				helpers.assert_contains(refusal, "a digest update takes bytes")
			end
			eq(stream.digest(), ABC)
		end)
	end)
end)

helpers.describe("OpenSSL SHA-256 refusals", function()
	helpers.it("refuses each native step the library refuses", function()
		isolated(function()
			for _, status in ipairs({ 0, 2, -1 }) do
				local function refuse() return status end
				local stream, reason = binding_of(DIGEST, { SHA256_Init = refuse }).stream()
				eq(stream, nil)
				eq(reason, "OpenSSL refused to start a SHA256 stream")
				stream = binding_of(DIGEST, { SHA256_Update = refuse }).stream()
				eq(stream.update("abc"), false)
				eq(stream.update(""), true, "no byte needs no native call")
				eq(binding_of(DIGEST, { SHA256_Final = refuse }).stream().digest(), nil)
			end
			for _, case in ipairs({ { function() return ffi.cast("void *", 0) end, "OpenSSL SHA256 refused the input" },
				{ function() return nil end, "OpenSSL SHA256 refused the input" }, { function() error("native failure") end, "native failure" } }) do
				local value, reason = binding_of(DIGEST, { SHA256 = case[1] }).sha256("abc")
				eq(value, nil)
				assert(reason:find(case[2], 1, true), reason)
			end
		end)
	end)
	helpers.it("admits only the functions the library declares and exports", function()
		isolated(function()
			local function unavailable(digest, label)
				eq(digest.available, false, label)
				eq(digest.streaming, false, label)
				local value, reason = digest.sha256("abc")
				eq(value, nil, label)
				eq(reason, "OpenSSL 3 SHA256 binding unavailable", label)
				value, reason = digest.stream()
				eq(value, nil, label)
				eq(reason, "OpenSSL streaming SHA256 binding unavailable", label)
			end
			unavailable(helpers.load_module_with_dependency(DIGEST, LIBRARY, {}), "no library")
			unavailable(binding_of(DIGEST, nil, function() error("declaration") end), "no declaration")
			unavailable(binding_of(DIGEST, { SHA256 = false }), "no symbol")
			for _, symbol in ipairs({ "SHA256_Init", "SHA256_Update", "SHA256_Final" }) do
				local digest = binding_of(DIGEST, { [symbol] = false })
				eq(digest.available, true, symbol)
				eq(digest.sha256("abc"), ABC, symbol)
				eq(digest.streaming, false, symbol)
				eq(digest.stream(), nil, symbol)
			end
			local digest = binding_of(DIGEST, nil, function(text)
				if text:find("SHA256_CTX", 1, true) or text:find("sha256_ctx", 1, true) then error("struct refused") end
			end)
			eq(digest.sha256("abc"), ABC)
			eq(digest.streaming, false)
		end)
	end)
end)


-- =====================================
-- =====================================
-- ======= 4/ AES-256-CBC ==============
-- =====================================
-- =====================================

local KEY = "603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4"
local IV = "000102030405060708090a0b0c0d0e0f"
local PLAIN = bytes_of("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51"
	.. "30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710")
-- SP 800-38A F.2.5, then the PKCS#7 block `openssl enc -aes-256-cbc` appends.
local CIPHERTEXT = bytes_of("f58c4c04d6e5f1ba779eabfb5f7bfbd69cfc4e967edb808d679f777bc6702c7d"
	.. "39f23369a9d9bacfa530e26304231461b2eb05e2c39be9fcda6c19078c6a9d1b" .. "3f461796d6b0d6b2e0c2a72b4d80e644")
local REFUSED = "native AES operation refused"

helpers.describe("OpenSSL AES-256-CBC binding", function()
	helpers.it("matches the published vector in both directions", function()
		isolated(function()
			local cipher = binding_of(CIPHER)
			eq(cipher.available, true)
			local value, reason = cipher.encrypt(KEY, IV, PLAIN)
			eq(value, CIPHERTEXT)
			eq(reason, nil)
			eq(cipher.encrypt(KEY:upper(), IV:upper(), PLAIN), CIPHERTEXT)
			value, reason = cipher.decrypt(KEY, IV, CIPHERTEXT)
			eq(value, PLAIN)
			eq(reason, nil)
		end)
	end)
	helpers.it("pads every length to the next block and restores it", function()
		isolated(function()
			local cipher = binding_of(CIPHER)
			for length = 0, 33 do
				local text = ("\0x"):rep(17):sub(1, length)
				local encrypted = cipher.encrypt(KEY, IV, text)
				eq(#encrypted, length - length % 16 + 16)
				eq(cipher.decrypt(KEY, IV, encrypted), text)
			end
		end)
	end)
	helpers.it("refuses input it cannot frame without a native call", function()
		isolated(function()
			local contexts = 0
			local cipher = binding_of(CIPHER, { EVP_CIPHER_CTX_new = function()
				contexts = contexts + 1
				return Native.library.EVP_CIPHER_CTX_new()
			end })
			for _, text in ipairs({ 7, false }) do
				for _, operation in ipairs({ cipher.encrypt, cipher.decrypt }) do
					local value, reason = operation(KEY, IV, text)
					eq(value, nil)
					eq(reason, "invalid AES input length")
				end
			end
			for _, text in ipairs({ "", "x", ("x"):rep(15), ("x"):rep(17) }) do
				local value, reason = cipher.decrypt(KEY, IV, text)
				eq(value, nil)
				eq(reason, "invalid AES ciphertext length")
			end
			for _, pair in ipairs({ { KEY:sub(2), IV }, { KEY .. "0", IV }, { KEY:sub(3), IV }, { "g" .. KEY:sub(2), IV }, { KEY, IV .. "00" },
				{ KEY, IV:sub(2) .. " " }, { 7, IV }, { KEY, false } }) do
				local value, reason = cipher.encrypt(pair[1], pair[2], PLAIN)
				eq(value, nil)
				eq(reason, REFUSED)
			end
			eq(contexts, 0)
		end)
	end)
	helpers.it("refuses a wrong key or damaged ciphertext without partial text", function()
		isolated(function()
			local cipher = binding_of(CIPHER)
			for _, case in ipairs({ { "0" .. KEY:sub(2), CIPHERTEXT }, { KEY, CIPHERTEXT:sub(1, 64) } }) do
				local value, reason = cipher.decrypt(case[1], IV, case[2])
				eq(value, nil)
				eq(reason, REFUSED)
			end
		end)
	end)
end)

helpers.describe("OpenSSL AES-256-CBC secrets", function()
	helpers.it("releases the context and wipes the key, vector and output on every outcome", function()
		isolated(function()
			for _, case in ipairs({ { key = KEY, value = CIPHERTEXT, freed = 1, wiped = { 16, 32, 80 } },
				{ key = "short", freed = 0, wiped = { 16 } }, { key = KEY, vector = "short", freed = 0, wiped = { 32 } },
				{ key = KEY, failing = "EVP_CipherFinal_ex", status = 0, freed = 1, wiped = { 16, 32, 80 } },
				{ key = KEY, failing = "EVP_CIPHER_CTX_new", freed = 0, wiped = { 16, 32 } } }) do
				local freed, wiped = 0, {}
				local overrides = {
					EVP_CIPHER_CTX_free = function(context) freed = freed + 1; Native.library.EVP_CIPHER_CTX_free(context) end,
					OPENSSL_cleanse = function(buffer, length)
						wiped[#wiped + 1] = length
						eq(ffi.sizeof(buffer), length, "the whole allocation is wiped")
						Native.library.OPENSSL_cleanse(buffer, length)
						for index = 0, length - 1 do assert(buffer[index] == 0, "the buffer is wiped whole") end
					end,
				}
				if case.failing then overrides[case.failing] = function() return case.status end end
				local value = binding_of(CIPHER, overrides).encrypt(case.key, case.vector or IV, PLAIN)
				eq(value, case.value)
				eq(freed, case.freed)
				table.sort(wiped)
				eq(wiped, case.wiped)
			end
		end)
	end)
	helpers.it("answers nothing when a secret could not be released, and still releases the others", function()
		isolated(function()
			for _, failing in ipairs({ "EVP_CIPHER_CTX_free", 32, 16, 80 }) do
				local calls = 0
				local function count(name, length)
					calls = calls + 1
					if failing == name or failing == length then error("PRIVATE release failure") end
				end
				local value, reason = binding_of(CIPHER, {
					EVP_CIPHER_CTX_free = function(context) Native.library.EVP_CIPHER_CTX_free(context); count("EVP_CIPHER_CTX_free") end,
					OPENSSL_cleanse = function(_, length) count("OPENSSL_cleanse", length) end,
				}).encrypt(KEY, IV, PLAIN)
				eq(value, nil, tostring(failing))
				eq(reason, REFUSED)
				eq(calls, 4)
			end
		end)
	end)
end)

helpers.describe("OpenSSL AES-256-CBC native answers", function()
	helpers.it("refuses lengths the native calls could not have written", function()
		isolated(function()
			for _, case in ipairs({ { "EVP_CipherUpdate", -1 }, { "EVP_CipherUpdate", 17 }, { "EVP_CipherFinal_ex", -1 }, { "EVP_CipherFinal_ex", 17 },
				{ "EVP_CipherUpdate", 17, "EVP_CipherFinal_ex", 0 }, { "EVP_CipherUpdate", 16, "EVP_CipherFinal_ex", 16, true }, { "EVP_CipherUpdate", 0, "EVP_CipherFinal_ex", 0, true } }) do
				local overrides = {}
				for index = 1, 3, 2 do
					if case[index] and type(case[index]) == "string" then
						overrides[case[index]] = function(_, _, length) length[0] = case[index + 1]; return 1 end
					end
				end
				local value = binding_of(CIPHER, overrides).encrypt(KEY, IV, ("x"):rep(16))
				eq(value ~= nil, case[5] == true, helpers.inspect(case))
				if value then eq(#value, case[2] + case[4]) end
			end
			local silent = binding_of(CIPHER, { EVP_CipherFinal_ex = function() return 1 end })
			eq(#silent.encrypt(KEY, IV, ("x"):rep(16)), 16, "a final call that reports no length adds no byte")
		end)
	end)
	helpers.it("admits nothing without every native function it calls", function()
		isolated(function()
			local function unavailable(cipher, label)
				eq(cipher.available, false, label)
				for _, operation in ipairs({ cipher.encrypt, cipher.decrypt }) do
					local value, reason = operation(KEY, IV, CIPHERTEXT)
					eq(value, nil, label)
					eq(reason, "native AES-256-CBC unavailable", label)
				end
				for _, operation in ipairs({ cipher.encode_base64, cipher.decode_base64 }) do
					local value, reason = operation("Zm9v")
					eq(value, nil, label)
					eq(reason, "native Base64 unavailable", label)
				end
			end
			unavailable(helpers.load_module_with_dependency(CIPHER, LIBRARY, {}), "no library")
			unavailable(binding_of(CIPHER, nil, function() error("declaration") end), "no declaration")
			unavailable(binding_of(CIPHER, { EVP_aes_256_cbc = function() return nil end }), "no cipher")
			for _, symbol in ipairs({ "EVP_CIPHER_CTX_new", "EVP_CIPHER_CTX_free", "EVP_CipherInit_ex", "EVP_CipherUpdate",
				"EVP_CipherFinal_ex", "EVP_EncodeBlock", "EVP_DecodeBlock", "OPENSSL_cleanse", "EVP_aes_256_cbc" }) do
				unavailable(binding_of(CIPHER, { [symbol] = false }), symbol)
			end
		end)
	end)
end)


-- =====================================
-- =====================================
-- ======= 5/ Base64 ===================
-- =====================================
-- =====================================

helpers.describe("OpenSSL Base64 binding", function()
	helpers.it("matches RFC 4648 in both directions and every byte value", function()
		isolated(function()
			local cipher = binding_of(CIPHER)
			for plain, encoded in pairs({ [""] = "", f = "Zg==", fo = "Zm8=", foo = "Zm9v", foob = "Zm9vYg==", fooba = "Zm9vYmE=",
				foobar = "Zm9vYmFy", ["\251\255\191"] = "+/+/" }) do
				eq({ cipher.encode_base64(plain) }, { encoded })
				eq({ cipher.decode_base64(encoded) }, { plain })
			end
		end)
	end)
	helpers.it("refuses text that is not the one canonical form", function()
		isolated(function()
			local cipher = binding_of(CIPHER)
			for _, value in ipairs({ "Zg=", "Zg", "Zm9vZ", 7, false }) do
				local decoded, reason = cipher.decode_base64(value)
				eq(decoded, nil, tostring(value))
				eq(reason, type(value) == "string" and "invalid Base64 input" or "invalid Base64 input length")
			end
			for _, value in ipairs({ "Zh==", "Zm9=", "Zg==\n\n\n\n", "    ", "Zm9v    ", "====", "=AAA", "Zg==Zg==", "-_-_", "\0\0\0\0" }) do
				local decoded, reason = cipher.decode_base64(value)
				eq(decoded, nil, value)
				eq(reason, "native Base64 operation refused", value)
			end
			local encoded, reason = cipher.encode_base64(7)
			eq(encoded, nil)
			eq(reason, "invalid Base64 input length")
		end)
	end)
	helpers.it("wipes the output and its canonical copy, and answers nothing when it cannot", function()
		isolated(function()
			for _, case in ipairs({ { "encode_base64", "fo", { 5 } }, { "decode_base64", "Zm8=", { 4, 5 } }, { "decode_base64", "!!!!", { 4 } } }) do
				for failing = 0, #case[3] do
					local wiped = {}
					local value = binding_of(CIPHER, { OPENSSL_cleanse = function(buffer, length)
						wiped[#wiped + 1] = length
						eq(ffi.sizeof(buffer), length, "the whole allocation is wiped")
						if #wiped == failing then error("PRIVATE release failure") end
					end })[case[1]](case[2])
					eq(value ~= nil, failing == 0 and case[2] ~= "!!!!")
					eq(wiped, case[3])
				end
			end
		end)
	end)
end)
