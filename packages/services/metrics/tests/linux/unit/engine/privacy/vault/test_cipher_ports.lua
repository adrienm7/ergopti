--- tests/unit/metrics/engine/privacy/vault/test_cipher_ports.lua

--- ==============================================================================
--- MODULE: Typed-Text Cipher Ports Tests (Linux)
--- DESCRIPTION:
--- Answers for what the at-rest cipher does with this machine: where it looks
--- for the machine id, how the former key is derived from it, and what a
--- refusal of the native primitive stores, returns and logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local open_vault = require("tests.support.metrics.mutation.memory_vault")

local MODULE = "metrics.engine.privacy.text_cipher"
local KEY, IV = string.rep("ab", 32), string.rep("cd", 16)
local Base64 = require("core.network.engine.openssl_cipher")
local MACHINE, DBUS = "/etc/machine-id", "/var/lib/dbus/machine-id"

--- The files the machine-id search may open.
local function reader_of(world)
	return { open_source = function(path)
		world.opened[#world.opened + 1] = path
		local file = world.files[path]
		if file == nil then error("no such file") end
		if file.refused then return nil, "source is not a regular file" end
		return {
			read = function(_, format)
				if file.unreadable then error("read refused") end
				assert(format == "*l", "one line is read")
				return file.line
			end,
			close = function()
				world.closed = world.closed + 1
				if file.no_close then error("close refused") end
				return not file.close_fails
			end,
		}
	end }
end

local function world_of()
	return { files = { [MACHINE] = { line = "0123456789abcdef" } }, opened = {}, closed = 0, commands = {},
		output = "salt=00\nkey=" .. KEY .. "\niv=" .. IV .. "\n" }
end

local function native_of(world)
	return {
		available = true,
		encrypt = function(_, _, text) return world.no_bytes or ("#" .. text) end,
		encode_base64 = function(bytes)
			if world.no_encoding then return nil end
			return Base64.encode_base64(bytes)
		end,
		decode_base64 = Base64.decode_base64,
		decrypt = function(_, _, bytes)
			if world.no_plaintext then return nil end
			return bytes:sub(2)
		end,
	}
end

--- Loads the cipher over scripted files, openssl and AES.
local function with_cipher(body)
	local world = world_of()
	world.native = native_of(world)
	Isolated.with(MODULE, {
		["core.fs.engine.regular_file_reader"] = reader_of(world),
		["core.network.engine.openssl_cipher"] = world.native,
		["core.network.engine.openssl_command"] = { exec = function(command)
			world.commands[#world.commands + 1] = command
			return world.output, world.failure
		end },
		["settings.engine.preferences.owned_programs"] = { path = function(name)
			return world.program or "/package/" .. name
		end },
	}, function(Cipher, lines) body(Cipher, world, lines) end)
end

helpers.describe("typed-text cipher: the machine id", function()
	helpers.it("is read by openssl itself from the first file that holds one", function()
		with_cipher(function(Cipher, world, lines)
			helpers.assert_eq(Cipher.legacy_available(), true)
			helpers.assert_eq(world.opened, { MACHINE })
			helpers.assert_eq(world.closed, 1)
			local command = world.commands[1]
			helpers.assert_true(command:find("file:" .. MACHINE, 1, true) ~= nil, command)
			helpers.assert_true(command:find("/package/openssl", 1, true) ~= nil, "the package's own openssl")
			helpers.assert_true(command:find("0123456789abcdef", 1, true) == nil, "the id is in no argument")
			helpers.assert_eq(Isolated.count(lines, "start", "Deriving the at-rest key"), 1)
			helpers.assert_eq(Isolated.count(lines, "success", "At-rest key derived. [" .. MODULE .. "]"), 1)
		end)
	end)

	for label, broken in pairs({ ["is absent"] = false, ["is blank"] = { line = "   " }, ["is empty"] = {},
		["is not a regular file"] = { refused = true },
		["cannot be read"] = { unreadable = true }, ["cannot be closed"] = { line = "x", no_close = true },
		["closes badly"] = { line = "x", close_fails = true } }) do
		helpers.it("comes from D-Bus when the systemd one " .. label, function()
			with_cipher(function(Cipher, world)
				world.files[MACHINE] = broken or nil
				world.files[DBUS] = { line = "fallback" }
				helpers.assert_eq(Cipher.legacy_available(), true)
				helpers.assert_eq(world.opened, { MACHINE, DBUS })
				helpers.assert_true(world.commands[1]:find("file:" .. DBUS, 1, true) ~= nil, world.commands[1])
			end)
		end)
	end

	helpers.it("derives nothing without one, and says so", function()
		with_cipher(function(Cipher, world, lines)
			world.files = {}
			helpers.assert_eq(Cipher.legacy_available(), false)
			helpers.assert_eq(#world.commands, 0)
			helpers.assert_eq(Isolated.count(lines, "error", "No machine id found (" .. MACHINE .. ", " .. DBUS .. ")"), 1)
		end)
	end)

	helpers.it("can be pointed at one file, and back, forgetting the key each time", function()
		with_cipher(function(Cipher, world)
			world.files["/fixture/id"] = { line = "abc" }
			Cipher._set_machine_id_path("/fixture/id")
			helpers.assert_eq(Cipher.legacy_available(), true)
			helpers.assert_eq(world.opened, { "/fixture/id" })
			Cipher._set_machine_id_path("")
			helpers.assert_eq(Cipher.legacy_available(), true)
			Cipher._set_machine_id_path(nil)
			helpers.assert_eq(Cipher.legacy_available(), true)
			helpers.assert_eq(world.opened, { "/fixture/id", MACHINE, MACHINE })
		end)
	end)

	helpers.it("derives nothing when openssl gives no key, and says why", function()
		for _, case in ipairs({ { "bad decrypt", "bad decrypt" }, { nil, "invalid key output" } }) do
			with_cipher(function(Cipher, world, lines)
				world.output, world.failure = "nothing", case[1]
				helpers.assert_eq(Cipher.legacy_available(), false)
				helpers.assert_eq(Isolated.count(lines, "error", "no usable key — " .. case[2]), 1)
				helpers.assert_eq(Isolated.count(lines, "success"), 0)
			end)
		end
	end)
end)

helpers.describe("typed-text cipher: what it answers to the rest of the driver", function()
	helpers.it("says nothing is deriving a command from an openssl it cannot name", function()
		with_cipher(function(Cipher, world, lines)
			world.program = "bad\0name"
			helpers.assert_eq(Cipher.legacy_available(), false)
			helpers.assert_eq(#world.commands, 0)
			helpers.assert_eq(Isolated.count(lines, "error", "Cannot compose the key derivation: program"), 1)
		end)
	end)

	helpers.it("tells whether it is sealing, waiting, and which keys it reads", function()
		with_cipher(function(Cipher)
			helpers.assert_eq({ Cipher.is_enabled(), Cipher.is_sealing(), Cipher.is_waiting() }, { false, false, false })
			helpers.assert_eq(Cipher.vault_state(), "absent")
			helpers.assert_eq(Cipher.readable_keys(), "")
			Cipher.set_never_clear(true)
			helpers.assert_eq(Cipher.is_sealing(), true, "the former key seals without a vault")
			local vault = open_vault()
			Cipher.attach_vault(vault)
			helpers.assert_eq({ Cipher.is_enabled(), Cipher.vault_state() }, { true, "unlocked" })
			helpers.assert_eq(Cipher.readable_keys(), vault.known_ids())
		end)
	end)
end)

helpers.describe("typed-text cipher: what the native primitive refuses", function()
	--- A sealed value under an open vault.
	local function sealed(Cipher)
		Cipher.attach_vault(open_vault())
		return Cipher.encrypt("d", 1, "typed words")
	end

	helpers.it("seals and opens a value", function()
		with_cipher(function(Cipher, _, lines)
			local envelope = sealed(Cipher)
			helpers.assert_true(envelope ~= "typed words" and envelope ~= nil, tostring(envelope))
			helpers.assert_eq(Cipher.decrypt(envelope), "typed words")
			helpers.assert_eq(Isolated.count(lines, "error"), 0)
		end)
	end)

	for label, case in pairs({
		["gives no bytes"] = { "no_bytes", "", "Native encryption refused." },
		["gives something else than bytes"] = { "no_bytes", 7, "Native encryption refused." },
		["cannot encode them"] = { "no_encoding", true, "Native ciphertext encoding refused." },
	}) do
		helpers.it("says when it " .. label, function()
			with_cipher(function(Cipher, world, lines)
				world[case[1]] = case[2]
				helpers.assert_eq(sealed(Cipher), "typed words", "nothing is lost")
				helpers.assert_eq(Isolated.count(lines, "error", case[3]), 1)
			end)
		end)
	end

	helpers.it("answers empty, and says why, for a value it cannot open", function()
		with_cipher(function(Cipher, world, lines)
			local envelope = sealed(Cipher)
			world.native.decode_base64 = function() return nil end
			helpers.assert_eq(Cipher.decrypt(envelope), "")
			helpers.assert_eq(Isolated.count(lines, "error", "invalid Base64"), 1)
			world.native.decode_base64 = function() return "#x" end
			world.no_plaintext = true
			helpers.assert_eq(Cipher.decrypt(envelope), "")
			helpers.assert_eq(Isolated.count(lines, "error", "Native decryption refused."), 1)
		end)
	end)

	helpers.it("without native AES keeps the clear value and reads no envelope", function()
		with_cipher(function(Cipher, world, lines)
			local envelope = sealed(Cipher)
			world.native.available = false
			helpers.assert_eq(Cipher.encrypt("d", 2, "more words"), "more words")
			helpers.assert_eq(Isolated.count(lines, "error", "Native AES unavailable."), 1)
			helpers.assert_eq(Cipher.decrypt(envelope), "")
			helpers.assert_eq(Isolated.count(lines, "warn", "native AES unavailable"), 1)
			helpers.assert_eq(Isolated.count(lines, "error", "Native AES unavailable."), 1, "a read is no write failure")
		end)
	end)
end)
