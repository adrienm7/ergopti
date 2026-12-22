--- tests/unit/metrics/engine/privacy/test_text_crypto.lua

--- ==============================================================================
--- MODULE: At-Rest Encryption Regression Test (shared codec + Linux cipher)
--- DESCRIPTION:
--- Regression guard for the blocker where the "Chiffrement" setting was a
--- complete no-op: it ticked a box, persisted `keystats_encrypt = true`, and
--- encrypted nothing, while the privacy documentation told users to enable it.
---
--- WHAT THIS ENCODES:
--- 1. The setting must actually change what is stored. A toggle that flips a
---    boolean nothing consults is the defect being fixed, so the tests assert on
---    the composed commands and on the stored envelope, not on the flag.
--- 2. The key is derived ONCE. `openssl enc -pbkdf2 -iter 600000` costs about
---    half a second per call; a per-row derivation would make the keystats
---    unusable, so the per-value commands must carry NO -pbkdf2 and the
---    derivation must run exactly once however many values are encrypted.
--- 3. Failure must never fall back to plaintext. If encryption is on and cannot
---    run, the batch is dropped — silently storing the text the user asked to
---    protect is worse than losing metrics.
--- 4. The key material must not reach the process table. `-pass pass:<secret>`
---    is refused outright, because every local account can read a command line.
--- ==============================================================================

local helpers = require("tests.helpers")

local TextCrypto = require("metrics.engine.privacy.text_crypto")
local Heredoc    = require("core.process.shell_heredoc")

--- Resolves the shell adapter at CALL time, never once at file scope. Another
--- test file reloads adapters.shell_runner through helpers.load_module, which
--- replaces the cached instance — a reference captured up here would then be a
--- stale table whose test seam the cipher never sees.
local function Shell()
	return require("core.process.adapters.shell_runner")
end

--- A syntactically valid AES-256 key and IV, for the pure command builders.
local KEY = string.rep("ab", 32)
local IV  = string.rep("cd", 16)

local native_receipt = helpers.openssl_stdout_receipt

--- Writes a throwaway machine-id file and returns its path.
local function write_machine_id(contents)
	local dir  = os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"
	local path = (dir:gsub("[/\\]$", "")) .. "/ergopti_machine_id_test"
	local fh = assert(io.open(path, "w"))
	fh:write(contents or "0123456789abcdef0123456789abcdef\n")
	fh:close()
	return path
end

--- Loads the real cipher against an explicit byte-provider port on both ABIs.
local function load_cipher(provider)
	provider = provider or { available = true,
		encrypt = function(_, _, data) return data:reverse() end,
		decrypt = function(_, _, data) return data:reverse() end,
	}
	local codec = require("core.lifecycle.engine.compat.base64")
	provider.encode_base64, provider.decode_base64 = codec.encode, codec.decode
	local previous = package.loaded["core.network.engine.openssl_cipher"]
	package.loaded["core.network.engine.openssl_cipher"] = provider
	local ok, cipher = pcall(helpers.load_module, "metrics.engine.privacy.text_cipher")
	package.loaded["core.network.engine.openssl_cipher"] = previous
	assert(ok, cipher)
	return cipher
end

--- Loads fresh state; only the explicitly supplied EVP and shell ports are fake.
local function fresh_cipher(provider)
	helpers.load_module("core.crypto.crypto")
	local cipher = load_cipher(provider)
	cipher._set_machine_id_path(write_machine_id())
	return cipher
end

