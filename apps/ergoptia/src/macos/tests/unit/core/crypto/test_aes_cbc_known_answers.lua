--- tests/unit/core/crypto/test_aes_cbc_known_answers.lua

--- ==============================================================================
--- MODULE: AES-256-CBC Known Answers and Refusals
--- DESCRIPTION:
--- Checks the cipher against published vectors only (FIPS 197 appendix C.3,
--- the NIST AESAVS known-answer files, SP 800-38A F.2.5, RFC 4648 section 10)
--- and pins every refusal with its reason. A cipher that only agrees with
--- itself would write rows nothing else can read; a padding check that lets one
--- bad byte through would hand damaged text back as if it were typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Aes = require("core.crypto.aes_cbc")

local function from_hex(hex)
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function to_hex(raw)
	local digits = {}
	for index = 1, #raw do digits[index] = ("%02x"):format(raw:byte(index)) end
	return table.concat(digits)
end

local ZERO_KEY, ZERO_BLOCK = ("0"):rep(64), ("0"):rep(32)

-- With a zero IV the first CBC block is the plain block cipher of the plaintext.
local BLOCKS = {
	{ "FIPS 197 C.3", "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",
		"00112233445566778899aabbccddeeff", "8ea2b7ca516745bfeafc49904b496089" },
	{ "zero key and block", ZERO_KEY, ZERO_BLOCK, "dc95c078a2408989ad48a21492842087" },
	{ "VarTxt", ZERO_KEY, "80000000000000000000000000000000", "ddc6bf790c15760d8d9aeb6f9a75fd4e" },
	{ "VarKey", "8000000000000000000000000000000000000000000000000000000000000000", ZERO_BLOCK,
		"e35a6dcb19b201a01ebcfa8aa22b5759" },
	{ "GFSbox", ZERO_KEY, "014730f80ac625fe84f026c60bfd547d", "5c9d844ed46f9885085e5d6a4f94c7d7" },
	{ "KeySbox", "c47b0294dbbbee0fec4757f22ffeee3587ca4730c3d33b691df38bab076bc558", ZERO_BLOCK,
		"46f2fb342d6f0ab477476fc501242c5f" },
}

-- SP 800-38A F.2.5, first block.
local KEY = "603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4"
local IV = "000102030405060708090a0b0c0d0e0f"
local FIRST_PLAIN = "6bc1bee22e409f96e93d7e117393172a"
local FIRST_CIPHER = "f58c4c04d6e5f1ba779eabfb5f7bfbd6"

--- Decrypts the published block under the IV that makes its plaintext `wanted`
--- (CBC xors the IV into the first plaintext block).
--- @param wanted string Exactly one block of plaintext, as raw bytes.
local function decrypt_as(wanted)
	local iv, first, chosen = from_hex(IV), from_hex(FIRST_PLAIN), {}
	for index = 1, 16 do
		chosen[index] = string.format("%02x", iv:byte(index) ~ first:byte(index) ~ wanted:byte(index))
	end
	return Aes.decrypt(KEY, table.concat(chosen), Aes.encode_base64(from_hex(FIRST_CIPHER)))
end

