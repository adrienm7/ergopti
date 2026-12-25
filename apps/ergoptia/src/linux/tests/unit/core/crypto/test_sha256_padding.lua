--- tests/unit/core/crypto/test_sha256_padding.lua

--- ==============================================================================
--- MODULE: SHA-256 Padding and Arguments
--- DESCRIPTION:
--- Digests of messages on both sides of the block and padding limits, NIST's
--- million-letter vector (a bit length on three bytes), the raw digest, words
--- next to a byte boundary, and the refusal of anything but a string. The
--- shared corpus holds five messages, none of them at a limit.
---
--- The expected digests are those of sha256sum.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sha256 = require("core.crypto.engine.sha256")

-- Digest of the letter "a" repeated: 55 bytes is the longest message whose
-- padding stays in its block, 64 fills one block
local REPEATED_A = {
	{ 55, "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318" },
	{ 56, "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a" },
	{ 63, "7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34" },
	{ 64, "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb" },
	{ 65, "635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0" },
	{ 119, "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb" },
	{ 120, "2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c" },
	{ 1000000, "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0" },
}

helpers.describe("the SHA-256 digest", function()
	for _, case in ipairs(REPEATED_A) do
		helpers.it("of " .. case[1] .. " letters matches sha256sum", function()
			helpers.assert_eq(Sha256.hex(string.rep("a", case[1])), case[2])
		end)
	end

	helpers.it("is 32 raw bytes, high byte first", function()
		-- FIPS 180-4 "abc": ba7816bf ... f20015ad
		local digest = Sha256.digest("abc")
		helpers.assert_eq(#digest, 32)
		helpers.assert_eq({ digest:byte(1, 4) }, { 0xba, 0x78, 0x16, 0xbf })
		helpers.assert_eq({ digest:byte(29, 32) }, { 0xf2, 0x00, 0x15, 0xad })
	end)

	helpers.it("splits a word next to a multiple of 2^24 into its exact bytes", function()
		-- Decimal texts found by search: their digests hold the words 0xd600000a and 0xd4ffffd6
		helpers.assert_eq(Sha256.hex("23661"), "43612c72d600000af0a11017ce4bceb7f275f183947c89048a16ba79511fb4f2")
		helpers.assert_eq(Sha256.hex("10805"), "b1bbbcb5a5b1c41854cb0202059fa09cd4ffffd6d55b511f5d4d0f979dde3b05")
	end)

	helpers.it("refuses anything but a string, at the caller's line", function()
		for _, value in ipairs({ 12, false, {} }) do
			local refusal = tostring(helpers.assert_throws(function() Sha256.digest(value) end))
			helpers.assert_eq({ refusal:match("([^/]+):%d+: (.*)$") },
				{ "test_sha256_padding.lua", "sha256.digest requires a string" })
		end
	end)
end)
