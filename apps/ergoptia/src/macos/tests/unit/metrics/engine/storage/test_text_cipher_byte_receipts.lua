--- tests/unit/metrics/engine/storage/test_text_cipher_byte_receipts.lua

--- ==============================================================================
--- MODULE: At-Rest Cipher Byte and Receipt Regression Tests (macOS)
--- DESCRIPTION:
--- The macOS at-rest cipher derives its key with openssl and seals each value
--- in this process. It used to run openssl per value, through hs.execute, and:
--- 1. placed typed text in a heredoc, so a NUL truncated the command and openssl
---    encrypted only the prefix while a valid envelope was stored
---    (cipher-nul-transport-2026-10-21);
--- 2. ignored the exit status, so the partial stdout of a failed openssl (a bad
---    decrypt prints the blocks before the padding check) became the value
---    (cipher-exit-receipt-2026-10-21);
--- 3. trusted only the last pipeline stage, so a producer that delivered part of
---    the payload and failed still yielded a stored envelope
---    (cipher-pipeline-receipt-2026-10-21);
--- 4. carried the typed text and the hardware UUID as a printf operand of the
---    `sh -c` command, which every local account can read in the process table
---    (cipher-plaintext-argv-2026-10-22);
--- 5. carried the derived key, and the metrics vault's folder key, as openssl's
---    -K argument, readable the same way (cipher-key-argv-2026-12-22).
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.keystats.cipher_shell_double")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local OpenVault = require("tests.lua.metrics.open_vault")

local MODULES = { "core.crypto.crypto", "core.process.adapters.shell_runner", "metrics.engine.privacy.text_cipher", "core.logger.engine.logger" }

--- Runs a callback against a real cipher over the native shell double.
--- @param faults table|nil Faults forwarded to the double.
--- @param callback function Receives (cipher, seen, logs, native).
local function with_cipher(faults, callback)
	helpers.with_fresh_modules(MODULES, function()
		local execute, seen, native = Double.new(faults)
		helpers.load_with_stubs("core.process.adapters.shell_runner", { execute = execute, hash = Double.native_hash() })
		local logs = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, template, ...) logs[#logs + 1] = string.format(template, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = nil
		package.loaded["core.crypto.crypto"] = nil
		require("core.process.adapters.shell_runner")._set_private_stdin_native(native)
		local cipher = require("metrics.engine.privacy.text_cipher")
		cipher._set_machine_id_command("/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice")
		OpenVault.attach(cipher)
		local ok, err = pcall(callback, cipher, seen, logs, native)
		require("core.process.adapters.shell_runner")._set_private_stdin_native(nil)
		if not ok then error(err, 0) end
	end)
end

--- A value a former version sealed under the key derived from this Mac.
--- @param plaintext string
--- @return string envelope
local function former_envelope(plaintext)
	local iv = ("ab"):rep(16)
	return TextCrypto.wrap(iv, (assert(require("core.crypto.aes_cbc").encrypt(Double.KEY, iv, plaintext))))
end