helpers.describe("aes_cbc: published block vectors", function()
	for _, case in ipairs(BLOCKS) do
		helpers.it("encrypts " .. case[1], function()
			local payload = Aes.encrypt(case[2], ZERO_BLOCK, from_hex(case[3]))
			local raw = Aes.decode_base64(payload)
			helpers.assert_eq(#raw, 32)
			helpers.assert_eq(to_hex(raw:sub(1, 16)), case[4])
			helpers.assert_eq(to_hex(Aes.decrypt(case[2], ZERO_BLOCK, payload)), case[3])
		end)
	end

	helpers.it("accepts upper case hex for the same key and IV", function()
		local plain = from_hex(FIRST_PLAIN)
		helpers.assert_eq(Aes.encrypt(KEY:upper(), IV:upper(), plain), Aes.encrypt(KEY, IV, plain))
	end)

	helpers.it("pads a whole block with a second full block", function()
		for _, case in ipairs({ { 0, 16 }, { 15, 16 }, { 16, 32 }, { 17, 32 }, { 32, 48 } }) do
			local plain = ("a"):rep(case[1])
			local payload = Aes.encrypt(KEY, IV, plain)
			helpers.assert_eq(#Aes.decode_base64(payload), case[2], "length " .. case[1])
			helpers.assert_eq(Aes.decrypt(KEY, IV, payload), plain)
		end
	end)
end)

helpers.describe("aes_cbc: padding", function()
	local text = "0123456789abcde"
	local accepted = {
		{ text .. "\1", text },
		{ text:sub(1, 14) .. "\2\2", text:sub(1, 14) },
		{ "x" .. ("\15"):rep(15), "x" },
		{ ("\16"):rep(16), "" },
	}
	for index, case in ipairs(accepted) do
		helpers.it("strips a whole padding " .. index, function()
			local plain, reason = decrypt_as(case[1])
			helpers.assert_eq(plain, case[2])
			helpers.assert_nil(reason)
		end)
	end

	local refused = {
		{ "a zero padding byte", text .. "\0" },
		{ "a padding longer than a block", ("\17"):rep(16) },
		{ "a padding of 255", text .. "\255" },
		{ "one wrong byte inside the padding", text:sub(1, 13) .. "\2\3\3" },
		{ "a wrong first byte of a full block", "\15" .. ("\16"):rep(15) },
	}
	for _, case in ipairs(refused) do
		helpers.it("refuses " .. case[1], function()
			local plain, reason = decrypt_as(case[2])
			helpers.assert_nil(plain)
			helpers.assert_eq(reason, "wrong key or damaged payload")
		end)
	end
end)

helpers.describe("aes_cbc: padding over two blocks", function()
	helpers.it("refuses a padding of seventeen even when seventeen bytes agree", function()
		-- The first two blocks of the longer payload decrypt to 32 bytes of 17.
		local payload = Aes.encrypt(KEY, IV, ("\17"):rep(32))
		local two = Aes.encode_base64(Aes.decode_base64(payload):sub(1, 32))
		local plain, reason = Aes.decrypt(KEY, IV, two)
		helpers.assert_nil(plain)
		helpers.assert_eq(reason, "wrong key or damaged payload")
	end)
end)

helpers.describe("aes_cbc: refused arguments", function()
	local good = Aes.encrypt(KEY, IV, "text")
	local keys = { KEY:sub(1, 63), KEY .. "0", "g" .. KEY:sub(2), 12, false }
	local ivs = { IV:sub(1, 31), IV .. "0", "g" .. IV:sub(2), 12, false }

	helpers.it("names the key before the IV", function()
		for _, key in ipairs(keys) do
			for _, operation in ipairs({ Aes.encrypt, Aes.decrypt }) do
				local value, reason = operation(key, IV:sub(1, 31), good)
				helpers.assert_nil(value)
				helpers.assert_eq(reason, "key must be 64 hex characters")
			end
		end
	end)

	helpers.it("names a bad IV", function()
		for _, iv in ipairs(ivs) do
			for _, operation in ipairs({ Aes.encrypt, Aes.decrypt }) do
				local value, reason = operation(KEY, iv, good)
				helpers.assert_nil(value)
				helpers.assert_eq(reason, "iv must be 32 hex characters")
			end
		end
	end)

	helpers.it("refuses a plaintext that is not a string", function()
		for _, plain in ipairs({ 7, false, {} }) do
			local value, reason = Aes.encrypt(KEY, IV, plain)
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "plaintext must be a string")
		end
	end)

	helpers.it("refuses a payload that is not whole base64 blocks", function()
		local payloads = { "", "abc", "!!!!", Aes.encode_base64(("a"):rep(15)), Aes.encode_base64(("a"):rep(17)), 9 }
		for _, payload in ipairs(payloads) do
			local value, reason = Aes.decrypt(KEY, IV, payload)
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "payload is not whole base64 blocks", tostring(payload))
		end
	end)
end)

helpers.describe("aes_cbc: base64 (RFC 4648)", function()
	local vectors = {
		{ "", "" }, { "f", "Zg==" }, { "fo", "Zm8=" }, { "foo", "Zm9v" }, { "foob", "Zm9vYg==" },
		{ "fooba", "Zm9vYmE=" }, { "foobar", "Zm9vYmFy" }, { "\251\239\255", "++//" }, { "\0\0\0", "AAAA" },
	}
	for _, case in ipairs(vectors) do
		helpers.it("maps " .. case[2], function()
			helpers.assert_eq(Aes.encode_base64(case[1]), case[2])
			helpers.assert_eq(Aes.decode_base64(case[2]), case[1])
		end)
	end

	helpers.it("decodes every byte value back", function()
		local bytes = {}
		for value = 0, 255 do bytes[#bytes + 1] = string.char(value) end
		local raw = table.concat(bytes)
		helpers.assert_eq(Aes.decode_base64(Aes.encode_base64(raw)), raw)
	end)

	for _, text in ipairs({ "Zg=", "Zg", "Z===", "====", "Zg==Zg==", "Z=g=", "Zm9 ", "Zm-_" }) do
		helpers.it("refuses " .. text, function()
			helpers.assert_nil(Aes.decode_base64(text))
		end)
	end

	helpers.it("refuses a number", function()
		helpers.assert_nil(Aes.decode_base64(1234))
	end)
end)

return true
