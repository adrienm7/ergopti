--- tests/unit/core/crypto/test_rsa_pkcs1_edges.lua

--- ==============================================================================
--- MODULE: RSA Signer Edges
--- DESCRIPTION:
--- Covers what the shared RS256 corpus, made of ordinary keys, never reaches in
--- core/crypto/engine/rsa_pkcs1.lua: primes that fill their limbs, a one-digit
--- prime whose residues meet every borrow and every zero, a modulus one bit past
--- a byte, the exact size limits, every DER length form, every structural
--- refusal on its own, and the number of pauses of a sliced signature.
---
--- FEATURES & RATIONALE:
--- 1. Expected signatures were computed outside the driver, with Python integers
---    (pow(encoded, d, n)) and checked with openssl; only their SHA-256 is kept.
--- 2. Keys are written as the integers of a PKCS#1 sequence, encoded by a small
---    DER writer here, so one field at a time can be made wrong.
--- 3. Structured primes keep the fixtures short. They protect nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Rsa = require("core.crypto.engine.rsa_pkcs1")
local Sha256 = require("core.crypto.engine.sha256")

local THIS_FILE = "test_rsa_pkcs1_edges.lua"

-- p = 2^1032 - 4443, q = 2^1032 - 909: 43 full limbs of 24 bits each
local FULL_LIMBS = {
	n = "00ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
		.. "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
		.. "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffeb180000000000000000000000000000"
		.. "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
		.. "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
		.. "000000000000000000000000000000003da01f",
	e = "010001",
	p = "00" .. string.rep("ff", 127) .. "eea5",
	q = "00" .. string.rep("ff", 127) .. "fc73",
	dp = "008765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a876578"
		.. "9a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a876578"
		.. "9a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789159",
	dq = "63089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf7"
		.. "63089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf7"
		.. "63089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf603",
	qinv = "00e032ff468e45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd1a391501e227b2586032"
		.. "ff468e45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd1a391501e227b2586032ff468e"
		.. "45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd0b06",
}

-- p = 3, q = 2^2047 + 1919: a modulus of 2049 bits
local TINY_PRIME = {
	n = "0180" .. string.rep("00", 253) .. "167d",
	e = "010001",
	p = "03",
	q = "0080" .. string.rep("00", 253) .. "077f",
	dp = "01",
	dq = "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbf0d",
	qinv = "01",
}

local FIELDS = { "n", "e", "d", "p", "q", "dp", "dq", "qinv" }





-- =============================
-- =============================
-- ======= 1/ Key Writer =======
-- =============================
-- =============================

