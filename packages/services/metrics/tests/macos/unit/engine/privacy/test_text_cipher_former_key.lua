--- tests/unit/metrics/engine/privacy/test_text_cipher_former_key.lua

--- ==============================================================================
--- MODULE: The Key Of The Rows Stored Before The Vault (macOS)
--- DESCRIPTION:
--- The identifier this Mac's older rows were sealed under comes from one shell
--- command: when it reads anything else, those rows can never be opened again.
--- What works is not reported as a refusal, and a derivation says that it ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local OpenVault = require("tests.lua.metrics.open_vault")
local quote = require("core.text.engine.utils_core").shell_quote

local CIPHER = "metrics.engine.privacy.text_cipher"
local OWNED = { CIPHER, "core.logger.engine.logger", "core.process.adapters.shell_runner", "core.crypto.crypto",
	"core.crypto.aes_cbc" }

local KEY = string.rep("ab", 32)
local UUID = "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"

--- What ioreg prints of the platform device, the identifier among other values.
local PLATFORM_DEVICE = '+-o Mac16,1  <class IOPlatformExpertDevice, id 0x100000226>\n    {\n'
	.. '      "IOPlatformSerialNumber" = "C02SERIAL"\n      "IOPlatformUUID" = "' .. UUID .. '"\n'
	.. '      "manufacturer" = <"Apple Inc.">\n    }\n'

--- Runs the identifier command with ioreg's answer given in its place.
--- @return string output
local function run_on_a_mac(command)
	local replaced, reads = command:gsub("^/usr/sbin/ioreg [^|]*", function()
		return "printf %s " .. quote(PLATFORM_DEVICE) .. " "
	end)
	helpers.assert_eq(reads, 1, "the identifier is read from ioreg")
	local pipe = assert(io.popen(replaced .. " 2>&1", "r"))
	local output = pipe:read("a")
	pipe:close()
	return output
end

--- @param scenario function fn(cipher, world); world = { logs, identifier }
local function with_cipher(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local world = { logs = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "error" }) do
			logger[level] = function(source)
				world.logs[#world.logs + 1] = level
				world.source = source
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = {
			exec = run_on_a_mac,
			exec_private_stdin = function(_, identifier)
				world.identifier = identifier
				return "key=" .. KEY .. "\n"
			end,
		}
		package.loaded["core.crypto.crypto"] = { sha256 = function() return string.rep("0", 64) end }
		package.loaded["core.crypto.aes_cbc"] = {
			encrypt = function() return "cGF5bG9hZA==" end, decrypt = function() return "typed" end,
		}
		scenario(require(CIPHER), world)
	end)
end

helpers.describe("the key of the older rows", function()
	helpers.it("is made from the hardware identifier alone", function()
		with_cipher(function(cipher, world)
			helpers.assert_eq(cipher.legacy_available(), true)
			helpers.assert_eq(world.identifier, UUID)
		end)
	end)

	helpers.it("is announced, then said to be derived and to be kept", function()
		with_cipher(function(cipher, world)
			cipher.legacy_available()
			helpers.assert_eq(world.logs, { "start", "success", "success" })
			helpers.assert_true(world.source:find("text_cipher", 1, true) ~= nil, world.source)
		end)
	end)

	helpers.it("opens an older row without reporting anything", function()
		with_cipher(function(cipher, world)
			cipher.legacy_available()
			world.logs = {}
			helpers.assert_eq(cipher.decrypt(TextCrypto.wrap(string.rep("0", 32), "cGF5bG9hZA==")), "typed")
			helpers.assert_eq(world.logs, {})
		end)
	end)
end)

helpers.describe("a value sealed by the open vault", function()
	helpers.it("is not reported as refused", function()
		with_cipher(function(cipher, world)
			OpenVault.attach(cipher)
			local stored = cipher.encrypt("mac", 1, "typed")
			helpers.assert_true(type(stored) == "string" and stored ~= "typed", "the value is sealed")
			helpers.assert_eq(world.logs, {})
		end)
	end)
end)