helpers.describe("metrics.engine.privacy.text_cipher_core: arbitrary bytes survive the shell (cipher-nul-transport-2026-10-21)", function()
	local all_bytes = {}
	for byte = 0, 255 do all_bytes[#all_bytes + 1] = string.char(byte) end
	local cases = {
		{ "embedded NUL", "a\0b" },
		{ "leading and trailing NUL", "\0abc\0" },
		{ "repeated NUL", "\0\0\0" },
		{ "NUL before digits", "\0" .. "777" },
		{ "literal escapes", "\\0 \\\\ \\c \\n %s %b %%" },
		{ "option-looking text", "-n -e --" },
		{ "quotes and expansions", "it's \"$HOME\" `id` $(id)" },
		{ "trailing newlines", "line\n\n" },
		{ "every byte value", table.concat(all_bytes) },
	}
	for _, case in ipairs(cases) do
		helpers.it("round-trips " .. case[1] .. " byte for byte", function()
			with_cipher(nil, function(cipher, seen)
				local envelope = cipher.encrypt("mac", 7, case[2])
				helpers.assert_true(VaultCodec.is_envelope(envelope), "encryption must produce an envelope")
				helpers.assert_eq(cipher.decrypt(envelope), case[2],
					"the stored envelope must decrypt to the exact typed bytes")
				for _, command in ipairs(seen) do
					helpers.assert_true(command:find("\0", 1, true) == nil,
						"a command with NUL cannot cross the char * boundary")
				end
			end)
		end)
	end
end)


helpers.describe("metrics.engine.privacy.text_cipher_core: openssl success requires its exit status (cipher-exit-receipt-2026-10-21)", function()
	helpers.it("returns no part of a value whose payload is damaged", function()
		local envelope = former_envelope(("secret words "):rep(4))
		local head, payload = envelope:match("^(.*:)(.*)$")
		local Aes = require("core.crypto.aes_cbc")
		local cut = head .. Aes.encode_base64(Aes.decode_base64(payload):sub(1, 32))
		with_cipher(nil, function(cipher, _, logs)
			helpers.assert_eq(cipher.decrypt(cut), "",
				"the blocks before a failed padding check must not become the stored value")
			helpers.assert_true(#logs > 0, "the refused decryption must be logged")
		end)
	end)

	helpers.it("treats a failed key derivation as unavailable even when it printed a key", function()
		with_cipher({ derive = { "key=" .. Double.KEY .. "\n", 1 } }, function(cipher)
			helpers.assert_eq(cipher.legacy_available(), false,
				"a key from a failed derivation is not a key")
		end)
	end)
end)


helpers.describe("metrics.engine.privacy.text_cipher_core: the derivation's input is supervised (cipher-pipeline-receipt-2026-10-21)", function()
	helpers.it("reads nothing when the hardware UUID was only partly delivered", function()
		with_cipher({ producer = 1 }, function(cipher, _, _, native)
			helpers.assert_eq(cipher.decrypt(former_envelope("typed")), "",
				"a key derived from a prefix of the UUID opens nothing")
			helpers.assert_eq(#native.leftover_files(), 0, "a refused call must remove its output file")
		end)
	end)
end)


helpers.describe("metrics.engine.privacy.text_cipher_core: secrets never reach a command line (cipher-plaintext-argv-2026-10-22)", function()
	local SECRET = "my bank PIN is 4711"
	helpers.it("keeps the typed text and the hardware UUID out of every shell command", function()
		with_cipher(nil, function(cipher, seen, _, native)
			helpers.assert_eq(cipher.decrypt(former_envelope(SECRET)), SECRET)
			local envelope = cipher.encrypt("mac", 7, SECRET)
			helpers.assert_true(VaultCodec.is_envelope(envelope), "encryption must produce an envelope")
			helpers.assert_eq(cipher.decrypt(envelope), SECRET, "the envelope must still round-trip")
			helpers.assert_true(#seen >= 1, "the derivation must run")
			for _, command in ipairs(seen) do
				helpers.assert_nil(command:find(Double.KEY, 1, true),
					"a key in an argument is readable by every local account")
				helpers.assert_true(command:find(SECRET, 1, true) == nil,
					"typed text in an sh -c argument is readable by every local account")
				helpers.assert_true(command:find("0123456789ABCDEF", 1, true) == nil,
					"the hardware UUID is the key material and must not be an argument")
			end
			helpers.assert_eq(#native.leftover_files(), 0, "every private output file must be removed")
		end)
	end)

	helpers.it("starts no process to seal or open a value (cipher-key-argv-2026-12-22)", function()
		with_cipher(nil, function(cipher, seen)
			helpers.assert_true(cipher.legacy_available(), "the key is derived first")
			local before = #seen
			for id = 1, 5 do cipher.decrypt(cipher.encrypt("mac", id, SECRET)) end
			helpers.assert_eq(#seen, before)
		end)
	end)
end)


helpers.describe("metrics.engine.privacy.text_cipher_core refuses private cleanup debt (cipher-private-output-cleanup)", function()
	helpers.it("does not publish a derived key whose private output file remains", function()
		with_cipher({ cleanup_refused = true }, function(cipher, _, logs, native)
			helpers.assert_eq(cipher.legacy_available(), false,
				"a native process exit cannot publish a key before private output cleanup")
			helpers.assert_eq(#native.leftover_files(), 1)
			helpers.assert_true(#logs > 0)
		end)
	end)

	helpers.it("keeps the leftover and reads no former value while it remains", function()
		local value = former_envelope("private former value")
		with_cipher({ cleanup_refused = true }, function(cipher, _, logs, native)
			helpers.assert_eq(cipher.decrypt(value), "")
			local allocations = native.allocation_count()
			helpers.assert_eq(cipher.decrypt(value), "")
			helpers.assert_eq(native.allocation_count(), allocations, "a failed derivation is not retried per value")
			helpers.assert_eq(#native.leftover_files(), 1)
			for _, line in ipairs(logs) do helpers.assert_nil(line:find("private former value", 1, true)) end
		end)
	end)
end)
