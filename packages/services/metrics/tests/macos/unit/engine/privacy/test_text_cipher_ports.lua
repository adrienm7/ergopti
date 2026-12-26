--- tests/unit/metrics/engine/privacy/test_text_cipher_ports.lua

--- ==============================================================================
--- MODULE: Former-Key Derivation And Refusal Reporting (macOS)
--- DESCRIPTION:
--- Drives the macOS cipher ports over scripted process and AES adapters: the
--- hardware identifier is read without its spacing, no derivation runs without
--- it, and each refusal is reported without the value it concerned.
--- ==============================================================================

local helpers = require("tests.helpers")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local OpenVault = require("tests.lua.metrics.open_vault")

local OWNED = { "metrics.engine.privacy.text_cipher", "core.logger.engine.logger",
	"core.process.adapters.shell_runner", "core.crypto.crypto", "core.crypto.aes_cbc" }

local KEY = string.rep("ab", 32)
local SECRET = "private words"

local function with_cipher(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local world = { commands = {}, derivations = {}, errors = {}, uuid = "  UUID-1 \n",
			derived = "key=" .. KEY .. "\n" }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, template, ...) world.errors[#world.errors + 1] = string.format(template, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = {
			exec = function(command) world.commands[#world.commands + 1] = command return world.uuid end,
			exec_private_stdin = function(command, input)
				world.derivations[#world.derivations + 1] = { command = command, input = input }
				return world.derived, world.failure
			end,
		}
		package.loaded["core.crypto.crypto"] = { sha256 = function() return string.rep("0", 64) end }
		package.loaded["core.crypto.aes_cbc"] = {
			encrypt = function() return nil, "bad-input" end,
			decrypt = function() return nil, "bad-padding" end,
		}
		scenario(world, require("metrics.engine.privacy.text_cipher"))
	end)
end

helpers.describe("the former key", function()
	helpers.it("is derived from the bare hardware identifier", function()
		with_cipher(function(world, cipher)
			helpers.assert_eq(cipher.legacy_available(), true)
			helpers.assert_true(world.commands[1]:find("/usr/sbin/ioreg", 1, true) ~= nil)
			helpers.assert_eq(world.derivations[1].input, "UUID-1")
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	for _, case in ipairs({ { "nothing", "" }, { "only spacing", " \n " }, { "no text", false } }) do
		helpers.it("is not derived when the identifier read gives " .. case[1], function()
			with_cipher(function(world, cipher)
				world.uuid = case[2]
				helpers.assert_eq(cipher.legacy_available(), false)
				helpers.assert_eq(#world.derivations, 0)
				helpers.assert_eq(#world.errors, 1)
			end)
		end)
	end

	helpers.it("is not derived when the command cannot be composed", function()
		with_cipher(function(world, cipher)
			local compose = TextCrypto.derive_key_command
			TextCrypto.derive_key_command = function() return nil, "refused" end
			local ok, available = pcall(cipher.legacy_available)
			TextCrypto.derive_key_command = compose
			helpers.assert_true(ok)
			helpers.assert_eq(available, false)
			helpers.assert_eq(#world.derivations, 0)
			helpers.assert_true(world.errors[1]:find("refused", 1, true) ~= nil)
		end)
	end)

	helpers.it("reports why openssl gave no key", function()
		with_cipher(function(world, cipher)
			world.derived, world.failure = "", "exit 1"
			helpers.assert_eq(cipher.legacy_available(), false)
			helpers.assert_true(world.errors[1]:find("exit 1", 1, true) ~= nil)
		end)
	end)

	helpers.it("is derived again under another identifier command, and the default restored", function()
		with_cipher(function(world, cipher)
			cipher.legacy_available()
			cipher._set_machine_id_command("/bin/fake-id")
			cipher.legacy_available()
			helpers.assert_eq(world.commands[2], "/bin/fake-id")
			for _, value in ipairs({ "", 7, false }) do
				cipher._set_machine_id_command(value or nil)
				cipher.legacy_available()
				helpers.assert_eq(world.commands[#world.commands], world.commands[1])
			end
		end)
	end)
end)

helpers.describe("a refusal of the AES adapter", function()
	helpers.it("is reported on sealing, without the text", function()
		with_cipher(function(world, cipher)
			OpenVault.attach(cipher)
			cipher.encrypt("mac", 1, SECRET)
			local report = table.concat(world.errors, "\n")
			helpers.assert_true(report:find("bad-input", 1, true) ~= nil)
			helpers.assert_nil(report:find(SECRET, 1, true))
		end)
	end)

	helpers.it("is reported on reading a former value, which reads empty", function()
		with_cipher(function(world, cipher)
			local former = TextCrypto.wrap(string.rep("0", 32), "cGF5bG9hZA==")
			helpers.assert_eq(cipher.decrypt(former), "")
			helpers.assert_true(table.concat(world.errors, "\n"):find("bad-padding", 1, true) ~= nil)
		end)
	end)
end)
