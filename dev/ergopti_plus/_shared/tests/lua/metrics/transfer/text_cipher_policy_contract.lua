--- _shared/tests/lua/metrics/transfer/text_cipher_policy_contract.lua

--- ==============================================================================
--- MODULE: Typed-Text Cipher Policy Contract
--- DESCRIPTION:
--- What the at-rest cipher does when a part of it fails: a value it cannot seal
--- is stored in clear and said so, or kept back when clear is forbidden; a value
--- it cannot read is empty, never garbage; and no log line carries typed text.
--- ==============================================================================

local M = {}

local Core = require("metrics.engine.privacy.text_cipher_core")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local PENDING = require("metrics.engine.privacy.vault_keyring").PENDING

local KEY = string.rep("ab", 32)
local IV = string.rep("cd", 16)
local KEY_ID = string.rep("0f", VaultCodec.KEY_ID_HEX_LENGTH / 2)
local SECRET = "typed words"

--- A stand-in digest: 64 hex characters that differ with their input.
local function fake_sha256(bytes)
	local sum = #bytes
	for index = 1, #bytes do sum = (sum * 31 + bytes:byte(index)) % 2147483647 end
	return string.rep(string.format("%08x", sum), 8)
end

local function hex(text) return (text:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
local function unhex(text) return (text:gsub("%x%x", function(p) return string.char(tonumber(p, 16)) end)) end

--- One cipher with scripted ports, its log lines and the calls made to it.
--- @param script table|nil Ports replacing the working ones.
local function world(script)
	local w = { lines = {}, ready = {}, derived = 0, encrypted = 0 }
	local logger = {}
	for _, level in ipairs({ "error", "warn", "info", "success" }) do
		logger[level] = function(_, format, ...) w.lines[#w.lines + 1] = level .. ": " .. format:format(...) end
	end
	local ports = {
		logger = logger, log = "test", sha256 = fake_sha256,
		derive_key = function() w.derived = w.derived + 1 return KEY end,
		ready = function(action) w.ready[#w.ready + 1] = action return true end,
		encrypt = function(_, _, value) w.encrypted = w.encrypted + 1 return hex(value) end,
		decrypt = function(_, _, payload) return unhex(payload) end,
	}
	for name, port in pairs(script or {}) do ports[name] = port end
	w.ports, w.cipher = ports, Core.new(ports)
	return w
end

--- A loaded keyring, open unless told otherwise.
local function keyring(overrides)
	local ring = {
		state = function() return "unlocked" end,
		active = function() return KEY, KEY_ID, "mac" end,
		random_iv = function() return IV end,
		mac_key_for = function(id) return id == KEY_ID and "mac" or nil end,
		key_hex_for = function() return KEY end,
		known_ids = function() return KEY_ID end,
	}
	for name, port in pairs(overrides or {}) do ring[name] = port end
	return ring
end

local function open_world(script, ring)
	local w = world(script)
	w.cipher.attach_vault(ring or keyring())
	w.lines = {}
	return w
end

--- The log lines, after checking that none of them holds typed text.
local function lines(helpers, w)
	for _, line in ipairs(w.lines) do
		helpers.assert_nil(line:find(SECRET, 1, true), "a log line carries typed text")
	end
	return w.lines
end

--- What is stored when sealing fails.
local function sealing_cases(helpers)
	local failures = {
		["no random IV"] = { {}, { random_iv = function() return nil end }, "No random IV for dev/7." },
		["a payload it cannot wrap"] = { { encrypt = function() return "!!" end }, {}, "could not be sealed (" },
		["no native digest"] = { { sha256 = function() return nil end }, {},
			"could not be sealed (the native SHA-256 refused)" },
		["a short digest"] = { { sha256 = function() return "ab" end }, {}, "the native SHA-256 refused)" },
		["a digest that is no text"] = { { sha256 = function() return 64 end }, {}, "the native SHA-256 refused)" },
	}

	helpers.describe("metrics.engine.privacy.text_cipher_core: a value it cannot seal", function()
		helpers.it("is stored in clear, with the cause and the clear storage both logged", function()
			for label, case in pairs(failures) do
				local w = open_world(case[1], keyring(case[2]))
				helpers.assert_eq(w.cipher.encrypt("dev", 7, SECRET), SECRET, label)
				local logged = lines(helpers, w)
				helpers.assert_eq(#logged, 2, label)
				helpers.assert_contains(logged[1], case[3])
				helpers.assert_contains(logged[2], "error: A text was stored in clear")
			end
		end)

		helpers.it("logs no second cause when the primitive already refused", function()
			local w = open_world({ encrypt = function() return nil end })
			helpers.assert_eq(w.cipher.encrypt("dev", 7, SECRET), SECRET)
			helpers.assert_eq(#lines(helpers, w), 1)
		end)

		helpers.it("asks no encryption without an IV", function()
			local w = open_world(nil, keyring({ random_iv = function() return nil end }))
			w.cipher.encrypt("dev", 7, SECRET)
			helpers.assert_eq(w.encrypted, 0)
		end)

		helpers.it("is kept back when clear is forbidden", function()
			local w = open_world({ encrypt = function() return nil end })
			w.cipher.set_never_clear(true)
			helpers.assert_nil(w.cipher.encrypt("dev", 7, SECRET))
			local logged = lines(helpers, w)
			helpers.assert_contains(logged[#logged], "error: A text was not stored")
			helpers.assert_eq(#logged, 2, "the key is derived, then the refusal said")
		end)

		helpers.it("asks the primitive whether it can encrypt, for both envelopes", function()
			local w = open_world()
			helpers.assert_true(VaultCodec.is_envelope(w.cipher.encrypt("dev", 7, SECRET)))
			local old = world()
			old.cipher.attach_vault(keyring({ state = function() return "locked" end }))
			old.cipher.set_never_clear(true)
			helpers.assert_eq({ TextCrypto.unwrap(old.cipher.encrypt("dev", 7, SECRET)) }, { IV, hex(SECRET) })
			helpers.assert_eq({ w.ready, old.ready }, { { "encrypt" }, { "encrypt" } })
		end)
	end)
end

--- What is read when an envelope cannot be opened.
local function reading_cases(helpers)
	local function envelope() return open_world().cipher.encrypt("dev", 7, SECRET) end

	helpers.describe("metrics.engine.privacy.text_cipher_core: a value it cannot read", function()
		helpers.it("is empty, and an altered one is an error while a foreign key is a warning", function()
			local good = envelope()
			helpers.assert_eq(open_world().cipher.decrypt(good), SECRET)
			local altered = good:sub(1, -2) .. (good:sub(-1) == "0" and "1" or "0")
			for _, case in ipairs({ { altered, "error: A vault value failed its integrity check (mac-mismatch)" },
				{ VaultCodec.MARKER .. ":zz", "error: A vault value failed its integrity check (malformed)" },
				{ (good:gsub(KEY_ID, string.rep("1", #KEY_ID))), "warn: A vault value cannot be read here" } }) do
				local w = open_world()
				helpers.assert_eq(w.cipher.decrypt(case[1]), "", case[2])
				helpers.assert_contains(lines(helpers, w)[1], case[2])
				helpers.assert_eq(#w.lines, 1)
				local quiet = open_world()
				helpers.assert_eq(quiet.cipher.decrypt(case[1], true), "")
				helpers.assert_eq(#quiet.lines, 0, "a reader of many rows logs them itself")
			end
			local bare = world()
			helpers.assert_eq(bare.cipher.decrypt(good), "", "no vault attached")
		end)

		helpers.it("is empty when it cannot be checked", function()
			local good = envelope()
			local w = open_world({ sha256 = function() return nil end })
			helpers.assert_eq(w.cipher.decrypt(good), "")
			helpers.assert_contains(lines(helpers, w)[1], "could not be checked (the native SHA-256 refused)")
		end)

		helpers.it("is empty when the primitive cannot decrypt, whichever the envelope", function()
			local good, old = envelope(), TextCrypto.wrap(IV, hex(SECRET))
			for _, value in ipairs({ good, old }) do
				local asked = {}
				local w = open_world({ ready = function(action) asked[#asked + 1] = action return false end })
				helpers.assert_eq(w.cipher.decrypt(value), "")
				helpers.assert_eq(asked, { "decrypt" })
				for _, answer in ipairs({ false, 12 }) do
					local broken = open_world({ decrypt = function() return answer or nil end })
					helpers.assert_eq(broken.cipher.decrypt(value), "", tostring(answer))
				end
			end
		end)

		helpers.it("is empty without the former key, said once unless quiet", function()
			local old = TextCrypto.wrap(IV, hex(SECRET))
			local w = world({ derive_key = function() return nil end })
			helpers.assert_eq(w.cipher.decrypt(old), "")
			helpers.assert_contains(lines(helpers, w)[1], "warn: Encrypted row cannot be read")
			helpers.assert_eq(w.cipher.decrypt(old, true), "")
			helpers.assert_eq(#w.lines, 1)
			helpers.assert_eq(w.cipher.decrypt(SECRET), SECRET)
		end)
	end)
end

--- The key cache, the vault and what the menu is told.
local function state_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_cipher_core: its key and its vault", function()
		helpers.it("derives the former key once, until it is reset", function()
			local w = world()
			helpers.assert_eq({ w.cipher.legacy_available(), w.cipher.legacy_available() }, { true, true })
			helpers.assert_eq(w.derived, 1)
			helpers.assert_eq(lines(helpers, w), { "success: At-rest key derived (cached for this session)." })
			w.cipher.reset_key()
			w.cipher.legacy_available()
			helpers.assert_eq(w.derived, 2)
		end)

		helpers.it("says what the vault is and what it can read", function()
			local w = world()
			helpers.assert_eq({ w.cipher.vault_state(), w.cipher.readable_keys(), w.cipher.is_waiting() },
				{ "absent", "", false })
			w.cipher.attach_vault(keyring())
			helpers.assert_eq({ w.cipher.vault_state(), w.cipher.readable_keys() }, { "unlocked", KEY_ID })
			helpers.assert_eq(lines(helpers, w), { "info: Metrics vault attached (unlocked)." })
		end)

		helpers.it("waits for a vault still being opened, but not on its last write", function()
			local w = world()
			w.cipher.attach_vault(keyring({ state = function() return "locked", PENDING end }))
			helpers.assert_eq({ w.cipher.is_waiting(), w.cipher.is_waiting(true) }, { true, false })
		end)

		helpers.it("takes one loaded keyring and a yes or a no", function()
			local function refused(why, operation, ...)
				local ok, failure = pcall(operation, ...)
				helpers.assert_eq(ok, false, why)
				helpers.assert_contains(tostring(failure), why)
			end
			local w = world()
			for _, bad in ipairs({ false, {}, { state = "unlocked" }, { state = function() return nil end } }) do
				refused("attach_vault needs a loaded keyring", w.cipher.attach_vault, bad or nil)
			end
			w.cipher.attach_vault(keyring())
			refused("the metrics vault is already attached", w.cipher.attach_vault, keyring())
			refused("set_never_clear needs a boolean", w.cipher.set_never_clear, "yes")
		end)

		helpers.it("refuses to be built without its logger or a port", function()
			local ports = world().ports
			local function without(name, value)
				local partial = {}
				for key, port in pairs(ports) do partial[key] = port end
				partial[name] = value
				local ok, why = pcall(Core.new, partial)
				helpers.assert_eq(ok, false, name)
				return tostring(why)
			end
			for _, name in ipairs({ "logger", "log" }) do
				helpers.assert_contains(without(name, nil), "a text cipher needs a logger and a log namespace")
			end
			for _, name in ipairs({ "sha256", "derive_key", "ready", "encrypt", "decrypt" }) do
				helpers.assert_contains(without(name, nil), "a text cipher needs the port " .. name)
			end
		end)
	end)
end

--- What the key derivation refuses to put on a command line.
local function command_cases(helpers)
	helpers.describe("metrics.engine.privacy.text_crypto: the program it runs", function()
		helpers.it("refuses a program holding a NUL byte, wherever it is", function()
			for _, program in ipairs({ "\0openssl", "open\0ssl", "openssl\0" }) do
				local command, why = TextCrypto.derive_key_command("file:/id", program)
				helpers.assert_nil(command, "a shell would cut the word at the NUL")
				helpers.assert_contains(why, "non-empty shell word")
			end
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	sealing_cases(helpers)
	reading_cases(helpers)
	state_cases(helpers)
	command_cases(helpers)
end

return M
