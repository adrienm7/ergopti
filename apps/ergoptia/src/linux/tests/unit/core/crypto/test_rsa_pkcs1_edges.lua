--- tests/unit/core/crypto/test_rsa_pkcs1_edges.lua

--- ==============================================================================
--- MODULE: RSA Signer Edges
--- DESCRIPTION:
--- Covers what the shared RS256 corpus, made of ordinary keys, never reaches in
--- core/crypto/engine/rsa_pkcs1.lua: primes that fill their limbs, a prime far
--- below the other, one-digit primes whose residues meet every borrow and every
--- zero, a two-limb prime, a modulus one bit past a byte, a product that carries
--- into the last limb, and the pauses of a sliced signature.
---
--- FEATURES & RATIONALE:
--- 1. Expected signatures were computed outside the driver, with Python integers
---    (pow(encoded, d, n)) and checked with openssl; only their SHA-256 is kept.
--- 2. Structured primes keep the fixtures short. They protect nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("tests.support.core.rsa_key_writer")
local Rsa = require("core.crypto.engine.rsa_pkcs1")
local Sha256 = require("core.crypto.engine.sha256")

local THIS_FILE = "test_rsa_pkcs1_edges.lua"

-- p = 2^1032 - 4443, q = 2^1032 - 909: 43 full limbs of 24 bits each
local FULL_LIMBS = {
	n = "00ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffeb180000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003da01f",
	e = "010001",
	p = "00" .. string.rep("ff", 127) .. "eea5",
	q = "00" .. string.rep("ff", 127) .. "fc73",
	dp = "008765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789a8765789159",
	dq = "63089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf763089cf603",
	qinv = "00e032ff468e45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd1a391501e227b2586032ff468e45407889ec96180cbfd0b06",
}

-- p = 2^1023 + 1155, q = 2^1032 - 909: as many limbs, but q is 511 times p
local LOW_PRIME = {
	n = "0080" .. string.rep("00", 125) .. "0481397f" .. string.rep("ff", 124)
		.. "effad9",
	e = "010001",
	p = "0080" .. string.rep("00", 125) .. "0483",
	q = FULL_LIMBS.q,
	dp = "6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc3933c6cc39711",
	dq = FULL_LIMBS.dq,
	qinv = "3084f4af7396c81a18c02dd677d9ecd96f099c93f37070ca15fdc623d867cba15a37b4a9b9aa6a995267fec06f90b7dea7d4581af283c14afd33153c3e2e7524cc64e01000cb99b7a737fe068a2bd1475bb81cbb49b1e7fbee18c6d17580162f914c962bc00457d5e6743871e0ee152006ca9224b0d7727aa05051e0397f6f43",
}

-- p = 11, q = 2^2047 + 1919
local ELEVEN = {
	n = "058000" .. string.rep("00", 251) .. "005275",
	e = "010001",
	p = "0b",
	q = Keys.TINY_PRIME.q,
	dp = "03",
	dq = Keys.TINY_PRIME.dq,
	qinv = "01",
}

-- p fills its three limbs, and so does the inverse once in Montgomery form:
-- their product carries into the last limb of the accumulator. The inverse is
-- written 2^72 above that value, for the reader to reduce.
local TOP_CARRY = {
	n = "00ffffffff9c147cfaab" .. string.rep("00", 227) .. "04582f085f1a1a64104dc538cecc1bcebff67307",
	e = "010001",
	p = "00ffffffff9c147cfaab",
	q = "01" .. string.rep("00", 236) .. "04582f0860cc33c0b1a915",
	dp = "0cf7f30807e821ccb1",
	dq = "0085097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af685097af6874b7495bc0822d4fefec9",
	qinv = "011f3ea0bbccb89b86b8",
}

-- p = 2^31 - 1, two limbs, q that of the tiny-prime key: 2078 bits
local TWO_LIMBS = {
	n = "3fffffff80" .. string.rep("00", 249) .. "03bf7ffff881",
	e = "010001",
	p = "7fffffff",
	q = Keys.TINY_PRIME.q,
	dp = "5555aaa9",
	dq = Keys.TINY_PRIME.dq,
	qinv = "3d4d28e9",
}

