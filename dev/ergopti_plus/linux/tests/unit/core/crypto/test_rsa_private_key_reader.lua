--- tests/unit/core/crypto/test_rsa_private_key_reader.lua

--- ==============================================================================
--- MODULE: RSA Private Key Reader
--- DESCRIPTION:
--- Covers what core/crypto/engine/rsa_pkcs1.lua accepts and refuses as a private
--- key: the exact size limits, every DER length form, and every structural
--- defect of a PEM block, of a PKCS#8 envelope and of a PKCS#1 key on its own.
--- The shared RS256 corpus holds seven refusals only.
--- ==============================================================================

local helpers = require("tests.helpers")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Keys = require("tests.support.core.rsa_key_writer")
local Rsa = require("core.crypto.engine.rsa_pkcs1")

local TINY_PRIME, FIELDS = Keys.TINY_PRIME, Keys.FIELDS
local der, integers, pem, read, read_elements, unhex =
	Keys.der, Keys.integers, Keys.pem, Keys.read, Keys.read_elements, Keys.unhex

--- Asserts that a key is refused for a reason.
--- @param reason string Without its common start, "the private key ".
--- @param label string What is wrong with the key.
--- @param key table|nil What the reader answered.
--- @param actual string|nil
local function assert_refused(reason, label, key, actual)
	helpers.assert_nil(key, label)
	helpers.assert_eq(actual, "the private key " .. reason, label)
end

-- AlgorithmIdentifier of rsaEncryption: its object identifier, then NULL
local RSA_OID = der(6, unhex("2a864886f70d010101"))
local RSA_ALGORITHM = der(0x30, RSA_OID .. der(5, ""))

--- Reads a PKCS#8 key written from the elements after its opening tag.
--- @param ... string DER elements.
--- @return table|nil key
--- @return string|nil reason
local function read_pkcs8(...)
	return Rsa.read_private_key(pem("PRIVATE KEY", der(0x30, table.concat({ ... }))))
end

--- The PKCS#1 key as the OCTET STRING of a PKCS#8 one.
local function wrapped() return der(4, der(0x30, table.concat(integers(TINY_PRIME)))) end





-- ==============================
-- ==============================
-- ======= 1/ PKCS#1 Keys =======
-- ==============================
-- ==============================

helpers.describe("the RSA key reader", function()
	helpers.it("takes a modulus of 2048 to 4096 bits, limits included", function()
		-- n = 3 q for q = 2^k + 1, so n = 2^(k+1) + 2^k + 3, of k + 2 bits
		for _, case in ipairs({
			{ bits = 2047, n = "60" .. string.rep("00", 254) .. "03", q = "20" .. string.rep("00", 254) .. "01" },
			{ bits = 2048, n = "00c0" .. string.rep("00", 254) .. "03", q = "40" .. string.rep("00", 254) .. "01", taken = true },
			{ bits = 4096, n = "00c0" .. string.rep("00", 510) .. "03", q = "40" .. string.rep("00", 510) .. "01", taken = true },
			{ bits = 4097, n = "0180" .. string.rep("00", 510) .. "03", q = "0080" .. string.rep("00", 510) .. "01" },
		}) do
			local key, reason = read({ n = case.n, e = "03", p = "03", q = case.q, dp = "01", dq = "01", qinv = "01" })
			if case.taken then
				helpers.assert_type(key, "table", case.bits .. " bits")
				helpers.assert_nil(reason)
			else
				assert_refused("modulus is not between 2048 and 4096 bits", case.bits .. " bits", key, reason)
			end
		end
	end)

	helpers.it("refuses an even or null prime and an even modulus", function()
		local even_n = TINY_PRIME.n:sub(1, -2) .. "e"
		for _, change in ipairs({ { p = "00" }, { q = "00" }, { p = "" }, { p = "02" }, { q = "02" }, { n = even_n } }) do
			assert_refused("primes are invalid", helpers.inspect(change), read(TINY_PRIME, change))
		end
		assert_refused("primes do not multiply to its modulus", "p = 5", read(TINY_PRIME, { p = "05" }))
	end)

	helpers.it("refuses a negative field, whichever it is", function()
		for _, name in ipairs(FIELDS) do
			for _, value in ipairs({ "80", "ff" }) do
				assert_refused("holds a negative integer", name, read(TINY_PRIME, { [name] = value }))
			end
			local _, reason = read(TINY_PRIME, { [name] = "7f" })
			helpers.assert_true(reason ~= "the private key holds a negative integer", name)
		end
	end)
end)

