--- tests/unit/core/crypto/test_digest_paths.lua

--- ==============================================================================
--- MODULE: SHA-256 Digest Path Tests
--- DESCRIPTION:
--- The adapter hashes through the native binding, or through the private
--- OpenSSL program when there is none. Every failure answers "" and is reported
--- once; the missing binding is reported once for the process, not per digest.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE, NATIVE, COMMAND, PROGRAMS = "core.crypto.crypto", "core.network.engine.openssl_digest",
	"core.network.engine.openssl_command", "settings.engine.preferences.owned_programs"
local HEX = ("0123456789abcdef"):rep(4)
local OPENSSL = "/private runtime/openssl"
local QUOTED = "'" .. OPENSSL .. "'"

--- Runs a case over a private adapter whose digest ports are replaced.
--- @param native table The binding { available, sha256? }.
--- @param exec function|nil The command runner's exec(command, input, options).
--- @param body function Called with (sha256, log, asked).
local function with_crypto(native, exec, body)
	local restore, Logger = helpers.keep_loaded({ MODULE, NATIVE, COMMAND, PROGRAMS }), require("core.logger.engine.shim")
	local native_error, native_warn, log, asked = Logger.error, Logger.warn, { error = {}, warn = {} }, {}
	Logger.error = function(tag, format, ...)
		-- Recorded, not asserted: a failure here would be caught and become the "".
		log.tag = tag
		log.error[#log.error + 1] = string.format(format, ...)
	end
	Logger.warn = function(_, format, ...) log.warn[#log.warn + 1] = string.format(format, ...) end
	package.loaded[NATIVE] = native
	package.loaded[COMMAND] = { exec = function(command, input, options)
		asked[#asked + 1] = { command = command, input = input, options = options }
		return exec(command, input, options)
	end }
	package.loaded[PROGRAMS] = { path = function(name)
		assert(name == "openssl", "unexpected program " .. tostring(name))
		return OPENSSL
	end }
	local ok, failure = pcall(function()
		package.loaded[MODULE] = nil
		body(require(MODULE).sha256, log, asked)
	end)
	Logger.error, Logger.warn = native_error, native_warn
	restore()
	if not ok then error(failure, 0) end
end

--- A command runner that answers one fixed output.
local function answering(output, reason)
	return function() return output, reason end
end

helpers.describe("sha256: native binding", function()
	helpers.it("answers the binding's digest and starts no program", function()
		with_crypto({ available = true, sha256 = function() return HEX end }, nil, function(sha256, log, asked)
			helpers.assert_eq(sha256("abc"), HEX)
			helpers.assert_eq({ #asked, #log.error, #log.warn }, { 0, 0, 0 })
		end)
	end)

	helpers.it("answers nothing and reports the reason when the binding refuses or raises", function()
		for _, sha256_port in ipairs({
			function() return nil, "EVP refused" end, function() error("EVP refused", 0) end,
		}) do
			with_crypto({ available = true, sha256 = sha256_port }, nil, function(sha256, log, asked)
				helpers.assert_eq(sha256("abc"), "")
				helpers.assert_eq({ #asked, #log.error, log.tag }, { 0, 1, MODULE })
				helpers.assert_contains(log.error[1], "EVP refused")
			end)
		end
	end)

	helpers.it("answers nothing for a value that is not a string, without hashing it", function()
		local calls = 0
		with_crypto({ available = true, sha256 = function() calls = calls + 1; return HEX end }, nil, function(sha256, log)
			for _, value in ipairs({ 12, false, {} }) do helpers.assert_eq(sha256(value), "") end
			helpers.assert_eq(sha256(nil), "")
			helpers.assert_eq({ calls, #log.error }, { 0, 0 })
		end)
	end)
end)

helpers.describe("sha256: private OpenSSL program", function()
	helpers.it("pipes text through printf and bytes with a NUL through base64, each under pipefail", function()
		with_crypto({ available = false }, answering("SHA2-256(stdin)= " .. HEX .. "\n"), function(sha256, log, asked)
			helpers.assert_eq(sha256("it's 100%"), HEX)
			helpers.assert_eq(asked[1], {
				command = "printf '%s' 'it'\\''s 100%' | " .. QUOTED .. " dgst -sha256 -hex 2>/dev/null",
				options = { pipefail = true },
			})
			helpers.assert_eq(sha256("\0a.b"), HEX)
			helpers.assert_eq(asked[2], {
				command = QUOTED .. " base64 -d -A | " .. QUOTED .. " dgst -sha256 -hex 2>/dev/null",
				input = "AGEuYg==", options = { pipefail = true },
			})
			helpers.assert_eq(#log.error, 0)
			helpers.assert_eq(#log.warn, 1, "the missing binding is reported once for the process")
		end)
	end)

	helpers.it("reads the digest under either label, whatever follows it", function()
		for _, output in ipairs({ "SHA2-256(stdin)= " .. HEX, "(stdin)= " .. HEX .. "\n", HEX .. " \r\n" }) do
			with_crypto({ available = false }, answering(output), function(sha256, log)
				helpers.assert_eq(sha256("abc"), HEX, output)
				helpers.assert_eq(#log.error, 0)
			end)
		end
	end)

	helpers.it("refuses output that holds no complete digest, and reports it once", function()
		for _, output in ipairs({
			"", "\n", "(stdin)= " .. HEX:sub(2), "(stdin)= " .. HEX .. "0", "(stdin)= " .. HEX:upper(), "(stdin)= " .. HEX .. " !",
		}) do
			with_crypto({ available = false }, answering(output), function(sha256, log)
				helpers.assert_eq(sha256("abc"), "", output)
				helpers.assert_eq(#log.error, 1, output)
				helpers.assert_contains(log.error[1], "malformed")
			end)
		end
	end)

	helpers.it("reports the program's refusal, with or without a reason", function()
		with_crypto({ available = false }, answering(nil, "status 7"), function(sha256, log)
			helpers.assert_eq(sha256("abc"), "")
			helpers.assert_eq(#log.error, 1)
			helpers.assert_contains(log.error[1], "status 7")
		end)
		with_crypto({ available = false }, answering(nil), function(sha256, log)
			helpers.assert_eq(sha256("abc"), "")
			helpers.assert_eq(#log.error, 1)
			helpers.assert_contains(log.error[1], "missing output")
		end)
	end)
end)