--- Raw bytes of a hexadecimal string.
--- @param text string
--- @return string
local function unhex(text)
	return (text:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- One DER element, its length in the shortest form unless one is given.
--- @param tag integer
--- @param content string
--- @param length string|nil The raw length bytes, to write another form.
--- @return string
local function der(tag, content, length)
	local size = #content
	if not length then
		if size < 128 then length = string.char(size)
		elseif size < 256 then length = "\129" .. string.char(size)
		elseif size < 65536 then length = "\130" .. string.char(math.floor(size / 256), size % 256)
		else length = "\131" .. string.char(math.floor(size / 65536), math.floor(size / 256) % 256, size % 256) end
	end
	return string.char(tag) .. length .. content
end

--- The nine INTEGER elements of a PKCS#1 key, with some fields replaced.
--- @param key table Hexadecimal fields; d is unused by the signer.
--- @param changes table|nil Field name to other hexadecimal bytes.
--- @return table elements
local function integers(key, changes)
	local elements = { der(2, "\0") }
	for _, name in ipairs(FIELDS) do
		elements[#elements + 1] = der(2, unhex(changes and changes[name] or key[name] or "01"))
	end
	return elements
end

--- A PEM block.
--- @param label string
--- @param bytes string
--- @return string
local function pem(label, bytes)
	return "-----BEGIN " .. label .. "-----\n" .. Base64.encode(bytes) .. "\n-----END " .. label .. "-----\n"
end

--- Reads a PKCS#1 key written from DER elements.
--- @param elements table
--- @return table|nil key
--- @return string|nil reason
local function read_elements(elements)
	return Rsa.read_private_key(pem("RSA PRIVATE KEY", der(0x30, table.concat(elements))))
end

--- Reads a key with some fields replaced.
--- @param key table
--- @param changes table|nil
--- @return table|nil key
--- @return string|nil reason
local function read(key, changes) return read_elements(integers(key, changes)) end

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





-- =============================
-- =============================
-- ======= 2/ Signatures =======
-- =============================
-- =============================

helpers.describe("the RS256 signer under extreme keys", function()
	helpers.it("signs with primes that fill every limb", function()
		local key = assert(read(FULL_LIMBS))
		for message, digest in pairs({
			[""] = "baeb4bbba73de395d73033d120a53a8ec7557c7ac55c22c1362e460b66aebfb7",
			["abc"] = "3eacd702c3d6bc45605e7e07540a075e49142bddbabf939a292057bbd573df97",
			["header.claims"] = "186b7650e510edac1ec3f47a9423fbc81d06fcdfd0d516b48ec413e0a643289a",
		}) do
			local signature, reason = Rsa.sign_sha256(key, message)
			helpers.assert_nil(reason)
			helpers.assert_eq(#signature, 258)
			helpers.assert_eq(Sha256.hex(signature), digest, message)
		end
	end)

	helpers.it("signs with a one-digit prime, whatever the residues, at the modulus length", function()
		-- The two residues are those of the encoded message and of s mod q,
		-- modulo 3: the nine pairs, then a signature that starts with a zero byte
		local key = assert(read(TINY_PRIME))
		for _, case in ipairs({
			{ "m0", 2, 1, "b5a8e034cf6c83a8c7c9336252ad204327495485c87a7bec2ba0e286f21b5abf" },
			{ "m1", 2, 0, "dfb720171faf979610b6e7a4d319efad8036c84de94431902e8c30f63e413860" },
			{ "m2", 1, 2, "3e8cb5174dc16ae495266a00655189f9df4314d3bb5ec38063ed8272d0d4c2a4" },
			{ "m4", 0, 0, "81b356306f0e5d5deb8deaffa72478d71ba3b2abdffb7eb3b537f9f90e5a1f1d" },
			{ "m5", 0, 1, "d6bc034448f85d1c874ba5dd2759b1cfdcf24d31c740ff7e8e8d5f929f254a82" },
			{ "m6", 1, 1, "b8775232f31f749dfc83448b3b17b327db8ed4e78a17584d5c1d647d739ec579" },
			{ "m8", 0, 2, "d9b88fde64375d7efa78c5e1915ac495cc4394d4d701ed0dbc7c6f0a42590539" },
			{ "m12", 2, 2, "52d86c12b42d65755ca8677f62a022e6ebeb5ef874e1b1152b5901270e94daf0" },
			{ "m16", 1, 0, "b47bffb0fb07e9ea87683d2f6f7e587f5f6f09708ca2e371e93c885f93abb552" },
			{ "m24", 0, 0, "544be8ffd5c5e5c5b6271c71aa3a695e1cf32cbdb9022b98a89470aa18246e2d" },
		}) do
			local signature, reason = Rsa.sign_sha256(key, case[1])
			helpers.assert_nil(reason, case[1])
			helpers.assert_eq(#signature, 257, case[1])
			helpers.assert_eq(Sha256.hex(signature), case[4], case[1])
		end
	end)

	helpers.it("signs with the primes in either order", function()
		-- Swapped, the inverse is that of 3 modulo q: (2 q + 1) / 3
		local key = assert(read(TINY_PRIME, { p = TINY_PRIME.q, q = TINY_PRIME.p, dp = TINY_PRIME.dq,
			dq = TINY_PRIME.dp, qinv = string.rep("55", 254) .. "5a55" }))
		helpers.assert_eq(Sha256.hex((assert(Rsa.sign_sha256(key, "m0")))),
			"b5a8e034cf6c83a8c7c9336252ad204327495485c87a7bec2ba0e286f21b5abf")
	end)
end)

helpers.describe("the refusals and the pauses of the RS256 signer", function()
	helpers.it("refuses to sign when an exponent or the inverse is wrong", function()
		for name, value in pairs({ e = "00", dp = "00", dq = "01", qinv = "00" }) do
			local key = assert(read(TINY_PRIME, { [name] = value }))
			-- m1 and m0 need a correction by q, so a null inverse shows
			local signature, reason = Rsa.sign_sha256(key, name == "dp" and "m0" or "m1")
			helpers.assert_nil(signature, name)
			helpers.assert_eq(reason, "the private key values disagree: the signature does not verify", name)
		end
	end)

	helpers.it("pauses once per 32 products of a 2048-bit key's primes", function()
		-- Limb products of this key, counted by hand: 43 limbs a prime, 86 the
		-- modulus. The first signature prepares three moduli, 48 products each;
		-- a power takes 15 products for its table, 4 a hexadecimal digit of the
		-- exponent and 1 a non-zero digit: 2577 for dp and dq, 37 for 65537.
		--   first:  (96 + 2577) x 43^2 + (48 + 37) x 86^2 = 5571037
		--   second: 2577 x 43^2 + 37 x 86^2 = 5038525
		-- A slice is 32 x 43^2 = 59168, so 94 whole slices, then 85.
		local key = assert(read(FULL_LIMBS))
		for round, expected in ipairs({ 94, 85 }) do
			local pauses = 0
			local signature = assert(Rsa.sign_sha256(key, "abc", function() pauses = pauses + 1 end))
			helpers.assert_eq(pauses, expected, "signature " .. round)
			helpers.assert_eq(Sha256.hex(signature), "3eacd702c3d6bc45605e7e07540a075e49142bddbabf939a292057bbd573df97")
		end
	end)

	helpers.it("reports a wrong argument at the caller's line", function()
		local key = assert(read(TINY_PRIME))
		for _, case in ipairs({
			{ "requires a read key", function() Rsa.sign_sha256(nil, "m") end },
			{ "requires a read key", function() Rsa.sign_sha256("key", "m") end },
			{ "requires a read key", function() Rsa.sign_sha256({ n = 1 }, "m") end },
			{ "requires a message", function() Rsa.sign_sha256(key, nil) end },
			{ "pause must be a function", function() Rsa.sign_sha256(key, "m", true) end },
		}) do
			local position, message = tostring(helpers.assert_throws(case[2])):match("([^/]+):%d+: (.*)$")
			helpers.assert_eq({ position, message }, { THIS_FILE, "rsa_pkcs1.sign_sha256 " .. case[1] })
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Key Refusals =======
-- ===============================
-- ===============================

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
-- ======= 4/ Envelopes =======
-- ============================
-- ============================

helpers.describe("the envelopes of an RSA key", function()
	helpers.it("takes the attributes of a PKCS#8 key, in every length form", function()
		for _, size in ipairs({ 0, 1, 127, 128, 255, 256, 65535, 65536 }) do
			local key, reason = read_pkcs8(der(2, "\0"), RSA_ALGORITHM, wrapped(), der(0xA0, string.rep("\7", size)))
			helpers.assert_nil(reason, size .. " bytes")
			helpers.assert_type(key, "table", size .. " bytes")
		end
		-- The same length, written on more bytes than it needs
		local key = read_pkcs8(der(2, "\0"), RSA_ALGORITHM, wrapped(), der(0xA0, "\7", "\131\0\0\1"))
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