helpers.describe("the RS256 signer under extreme keys", function()
	helpers.it("signs with primes that fill every limb", function()
		local key = assert(Keys.read(FULL_LIMBS))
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
		local key = assert(Keys.read(Keys.TINY_PRIME))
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

	helpers.it("keeps the modulus length for a signature far below the modulus", function()
		-- The signature of "m225" is below 2^2040: two leading zero bytes that
		-- the limbs of the result no longer hold, and that a verifier expects
		local signature = assert(Rsa.sign_sha256(assert(Keys.read(Keys.TINY_PRIME)), "m225"))
		helpers.assert_eq(#signature, 257)
		helpers.assert_eq(signature:sub(1, 2), "\0\0")
		helpers.assert_eq(Sha256.hex(signature), "56e65678ff416244720afe865d4edfce07b3dcd869aa26b4f83ca317ee57a03c")
	end)

	helpers.it("signs whatever the sizes of the primes", function()
		for name, case in pairs({
			["a prime far below the other"] = { LOW_PRIME, "abc", 257, "96d8adf92c7acceb92e5a43d7826fa21d512693bd17616fa9c9838a82e36bad9" },
			["the prime eleven"] = { ELEVEN, "m0", 257, "5ce0dbc01bad4672c1b00dbf8125d92e69113aa0b63bdc70f41d1d4a45ee2f19" },
			["the prime eleven, another message"] = { ELEVEN, "m1", 257, "2f64b9522a3d34b73413a77f036fa63d258f0fe58139cf745271b2f6ec8748da" },
			["a product that carries to the last limb"] = { TOP_CARRY, "m0", 256, "605b69e127530167a320619607833b77e05b17e3adc54438295a6743e417e4e0" },
		}) do
			local signature, reason = Rsa.sign_sha256(assert(Keys.read(case[1])), case[2])
			helpers.assert_nil(reason, name)
			helpers.assert_eq(#signature, case[3], name)
			helpers.assert_eq(Sha256.hex(signature), case[4], name)
		end
	end)

	helpers.it("signs with a prime of two limbs", function()
		local signature, reason = Rsa.sign_sha256(assert(Keys.read(TWO_LIMBS)), "abc")
		helpers.assert_nil(reason)
		helpers.assert_eq(#signature, 260)
		helpers.assert_eq(Sha256.hex(signature), "813c11e6aa849906adf43ae46b0c8297819cc9f1c15e845de9618169652bfc5c")
	end)

	helpers.it("signs with the primes in either order", function()
		-- Swapped, the inverse is that of 3 modulo q: (2 q + 1) / 3
		local key = assert(Keys.read(Keys.TINY_PRIME, { p = Keys.TINY_PRIME.q, q = Keys.TINY_PRIME.p, dp = Keys.TINY_PRIME.dq,
			dq = Keys.TINY_PRIME.dp, qinv = string.rep("55", 254) .. "5a55" }))
		helpers.assert_eq(Sha256.hex((assert(Rsa.sign_sha256(key, "m0")))),
			"b5a8e034cf6c83a8c7c9336252ad204327495485c87a7bec2ba0e286f21b5abf")
	end)
end)

--- Signs while slices are of a given size, then restores the size.
--- @param limit integer Limb products per slice.
--- @return integer pauses
--- @return string signature
local function sign_in_slices(limit, key, message)
	local slice, pauses = Rsa.SLICE_LIMB_PRODUCTS, 0
	Rsa.SLICE_LIMB_PRODUCTS = limit
	local ok, signature = pcall(Rsa.sign_sha256, key, message, function() pauses = pauses + 1 end)
	Rsa.SLICE_LIMB_PRODUCTS = slice
	helpers.assert_true(ok and type(signature) == "string", tostring(signature))
	return pauses, signature
end

helpers.describe("the refusals of the RS256 signer", function()
	helpers.it("refuses to sign when an exponent or the inverse is wrong", function()
		for name, value in pairs({ e = "00", dp = "00", dq = "01", qinv = "00" }) do
			local key = assert(Keys.read(Keys.TINY_PRIME, { [name] = value }))
			-- m1 and m0 need a correction by q, so a null inverse shows
			local signature, reason = Rsa.sign_sha256(key, name == "dp" and "m0" or "m1")
			helpers.assert_nil(signature, name)
			helpers.assert_eq(reason, "the private key values disagree: the signature does not verify", name)
		end
	end)

	helpers.it("reports a wrong argument at the caller's line", function()
		local key = assert(Keys.read(Keys.TINY_PRIME))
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

helpers.describe("the pauses of the RS256 signer", function()
	helpers.it("pauses once per 32 products of a 2048-bit key's primes", function()
		-- Limb products of this key, counted by hand: 43 limbs a prime, 86 the
		-- modulus. The first signature prepares three moduli, 48 products each;
		-- a power takes 15 products for its table, 4 a hexadecimal digit of the
		-- exponent and 1 a non-zero digit: 2577 for dp and dq, 37 for 65537.
		--   first:  (96 + 2577) x 43^2 + (48 + 37) x 86^2 = 5571037
		--   second: 2577 x 43^2 + 37 x 86^2 = 5038525
		-- A slice is 32 x 43^2 = 59168, so 94 whole slices, then 85.
		helpers.assert_eq(Rsa.SLICE_LIMB_PRODUCTS, 59168)
		local key = assert(Keys.read(FULL_LIMBS))
		for round, expected in ipairs({ 94, 85 }) do
			local pauses = 0
			local signature = assert(Rsa.sign_sha256(key, "abc", function() pauses = pauses + 1 end))
			helpers.assert_eq(pauses, expected, "signature " .. round)
			helpers.assert_eq(Sha256.hex(signature), "3eacd702c3d6bc45605e7e07540a075e49142bddbabf939a292057bbd573df97")
		end
	end)

	helpers.it("pauses when the products of a slice reach the limit, not one product before", function()
		-- The 5571037 limb products of a first signature, counted above
		for limit, expected in pairs({ [5571037] = 1, [5571038] = 0 }) do
			local pauses = sign_in_slices(limit, assert(Keys.read(FULL_LIMBS)), "abc")
			helpers.assert_eq(pauses, expected, "slices of " .. limit)
		end
	end)

	helpers.it("starts every slice from nothing", function()
		-- One limb product more than a product of the primes (43^2 = 1849):
		-- those pause every second time, a product of the modulus at once.
		--   first:  96 of the primes (48), 48 of the modulus (48), 2577 of the
		--           primes (1288, one left over), 37 of the modulus (37): 1421
		--   second: 2577 (1288, one left over), 37 (37): 1325
		local key = assert(Keys.read(FULL_LIMBS))
		for round, expected in ipairs({ 1421, 1325 }) do
			helpers.assert_eq((sign_in_slices(43 * 43 + 1, key, "abc")), expected, "signature " .. round)
		end
	end)

	helpers.it("counts every product of a signature, those of a one-limb prime included", function()
		-- 3 x 48 to prepare the moduli, then 15 for a table, 4 a digit and 1
		-- a non-zero digit: 20 for dp = 1, 2511 for dq (512 digits, 448 of them
		-- not zero), 37 for 65537
		helpers.assert_eq((sign_in_slices(1, assert(Keys.read(Keys.TINY_PRIME)), "m0")), 2712)
	end)

	helpers.it("spends no window on a null exponent", function()
		-- The residue of "m6" modulo 3 is 1, so a null dp still signs it. Its
		-- power is the 15 products of the table alone: 5 fewer than with dp = 1,
		-- whose one digit costs 4 squarings and 1 product
		local pauses, signature = sign_in_slices(1, assert(Keys.read(Keys.TINY_PRIME, { dp = "00" })), "m6")
		helpers.assert_eq(Sha256.hex(signature), "b8775232f31f749dfc83448b3b17b327db8ed4e78a17584d5c1d647d739ec579")
		helpers.assert_eq(pauses, 2707)
	end)
end)
