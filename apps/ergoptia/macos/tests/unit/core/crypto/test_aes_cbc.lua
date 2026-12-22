--- tests/unit/core/crypto/test_aes_cbc.lua

--- ==============================================================================
--- MODULE: AES-256-CBC Tests (macOS)
--- DESCRIPTION:
--- Checks the in-process AES against the published vectors of NIST SP 800-38A
--- and against the openssl program that wrote the rows stored before it, over
--- every length around two blocks and random bytes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Aes = require("core.crypto.aes_cbc")

local function from_hex(hex)
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function to_hex(raw)
	return (raw:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

-- SP 800-38A F.2.5 (CBC-AES256.Encrypt)
local KEY = "603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4"
local IV = "000102030405060708090a0b0c0d0e0f"
local PLAIN = "6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51"
	.. "30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710"
local CIPHER = "f58c4c04d6e5f1ba779eabfb5f7bfbd69cfc4e967edb808d679f777bc6702c7d"
	.. "39f23369a9d9bacfa530e26304231461b2eb05e2c39be9fcda6c19078c6a9d1b"

helpers.describe("core.crypto.aes_cbc", function()
	helpers.it("matches the NIST CBC-AES256 vector", function()
		local payload = Aes.encrypt(KEY, IV, from_hex(PLAIN))
		helpers.assert_eq(to_hex(Aes.decode_base64(payload)):sub(1, #CIPHER), CIPHER)
		helpers.assert_eq(to_hex(Aes.decrypt(KEY, IV, payload)), PLAIN)
	end)

	helpers.it("writes and reads what openssl writes", function()
		local path = os.tmpname()
		for length = 0, 33 do
			local bytes = {}
			for index = 1, length do bytes[index] = string.char((index * 37 + length * 11) % 256) end
			local plain = table.concat(bytes)
			local handle = assert(io.open(path, "wb"))
			handle:write(plain)
			handle:close()
			local pipe = assert(io.popen("openssl enc -aes-256-cbc -base64 -A -K " .. KEY .. " -iv " .. IV .. " -in " .. path))
			local expected = pipe:read("a")
			pipe:close()
			helpers.assert_eq(Aes.encrypt(KEY, IV, plain), expected, "length " .. length)
			helpers.assert_eq(Aes.decrypt(KEY, IV, expected), plain, "length " .. length)
		end
		os.remove(path)
	end)

	helpers.it("refuses a wrong key, a damaged payload and malformed arguments", function()
		local payload = Aes.encrypt(KEY, IV, "typed text")
		helpers.assert_nil((Aes.decrypt(("0"):rep(64), IV, payload)))
		helpers.assert_nil((Aes.decrypt(KEY, IV, payload:sub(1, -5))))
		helpers.assert_nil((Aes.decrypt(KEY, IV, "")))
		helpers.assert_nil((Aes.decrypt(KEY, IV, "not base64!")))
		helpers.assert_nil((Aes.encrypt(KEY:sub(1, 63), IV, "x")))
		helpers.assert_nil((Aes.encrypt(KEY, ("z"):rep(32), "x")))
		helpers.assert_nil((Aes.encrypt(KEY, IV, nil)))
	end)

	helpers.it("computes a new key schedule when the key changes", function()
		local other = ("ab"):rep(32)
		local first, second = Aes.encrypt(KEY, IV, "text"), Aes.encrypt(other, IV, "text")
		helpers.assert_true(first ~= second)
		helpers.assert_eq(Aes.decrypt(KEY, IV, first), "text")
		helpers.assert_eq(Aes.decrypt(other, IV, second), "text")
	end)
end)