helpers.describe("the structure of a PKCS#1 key", function()
	helpers.it("wants exactly nine integers, the first one zero", function()
		local elements = integers(TINY_PRIME)
		table.remove(elements)
		assert_refused("is no two-prime RSA key", "eight fields", read_elements(elements))
		elements = integers(TINY_PRIME)
		elements[10] = der(2, "\1")
		assert_refused("is no two-prime RSA key", "ten fields", read_elements(elements))
		elements[10] = "\2"
		assert_refused("is no two-prime RSA key", "a tag alone at the end", read_elements(elements))
		for index = 1, 9 do
			elements = integers(TINY_PRIME)
			elements[index] = der(4, "\0")
			assert_refused("holds a field that is no integer", "field " .. index, read_elements(elements))
		end
		for _, version in ipairs({ "\1", "", "\0\0" }) do
			elements = integers(TINY_PRIME)
			elements[1] = der(2, version)
			assert_refused("has an unknown version", "version", read_elements(elements))
		end
	end)

	helpers.it("wants one whole DER sequence and nothing after it", function()
		local content = table.concat(integers(TINY_PRIME))
		local whole = der(0x30, content)
		for _, label in ipairs({ "RSA PRIVATE KEY", "PRIVATE KEY" }) do
			for name, bytes in pairs({
				["an empty body"] = "",
				["a tag alone"] = "\48",
				["another tag"] = der(0x31, content),
				["a byte after it"] = whole .. "\0",
				["a byte missing"] = whole:sub(1, -2),
				["a length cut short"] = "\48\130\1",
				["an indefinite length"] = der(0x30, content, "\128"),
				["a length on four bytes"] = der(0x30, content, "\132\0\0" .. string.char(math.floor(#content / 256), #content % 256)),
			}) do
				assert_refused("is no DER sequence", name, Rsa.read_private_key(pem(label, bytes)))
			end
		end
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Envelopes =======
-- ============================
-- ============================

helpers.describe("the envelopes of an RSA key", function()
	helpers.it("takes the attributes of a PKCS#8 key, in every length form", function()
		for _, size in ipairs({ 0, 1, 127, 128, 255, 256, 65535, 65536 }) do
			local key, reason = read_pkcs8(der(2, "\0"), RSA_ALGORITHM, wrapped(), der(0xA0, string.rep("\7", size)))
			helpers.assert_nil(reason, size .. " bytes")
			helpers.assert_type(key, "table", size .. " bytes")
		end
		-- A length on more bytes than it needs
		local key = read_pkcs8(der(2, "\0"), RSA_ALGORITHM, wrapped(), der(0xA0, "\7", "\131\0\0\1"))
		helpers.assert_type(key, "table")
	end)

	helpers.it("takes an rsaEncryption algorithm that leaves its NULL parameters out", function()
		-- openssl signs with such a key too
		local key, reason = read_pkcs8(der(2, "\0"), der(0x30, RSA_OID), wrapped())
		helpers.assert_nil(reason)
		helpers.assert_type(key, "table")
	end)

	helpers.it("refuses a PKCS#8 key that is not three known elements", function()
		local version = der(2, "\0")
		assert_refused("is no PKCS#8 key", "two elements", read_pkcs8(version, RSA_ALGORITHM))
		assert_refused("is no PKCS#8 key", "a broken element", read_pkcs8(version, RSA_ALGORITHM, wrapped(), "\4\5\0"))
		assert_refused("is no PKCS#8 key", "another version", read_pkcs8(der(2, "\1"), RSA_ALGORITHM, wrapped()))
		assert_refused("is no PKCS#8 key", "a version that is no integer", read_pkcs8(der(4, "\0"), RSA_ALGORITHM, wrapped()))
		assert_refused("is no PKCS#8 key", "a key that is no octet string",
			read_pkcs8(version, RSA_ALGORITHM, der(3, wrapped():sub(5))))
	end)

	helpers.it("refuses attributes cut short or of an unknown length form", function()
		for name, attributes in pairs({
			["one byte missing"] = "\160\2\7",
			["a length byte missing"] = "\160\130\1",
			["an indefinite length before 128 bytes"] = der(0xA0, string.rep("\7", 128), "\128"),
			["an indefinite length before nothing"] = der(0xA0, "", "\128"),
		}) do
			assert_refused("is no PKCS#8 key", name, read_pkcs8(der(2, "\0"), RSA_ALGORITHM, wrapped(), attributes))
		end
	end)

	helpers.it("refuses an algorithm that is not rsaEncryption", function()
		for name, algorithm in pairs({
			["no sequence"] = der(0x31, RSA_OID),
			["an empty sequence"] = der(0x30, ""),
			["a broken sequence"] = der(0x30, "\6"),
			["an identifier of another type"] = der(0x30, der(4, unhex("2a864886f70d010101"))),
			["another identifier"] = der(0x30, der(6, unhex("2a864886f70d01010a"))),
		}) do
			assert_refused("is no RSA key", name, read_pkcs8(der(2, "\0"), algorithm, wrapped()))
		end
	end)

	helpers.it("takes a PEM block with spaces around it and Windows line ends", function()
		local text = Base64.encode(der(0x30, table.concat(integers(TINY_PRIME))))
		local key, reason = Rsa.read_private_key(" \r\n-----BEGIN RSA PRIVATE KEY-----\r\n" .. text:sub(1, 64) .. "\r\n\t"
			.. text:sub(65) .. "\r\n-----END RSA PRIVATE KEY-----\r\n ")
		helpers.assert_nil(reason)
		helpers.assert_type(key, "table")
	end)

	helpers.it("refuses what is not one PEM block of an RSA key", function()
		assert_refused("is empty", "nil", Rsa.read_private_key(nil))
		assert_refused("is empty", "an empty text", Rsa.read_private_key(""))
		local block = pem("RSA PRIVATE KEY", der(0x30, table.concat(integers(TINY_PRIME))))
		assert_refused("is no PEM block", "text before it", Rsa.read_private_key("x" .. block))
		assert_refused("is no PEM block", "text after it", Rsa.read_private_key(block .. "x"))
		assert_refused("PEM labels differ", "two labels", Rsa.read_private_key((block:gsub("END RSA PRIVATE", "END PRIVATE"))))
		assert_refused("is a PUBLIC KEY, not an unencrypted RSA key", "a public key",
			Rsa.read_private_key((block:gsub("RSA PRIVATE", "PUBLIC"))))
		assert_refused("is no Base64", "a cut body", Rsa.read_private_key((block:gsub("\n%-", "A\n-", 1))))
	end)
end)