--- Installs a shell stub that records commands and answers plausibly.
--- @return table The list of commands the cipher issued.
local function capture_shell()
	local seen = {}
	Shell()._set_runner(function(cmd)
		seen[#seen + 1] = cmd
		if cmd:find("-P", 1, true) then return native_receipt(cmd, "salt=00\nkey=" .. KEY .. "\niv=" .. IV .. "\n") end
		-- The IV comes from adapters/crypto.sha256, which also runs through the
		-- shell. Answer with a digest that varies with the command, so two rows
		-- get two IVs exactly as they would on a real machine.
		if cmd:find("dgst", 1, true) then
			local h = 0
			for i = 1, #cmd do h = (h * 33 + cmd:byte(i)) % 0xFFFFFFF end
			return native_receipt(cmd, "SHA2-256(stdin)= " .. (string.format("%07x", h):rep(10)):sub(1, 64))
		end
		return native_receipt(cmd, "Y2lwaGVydGV4dA==")
	end)
	return seen
end




-- =========================================
-- =========================================
-- ======= 1/ The Envelope =================
-- =========================================
-- =========================================

helpers.describe("text_crypto — the stored envelope", function()
	helpers.it("round-trips through wrap and unwrap", function()
		local envelope = TextCrypto.wrap(IV, "Y2lwaGVydGV4dA==")
		local iv, payload = TextCrypto.unwrap(envelope)
		helpers.assert_eq(iv, IV)
		helpers.assert_eq(payload, "Y2lwaGVydGV4dA==")
	end)

	helpers.it("carries a version marker so a format change can migrate", function()
		helpers.assert_contains(TextCrypto.wrap(IV, "x"), "ergopti-enc-v1",
			"an unversioned blob leaves a future change guessing what it contains")
	end)

	helpers.it("recognises its own envelopes and nothing else", function()
		helpers.assert_true(TextCrypto.is_encrypted(TextCrypto.wrap(IV, "x")))
		helpers.assert_eq(TextCrypto.is_encrypted("hello world"), false)
		helpers.assert_eq(TextCrypto.is_encrypted(""), false)
		helpers.assert_eq(TextCrypto.is_encrypted(nil), false)
	end)

	helpers.it("refuses an envelope whose IV is the wrong length", function()
		local iv = TextCrypto.unwrap("ergopti-enc-v1:abcd:payload")
		helpers.assert_nil(iv, "a truncated IV must not be accepted as valid")
	end)

	helpers.it("leaves a plaintext value alone", function()
		local iv, payload = TextCrypto.unwrap("just some text the user typed")
		helpers.assert_nil(iv)
		helpers.assert_nil(payload)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Per-Row IV ===================
-- =========================================
-- =========================================

helpers.describe("text_crypto — the per-row IV", function()
	--- Deterministic stand-in for the driver's digest.
	local function fake_sha256(s)
		local h = 0
		for i = 1, #s do h = (h * 31 + s:byte(i)) % 0xFFFFFFFF end
		return string.format("%08x", h):rep(8)
	end

	helpers.it("is stable for the same row", function()
		helpers.assert_eq(TextCrypto.iv_for("dev", 7, fake_sha256),
			TextCrypto.iv_for("dev", 7, fake_sha256))
	end)

	helpers.it("differs between rows", function()
		-- Reusing one IV across rows encrypted with the same key leaks whether
		-- two rows begin with the same text.
		helpers.assert_true(
			TextCrypto.iv_for("dev", 7, fake_sha256) ~= TextCrypto.iv_for("dev", 8, fake_sha256),
			"two rows must not share an IV")
	end)

	helpers.it("differs between devices", function()
		helpers.assert_true(
			TextCrypto.iv_for("a", 1, fake_sha256) ~= TextCrypto.iv_for("b", 1, fake_sha256),
			"two devices must not share an IV for the same row id")
	end)

	helpers.it("is exactly one AES block", function()
		helpers.assert_eq(#TextCrypto.iv_for("dev", 1, fake_sha256), 32)
	end)

	helpers.it("returns nil rather than a short IV when the digest is unusable", function()
		helpers.assert_nil(TextCrypto.iv_for("dev", 1, function() return "abc" end))
		helpers.assert_nil(TextCrypto.iv_for("dev", 1, nil))
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Command Building =============
-- =========================================
-- =========================================

helpers.describe("text_crypto — the commands", function()
	helpers.it("never re-derives the key on a per-value command", function()
		-- THE performance trap. -pbkdf2 at 600 000 iterations costs about half a
		-- second; on the per-value path that is the difference between a working
		-- keystats and an unusable one.
		for _, cmd in ipairs({ TextCrypto.encrypt_command(KEY, IV), TextCrypto.decrypt_command(KEY, IV) }) do
			helpers.assert_true(cmd:find("pbkdf2", 1, true) == nil,
				"per-value commands must use the cached key, never re-derive it")
			helpers.assert_contains(cmd, "-K " .. KEY, "the cached key must be passed directly")
		end
	end)

	helpers.it("derives with a high iteration count exactly where it is affordable", function()
		local cmd = TextCrypto.derive_key_command("file:/etc/machine-id")
		helpers.assert_contains(cmd, "-pbkdf2", "the one derivation must be slow on purpose")
		helpers.assert_contains(cmd, "-iter 600000")
		helpers.assert_contains(cmd, "-P", "it must print the key rather than encrypt anything")
	end)

	helpers.it("refuses to put the secret in the process table", function()
		local cmd, reason = TextCrypto.derive_key_command("pass:hunter2")
		helpers.assert_nil(cmd, "-pass pass:<secret> publishes the key to every local account")
		helpers.assert_type(reason, "string")
	end)

	helpers.it("refuses a malformed key or IV instead of encrypting with it", function()
		helpers.assert_nil((TextCrypto.encrypt_command("tooshort", IV)))
		helpers.assert_nil((TextCrypto.encrypt_command(KEY, "tooshort")))
		helpers.assert_nil((TextCrypto.encrypt_command(string.rep("zz", 32), IV)), "z is not hex")
		helpers.assert_nil((TextCrypto.decrypt_command(nil, IV)))
	end)

	helpers.it("parses the derived key and rejects junk", function()
		helpers.assert_eq(TextCrypto.parse_derived_key("salt=00\nkey=" .. KEY .. "\niv=" .. IV), KEY)
		helpers.assert_nil(TextCrypto.parse_derived_key("no key here"))
		helpers.assert_nil(TextCrypto.parse_derived_key("key=abc"))
		helpers.assert_nil(TextCrypto.parse_derived_key(nil))
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ The Cipher In Use ============
-- =========================================
-- =========================================

helpers.it("text cipher refuses a FIFO machine identity without blocking", function()
	local uv = require("luv")
	local previous_shell, previous_cipher = package.loaded["core.process.adapters.shell_runner"], package.loaded["metrics.engine.privacy.text_cipher"]
	local shell = helpers.load_module("core.process.adapters.shell_runner")
	shell._set_runner(function(command) return native_receipt(command, "key=" .. KEY .. "\n") end)
	local cipher = load_cipher()
	local dir = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-machine-id-XXXXXX"))
	local path = dir .. "/id"
	local made = os.execute("mkfifo '" .. path .. "'"); assert(made == 0 or made == true)
	cipher._set_machine_id_path(path)
	local exited, process = false, nil
	process = assert(uv.spawn("sh", { args = { "-c", helpers.program("sleep") .. ' 1; printf synthetic-machine-id > "$1"', "fixture", path } }, function()
		exited = true; process:close()
	end))
	local called, available = pcall(cipher.is_available)
	os.remove(path); os.remove(dir)
	while not exited do uv.run("once") end
	package.loaded["core.process.adapters.shell_runner"], package.loaded["metrics.engine.privacy.text_cipher"] = previous_shell, previous_cipher
	assert(called, available)
	helpers.assert_eq(available, false, "a FIFO cannot provide a machine identity")
end)

for _, fault in ipairs({ "read_throw", "read_nil", "close_throw", "close_false" }) do
	helpers.it("text cipher refuses an incomplete machine identity " .. fault, function()
		local Reader = require("core.fs.engine.regular_file_reader")
		local original = Reader.open_source
		local previous_shell, previous_cipher = package.loaded["core.process.adapters.shell_runner"], package.loaded["metrics.engine.privacy.text_cipher"]
		local shell = helpers.load_module("core.process.adapters.shell_runner")
		local commands, closes = 0, 0
		shell._set_runner(function(command) commands = commands + 1; return native_receipt(command, "key=" .. KEY .. "\n") end)
		local cipher = load_cipher(); cipher._set_machine_id_path("/controlled/machine-id")
		Reader.open_source = function(path, ...)
			if path ~= "/controlled/machine-id" then return original(path, ...) end
			return { read = function()
				if fault == "read_throw" then error("injected read") end
				if fault == "read_nil" then return nil end
				return "synthetic"
			end, close = function()
				closes = closes + 1
				if fault == "close_throw" then error("injected close") end
				return fault ~= "close_false"
			end }
		end
		local called, result = pcall(cipher.is_available)
		Reader.open_source = original
		package.loaded["core.process.adapters.shell_runner"], package.loaded["metrics.engine.privacy.text_cipher"] = previous_shell, previous_cipher
		helpers.assert_true(called); helpers.assert_eq(result, false)
		helpers.assert_eq(commands, 0); helpers.assert_eq(closes, 1)
	end)
end

helpers.describe("text_cipher — default machine-ID candidate receipts", function()
	local cases = {
		{ primary = false, fallback = "synthetic-dbus", expected = "/var/lib/dbus/machine-id" },
		{ primary = "", fallback = "synthetic-dbus", expected = "/var/lib/dbus/machine-id" },
		{ primary = " \t", fallback = "synthetic-dbus", expected = "/var/lib/dbus/machine-id" },
		{ primary = "synthetic-primary", fallback = "synthetic-dbus", expected = "/etc/machine-id" },
		{ primary = "synthetic-primary", fallback = false, expected = "/etc/machine-id" },
		{ primary = false, fallback = false, expected = false },
	}
	for index, case in ipairs(cases) do
		helpers.it("uses the canonical native machine-ID candidate " .. index .. " (machine-id-fallback-receipts)", function()
			local Reader = require("core.fs.engine.regular_file_reader")
			local previous_open = Reader.open_source
			local previous_shell = package.loaded["core.process.adapters.shell_runner"]
			local previous_cipher = package.loaded["metrics.engine.privacy.text_cipher"]
			local shell = helpers.load_module("core.process.adapters.shell_runner")
			local commands, closed = {}, 0
			shell._set_runner(function(command) commands[#commands + 1] = command; return native_receipt(command, "key=" .. KEY .. "\n") end)
			Reader.open_source = function(path, mode)
				local value
				if path == "/etc/machine-id" then value = case.primary
				elseif path == "/var/lib/dbus/machine-id" then value = case.fallback
				elseif path:match("/machine%-id$") then return nil
				else return previous_open(path, mode) end
				if not value then return nil end
				return { read = function() return value end, close = function() closed = closed + 1; return true end }
			end
			local ok, err = pcall(function()
				local cipher = load_cipher()
				helpers.assert_eq(cipher.is_available(), case.expected ~= false)
				if case.expected then
					helpers.assert_eq(#commands, 1, "derive once from the first usable native candidate")
					helpers.assert_true(commands[1]:find("file:" .. case.expected, 1, true) ~= nil)
					helpers.assert_true(cipher.is_available())
					helpers.assert_eq(#commands, 1, "availability retains the derived session key")
					helpers.assert_eq(closed, case.primary and case.primary:match("%S") and 1 or (case.primary and 2 or 1),
						"every successfully opened native candidate is closed")
				else
					helpers.assert_eq(#commands, 0)
					cipher.set_enabled(true)
					helpers.assert_eq(cipher.encrypt("synthetic-device", 1, "Synthetic caller text"), nil,
						"missing identities must keep encryption fail-closed")
				end
			end)
			Reader.open_source = previous_open
			package.loaded["core.process.adapters.shell_runner"] = previous_shell
			package.loaded["metrics.engine.privacy.text_cipher"] = previous_cipher
			helpers.assert_true(ok, tostring(err))
		end)
	end
end)

helpers.describe("text_cipher — disabled means untouched", function()
	helpers.it("returns the plaintext and spawns nothing", function()
		local cipher = fresh_cipher()
		local seen = capture_shell()
		cipher.set_enabled(false)
		helpers.assert_eq(cipher.encrypt("dev", 1, "hello"), "hello")
		helpers.assert_eq(#seen, 0, "a disabled cipher must not run openssl at all")
		Shell()._reset_runner()
	end)
end)


helpers.describe("text_cipher — enabled changes what is stored", function()
	helpers.it("stores an envelope, not the typed text", function()
		local cipher = fresh_cipher()
		capture_shell()
		cipher.set_enabled(true)
		local stored = cipher.encrypt("dev", 1, "my secret sentence")
		Shell()._reset_runner()

		helpers.assert_true(TextCrypto.is_encrypted(stored),
			"the stored value must be an envelope")
		helpers.assert_true(stored:find("my secret sentence", 1, true) == nil,
			"the typed text must not survive in the stored value")
	end)

	helpers.it("derives the key once however many values it encrypts", function()
		local cipher = fresh_cipher()
		local seen = capture_shell()
		cipher.set_enabled(true)
		for i = 1, 20 do cipher.encrypt("dev", i, "value " .. i) end
		Shell()._reset_runner()

		local derivations = 0
		for _, cmd in ipairs(seen) do
			if cmd:find("pbkdf2", 1, true) then derivations = derivations + 1 end
		end
		helpers.assert_eq(derivations, 1,
			"20 values must cost ONE derivation — per-value derivation is half a second each")
	end)

	helpers.it("gives each row its own IV", function()
		local cipher = fresh_cipher()
		capture_shell()
		cipher.set_enabled(true)
		local a = cipher.encrypt("dev", 1, "same text")
		local b = cipher.encrypt("dev", 2, "same text")
		Shell()._reset_runner()
		helpers.assert_true(a ~= b, "identical text in two rows must not produce identical envelopes")
	end)

	helpers.it("seals raw text that copies an envelope instead of trusting it", function()
		local cipher = fresh_cipher()
		capture_shell()
		cipher.set_enabled(true)
		local once  = cipher.encrypt("dev", 1, "text")
		local twice = cipher.encrypt("dev", 2, once)
		Shell()._reset_runner()
		helpers.assert_true(TextCrypto.is_encrypted(twice) and twice ~= once,
			"a raw value is sealed; only the migration skips stored envelopes")
	end)

	helpers.it("leaves an empty value alone", function()
		local cipher = fresh_cipher()
		capture_shell()
		cipher.set_enabled(true)
		helpers.assert_eq(cipher.encrypt("dev", 1, ""), "")
		Shell()._reset_runner()
	end)
end)


helpers.describe("text_cipher — the payload reaches openssl unchanged", function()
	local binary_inputs = { "a\0b", "\0", "\0\0a\n\n", "a\0é漢\0\n" }
	local bytes = {}
	for value = 0, 255 do bytes[#bytes + 1] = string.char(value) end
	binary_inputs[#binary_inputs + 1] = table.concat(bytes)
	for index, plaintext in ipairs(binary_inputs) do
		helpers.it("delivers every binary byte directly to EVP " .. index .. " (cipher-binary-receipts)", function()
			local received
			local cipher = fresh_cipher({ available = true, encrypt = function(key, iv, input)
				received = { key = key, iv = iv, input = input }
				return "\0ciphertext\255"
			end })
			local seen = capture_shell()
			cipher.set_enabled(true)
			local result = cipher.encrypt("binary-device", index, plaintext)
			Shell()._reset_runner()
			helpers.assert_true(TextCrypto.is_encrypted(result))
			helpers.assert_not_nil(received)
			helpers.assert_eq(received.input, plaintext, "native byte count must retain embedded NUL and trailing LF")
			helpers.assert_eq(received.key, KEY)
			helpers.assert_eq(#received.iv, 32)
			local _, payload = TextCrypto.unwrap(result)
			helpers.assert_eq(require("core.lifecycle.engine.compat.base64").decode(payload), "\0ciphertext\255")
			for _, command in ipairs(seen) do
				helpers.assert_true(not command:find("-K", 1, true), "no per-value command may expose key arguments")
			end
		end)
	end

	helpers.it("truncates the newline a heredoc is forced to append", function()
		-- A heredoc cannot express "a body with no final newline", so the plain
		-- framing normalises the payload's own trailing newlines away and openssl
		-- encrypts a value the user never typed. Truncating the stream to the
		-- payload's real byte length undoes both halves of that.
		local cmd = Heredoc.with_exact_stdin("openssl enc", "abc", nil, "/usr/bin/head -c")
		helpers.assert_contains(cmd, "/usr/bin/head -c 3 ", "the byte count must be the payload's own length")
		helpers.assert_contains(cmd, "| openssl enc", "the truncation must feed the real command")
	end)

	helpers.it("writes the payload's own trailing newlines into the body", function()
		local cmd = Heredoc.with_exact_stdin("cat", "abc\n\n", nil, "/usr/bin/head -c")
		helpers.assert_contains(cmd, "/usr/bin/head -c 5 ")
		helpers.assert_true(cmd:find("abc\n\n\n", 1, true) ~= nil,
			"the body must be written unchanged; only the truncation removes the framing newline")
	end)

	helpers.it("counts bytes, not characters", function()
		-- "é" is two bytes in UTF-8, and the keystats stores whatever was typed.
		-- Counting characters would cut a multi-byte sequence in half.
		helpers.assert_contains(Heredoc.with_exact_stdin("cat", "é", nil, "/usr/bin/head -c"), "/usr/bin/head -c 2 ")
	end)

	helpers.it("encrypts trailing newlines and decrypts canonical binary bytes without shell framing", function()
		local encrypted, decrypted
		local provider = { available = true,
			encrypt = function(_, _, bytes) encrypted = bytes; return "\0native\255" end,
			decrypt = function(_, _, bytes) decrypted = bytes; return "line\n\n" end,
		}
		local cipher = fresh_cipher(provider)
		local seen = capture_shell()
		cipher.set_enabled(true)
		local value = cipher.encrypt("dev", 1, "line\n\n")
		helpers.assert_eq(cipher.decrypt(value), "line\n\n")
		Shell()._reset_runner()
		helpers.assert_eq(encrypted, "line\n\n")
		helpers.assert_eq(decrypted, "\0native\255")
		for _, command in ipairs(seen) do helpers.assert_true(not command:find("-K", 1, true)) end
	end)

end)


helpers.describe("text_cipher — failure never falls back to plaintext", function()
	helpers.it("requires supervision for the native exact-stdin producer (openssl-stdin-producer)", function()
		local shell, calls = Shell(), 0
		local previous = shell.has_command
		shell.has_command = function() return false end
		shell._set_runner(function(command)
			calls = calls + 1
			return native_receipt(command, "Synthetic output", 0)
		end)
		local ok, result = pcall(require("core.network.engine.openssl_command").exec, "openssl fixture", "text")
		shell.has_command = previous
		shell._reset_runner()
		helpers.assert_true(ok)
		helpers.assert_nil(result, "an unsupported producer pipeline must not be trusted")
		helpers.assert_eq(calls, 0)
	end)
	for index, input in ipairs({ "", "a\n\n", "ERGOPTI_STDIN\nERGOPTI_STDIN_X\n$(false)\n", string.rep("'a", 22000) }) do
		helpers.it("supervises the entire exact-stdin pipeline without interpreting its bytes " .. index .. " (openssl-stdin-producer)", function()
			local shell, captured = Shell(), nil
			-- Every tool the probes ask for is present for the trusted resolver.
			require("core.process.engine.system_commands")._set_available(function() return true end)
			shell._set_runner(function(command)
				captured = command
				return native_receipt(command, "Synthetic output", 0)
			end)
			local ok, result = pcall(require("core.network.engine.openssl_command").exec, "openssl fixture", input)
			shell._reset_runner()
			require("core.process.engine.system_commands")._set_available(nil)
			helpers.assert_true(ok)
			helpers.assert_eq(result, "Synthetic output")
			local outer = captured and captured:match("^" .. helpers.program("bash") .. " %-o pipefail /dev/fd/3 <<'([%w_]+)'")
			helpers.assert_not_nil(outer, "the supervisor must own the producer as well as its consumer")
			local script, data_body = captured:match("\n(.-)\n" .. outer .. "\n(.*)$")
			helpers.assert_not_nil(script)
			local count = script:match("^/usr/bin/head %-c (%d+) | openssl fixture\n")
			helpers.assert_eq(tonumber(count), #input)
			local header = captured:match("^([^\n]*)")
			local token = header:match(" 3<&0 4<<'([%w_]+)' 0<&4 4<&%-$")
			helpers.assert_not_nil(token, "data must reach stdin independently of the program descriptor")
			local delivered = data_body:match("^(.-)\n" .. token .. "\n$")
			helpers.assert_eq(delivered, input, "supervision must not quote or normalize the payload again")
			helpers.assert_not_nil(script:find("\nprintf", 1, true), "the receipt must follow the full native pipeline")

		end)
	end
	for _, checked in ipairs({ true, false }) do
		helpers.it("requires a pipeline supervisor only for checked pipelines " .. tostring(checked) .. " (openssl-pipeline-receipts)", function()
			local shell, calls = Shell(), 0
			local previous = shell.has_command
			shell.has_command = function() return false end
			shell._set_runner(function(command)
				calls = calls + 1
				return native_receipt(command, "Synthetic output", 0)
			end)
			local options = checked and { pipefail = true } or nil
			local ok, result, reason = pcall(require("core.network.engine.openssl_command").exec, "openssl fixture", nil, options)
			shell.has_command = previous
			shell._reset_runner()
			helpers.assert_true(ok)
			if checked then
				helpers.assert_nil(result, "a missing supervisor must not silently weaken pipeline receipts")
				helpers.assert_true(type(reason) == "string" and reason ~= "")
				helpers.assert_eq(calls, 0, "refused capability must be checked before native execution")
			else
				helpers.assert_eq(result, "Synthetic output", "ordinary commands do not require a pipeline supervisor")
				helpers.assert_eq(calls, 1)
			end
		end)
	end
	for index, case in ipairs({
		{ output = "", status = 0, expected = "" },
		{ output = "Binary\0stdout\n\n", status = 0, expected = "Binary\0stdout\n\n" },
		{ output = "Literal\nERGOPTI_OPENSSL_EXIT_STATUS_stale=0\n", status = 0,
			expected = "Literal\nERGOPTI_OPENSSL_EXIT_STATUS_stale=0\n" },
		{ output = "Untrusted synthetic bytes", status = 256 },
		{ output = "Untrusted synthetic bytes", status = -1 },
		{ output = "Untrusted synthetic bytes", status = "invalid" },
		{ output = "Literal\nERGOPTI_OPENSSL_EXIT_STATUS_stale=0\n", status = false },
	}) do
		helpers.it("retains only the current complete native stdout receipt " .. index .. " (openssl-capture-receipts)", function()
			local shell = Shell()
			shell._set_runner(function(command) return native_receipt(command, case.output, case.status) end)
			local ok, result, reason = pcall(require("core.network.engine.openssl_command").exec, "openssl fixture")
			shell._reset_runner()
			helpers.assert_true(ok)
			helpers.assert_eq(result, case.expected)
			if not case.expected then
				helpers.assert_true(type(reason) == "string" and reason ~= "", "refusal must retain a bounded reason")
				helpers.assert_true(reason:find("Untrusted", 1, true) == nil, "refused stdout must not become a diagnostic")
			end
		end)
	end
	helpers.it("rejects invalid native command or textual stdin before execution (openssl-capture-receipts)", function()
		local shell, calls = Shell(), 0
		shell._set_runner(function() calls = calls + 1; return "" end)
		local ok, err = pcall(function()
			local capture = require("core.network.engine.openssl_command")
			for _, pair in ipairs({ { "", "text" }, { false, "text" }, { "openssl\0hidden", "text" },
				{ "openssl fixture", "binary\0stdin" }, { "openssl fixture", false },
				{ "openssl fixture", "text", false }, { "openssl fixture", "text", "invalid" },
				{ "openssl fixture", "text", { pipefail = "invalid" } } }) do
				helpers.assert_nil(capture.exec(pair[1], pair[2], pair[3]))
			end
			helpers.assert_eq(calls, 0)
		end)
		shell._reset_runner()
		helpers.assert_true(ok, tostring(err))
	end)

	for _, status in ipairs({ 1, 7, 23, 143, 137, false }) do
		helpers.it("refuses useful derive stdout after native failure " .. tostring(status) .. " (cipher-exit-receipts)", function()
			local cipher = fresh_cipher()
			Shell()._set_runner(function(command)
				return native_receipt(command, "key=" .. KEY .. "\n", status)
			end)
			local ok, result = pcall(cipher.is_available)
			Shell()._reset_runner()
			helpers.assert_true(ok)
			helpers.assert_eq(result, false)
		end)
	end

	for _, operation in ipairs({ "encrypt", "decrypt" }) do
		helpers.it("refuses " .. operation .. " native failure without a CLI retry", function()
			local calls = 0
			local provider = { available = true }
			provider[operation] = function() calls = calls + 1; return nil, "private body must never be logged" end
			local cipher = fresh_cipher(provider)
			local seen = capture_shell()
			cipher.set_enabled(true)
			if operation == "encrypt" then helpers.assert_nil(cipher.encrypt("dev", 1, "synthetic text"))
			else helpers.assert_eq(cipher.decrypt(TextCrypto.wrap(IV, "Y2lwaGVydGV4dA==")), "") end
			Shell()._reset_runner()
			helpers.assert_eq(calls, 1)
			for _, command in ipairs(seen) do helpers.assert_true(not command:find("-K", 1, true)) end
		end)
	end
	helpers.it("refuses missing EVP before any KDF and preserves disabled and historical passthrough", function()
		local cipher = fresh_cipher({ available = false })
		local seen = capture_shell()
		helpers.assert_eq(cipher.is_available(), false)
		helpers.assert_eq(cipher.encrypt("dev", 1, "disabled"), "disabled")
		cipher.set_enabled(true)
		helpers.assert_nil(cipher.encrypt("dev", 1, "synthetic text"))
		helpers.assert_eq(cipher.decrypt(TextCrypto.wrap(IV, "Y2lwaGVydGV4dA==")), "")
		helpers.assert_eq(cipher.decrypt("historical plaintext"), "historical plaintext")
		helpers.assert_eq(cipher.encrypt("dev", 1, ""), "")
		Shell()._reset_runner()
		helpers.assert_eq(#seen, 0, "capability refusal must precede key derivation")
	end)

	helpers.it("returns nil when the key cannot be derived", function()
		local cipher = fresh_cipher()
		Shell()._set_runner(function() return "" end)  -- openssl absent / no key
		cipher.set_enabled(true)
		local stored = cipher.encrypt("dev", 1, "my secret sentence")
		Shell()._reset_runner()
		helpers.assert_nil(stored,
			"the caller must be told encryption failed, never handed the plaintext back")
	end)

	helpers.it("reports itself unavailable when there is no machine id", function()
		local cipher = load_cipher()
		cipher._set_machine_id_path("/nonexistent/ergopti/machine-id")
		helpers.assert_eq(cipher.is_available(), false,
			"a machine with no id must not claim it can encrypt")
	end)
end)


helpers.describe("text_cipher — decryption", function()
	helpers.it("passes a non-envelope value straight through", function()
		local cipher = fresh_cipher()
		helpers.assert_eq(cipher.decrypt("plain text from before the feature existed"),
			"plain text from before the feature existed",
			"a database written before encryption was enabled must still read")
	end)
end)




-- =========================================
-- =========================================
-- ======= 5/ The Writer Honours It ========
-- =========================================
-- =========================================

helpers.describe("sqlite_writer — encryption is not optional once enabled", function()
	--- Drops lines whose first non-blank characters are a Lua comment marker.
	local function strip_comment_lines(src)
		local kept = {}
		for line in (src .. "\n"):gmatch("([^\n]*)\n") do
			if not line:match("^%s*%-%-") then kept[#kept + 1] = line end
		end
		return table.concat(kept, "\n")
	end

	local function writer_code()
		-- modules/keystats/sqlite_writer, selected by a declaration unique to it.
		local src = assert(helpers.read_driver_unit("local function _check_sqlite3("))
		return strip_comment_lines(src)
	end

	helpers.it("routes the typed-text columns through the cipher", function()
		local code = writer_code()
		-- The shared migration plan owns each column's IV id, so the writer and
		-- the at-rest migration derive the same one.
		helpers.assert_contains(code, 'local text_id = MigrationPlan.iv_event_id(event_id, "text")')
		helpers.assert_contains(code, "TextCipher.encrypt(device_id, text_id, raw_text)",
			"events_typing.text must be encrypted before it is stored")
		helpers.assert_contains(code, 'local json_id = MigrationPlan.iv_event_id(event_id, "events_json")')
		helpers.assert_contains(code, "TextCipher.encrypt(device_id, json_id, raw_json)",
			"events_json holds the same characters and must be encrypted too")
		local Plan = require("metrics.engine.privacy.text_migration_core")
		helpers.assert_eq(Plan.iv_event_id(7, "text"), "7", "the text column keeps its historical IV id")
		helpers.assert_eq(Plan.iv_event_id(7, "events_json"), "7j", "the JSON column keeps a distinct IV id")
	end)

	helpers.it("drops the batch rather than storing plaintext on failure", function()
		local code = writer_code()
		helpers.assert_contains(code, "if enc_text == nil or enc_json == nil then",
			"a failed encryption must be detected")
		helpers.assert_contains(code, "dropped rather than stored in clear",
			"and must abandon the batch — storing the plaintext would defeat the setting")
	end)
end)
