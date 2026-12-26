--- _shared/tests/lua/metrics/transfer/text_envelope_contract.lua

--- ==============================================================================
--- MODULE: Typed Text Envelope Contract
--- DESCRIPTION:
--- A database written by one driver is read by another: the command that derives
--- the key, the shape of an envelope and what is refused before it reaches a
--- shell are pinned here.
--- ==============================================================================

local M = {}

local Crypto = require("metrics.engine.privacy.text_crypto")

local ARGUMENTS = " enc -aes-256-cbc -pbkdf2 -iter 600000 -md sha256 -S 6572676f7074692d6d65747269637331 -pass "

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("metrics.engine.privacy.text_crypto: the key and the envelope", function()
		helpers.it("derives the key with the one command every driver runs", function()
			helpers.assert_eq(Crypto.derive_key_command("stdin"), "openssl" .. ARGUMENTS .. "stdin -P")
			helpers.assert_eq(Crypto.derive_key_command("file:/etc/machine-id", "/opt/run/openssl"),
				"/opt/run/openssl" .. ARGUMENTS .. "file:/etc/machine-id -P")
		end)

		helpers.it("refuses a source or a program it must not put in a command", function()
			local function refused(why, ...)
				local command, reason = Crypto.derive_key_command(...)
				helpers.assert_nil(command, why)
				helpers.assert_eq(reason, why)
			end
			for _, source in ipairs({ "", 4, false }) do
				refused("pass_spec must be a non-empty openssl -pass source", source)
			end
			refused("pass_spec must be a non-empty openssl -pass source")
			for _, program in ipairs({ "", "open\0ssl", 4, false }) do
				refused("program must be a non-empty shell word", "stdin", program)
			end
			refused("refusing -pass pass:<secret>; it exposes the key material in the process table", "pass:hunter2")
			helpers.assert_true(Crypto.derive_key_command("env:pass:x") ~= nil, "only a source naming the secret itself")
		end)

		helpers.it("reads an envelope back, and nothing that is not a whole one", function()
			local iv = string.rep("a1", 16)
			helpers.assert_eq({ Crypto.unwrap(Crypto.wrap(iv, "pay:load")) }, { iv, "pay:load" })
			local head = Crypto.MARKER .. ":"
			for _, value in ipairs({ head .. iv, head .. ":payload", head .. iv:sub(2) .. ":p",
				head .. "z" .. iv:sub(2) .. ":p", "plain", false }) do
				helpers.assert_nil(Crypto.unwrap(value), tostring(value))
			end
		end)

		helpers.it("takes an initialization vector from a digest long enough", function()
			local digest = string.rep("0f", 16)
			helpers.assert_eq(Crypto.iv_for("d", 7, function(text)
				helpers.assert_eq(text, "d:7")
				return digest
			end), digest)
			helpers.assert_eq(Crypto.iv_for("d", 7, function() return digest .. "ffff" end), digest)
			helpers.assert_nil(Crypto.iv_for("d", 7, function() return digest:sub(2) end))
			helpers.assert_nil(Crypto.iv_for("d", 7, function() return nil end))
			helpers.assert_nil(Crypto.iv_for("d", 7, "digest"))
		end)

		helpers.it("takes a derived key only whole", function()
			local key = string.rep("AB", 32)
			helpers.assert_eq(Crypto.parse_derived_key("salt=00\nkey=" .. key .. "\niv =11\n"), key)
			for _, output in ipairs({ "key=" .. key:sub(2), "iv=11", 4 }) do
				helpers.assert_nil(Crypto.parse_derived_key(output), tostring(output))
			end
		end)
	end)
end

return M
