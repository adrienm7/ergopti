--- tests/unit/core/network/engine/test_openssl_cipher_direction.lua

--- ==============================================================================
--- MODULE: Native OpenSSL Cipher Direction
--- DESCRIPTION:
--- The cipher is told its direction with the two numbers its documentation names,
--- 1 to encrypt and 0 to decrypt: what other numbers do is OpenSSL's affair.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local ffi = require("ffi")
local Native = require("core.network.engine.openssl_library")

local CIPHER, LIBRARY = "core.network.engine.openssl_cipher", "core.network.engine.openssl_library"
local KEY, IV = string.rep("0b", 32), string.rep("0c", 16)

helpers.describe("OpenSSL cipher direction", function()
	helpers.it("is 1 to encrypt and 0 to decrypt", function()
		local restore = helpers.keep_loaded({ CIPHER, LIBRARY })
		local ok, failure = pcall(function()
			local directions = {}
			local library = setmetatable({ EVP_CipherInit_ex = function(context, cipher, engine, key, iv, direction)
				directions[#directions + 1] = direction
				return Native.library.EVP_CipherInit_ex(context, cipher, engine, key, iv, direction)
			end }, { __index = Native.library })
			-- C declarations outlive a reloaded module: the second one is the first.
			local declared = setmetatable({ cdef = function(text) pcall(ffi.cdef, text) end }, { __index = ffi })
			local cipher = helpers.load_module_with_dependency(CIPHER, LIBRARY, { ffi = declared, library = library })
			local encrypted = cipher.encrypt(KEY, IV, "text")
			helpers.assert_eq(cipher.decrypt(KEY, IV, encrypted), "text")
			helpers.assert_eq(directions, { 1, 0 })
		end)
		restore()
		if not ok then error(failure, 0) end
	end)
end)
