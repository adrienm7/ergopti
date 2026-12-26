--- tests/unit/apps/test_encryptor_format.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Shared Format
--- DESCRIPTION:
--- The container constants are read from format.json: a missing or mistyped one
--- is refused before any file is converted, and the destination names, header
--- and OpenSSL arguments follow what the file says.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")

local SHARED = Paths.shared("apps/data/encryptor/format.json")

local function read(path) local f = assert(io.open(path, "rb")); local b = f:read("*a"); f:close(); return b end

--- Loads a format file holding this value.
local function load(value)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(type(value) == "string" and value or Json.encode(value))
	file:close()
	local ok, result = pcall(Core.load_format, path)
	os.remove(path)
	return ok, result
end

local function changed(key, value)
	local format = Json.decode(read(SHARED))
	format[key] = value
	return format
end

helpers.describe("Linux Encryptor shared format (encryptor-format)", function()
	helpers.it("reads the shared file by default", function()
		helpers.assert_eq(Core.load_format(), Json.decode(read(SHARED)))
		helpers.assert_eq(Core.load_format(SHARED), Core.load_format())
	end)

	helpers.it("refuses a format with a missing or mistyped constant", function()
		local text = { "magic", "envelope_magic", "mac_key_info", "cipher", "kdf_digest", "encrypted_extension",
			"decrypted_fallback_suffix", "mime_type", "mac" }
		local numbers = { "version", "kdf_id", "iterations", "salt_bytes", "iv_bytes", "mac_bytes" }
		local bad = {}
		for _, key in ipairs(text) do bad[#bad + 1] = changed(key, 7) end
		for _, key in ipairs(numbers) do bad[#bad + 1] = changed(key, "7") end
		bad[#bad + 1] = changed("mac", "hmac-sha1")
		bad[#bad + 1] = changed("mac_bytes", 20)
		bad[#bad + 1] = changed("mime_type", "text/plain")
		bad[#bad + 1] = changed("mime_type", "application/a b")
		bad[#bad + 1] = "[1]"
		bad[#bad + 1] = "4"
		for index, format in ipairs(bad) do
			local ok, err = load(format)
			helpers.assert_eq(ok, false, "case " .. index)
			helpers.assert_contains(err, "the shared Encryptor format is malformed", "case " .. index)
		end
	end)

	helpers.it("names the file it cannot read", function()
		local ok, err = pcall(Core.load_format, "/nowhere/format.json")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "cannot read /nowhere/format.json")
		local shared = Paths.shared
		Paths.shared = function() return nil end
		ok, err = pcall(Core.load_format)
		Paths.shared = shared
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "the shared Encryptor format is unavailable")
	end)

	helpers.it("decrypts a name ending in the extension, whatever its case", function()
		local format = Core.load_format()
		for _, case in ipairs({
			{ "/d/a.enc", "decrypt", "/d/a" }, { "/d/a.ENC", "decrypt", "/d/a" },
			{ "/d/.enc", "decrypt", "/d/.enc_decrypted" }, { ".enc", "decrypt", ".enc_decrypted" },
			{ "/d/a.encx", "encrypt", "/d/a.encx.enc" }, { "a", "encrypt", "a.enc" },
		}) do
			local mode, destination = Core.destination(format, case[1])
			helpers.assert_eq({ mode, destination }, { case[2], case[3] }, case[1])
		end
	end)

	helpers.it("spells the iteration count on four big-endian bytes", function()
		local format = { magic = "M", version = 3, kdf_id = 4, iterations = 0x01020304 }
		helpers.assert_eq(Core.header(format), "M\3\4\1\2\3\4")
	end)

	helpers.it("passes the input to OpenSSL only when there is one", function()
		local format = { cipher = "c", kdf = "k", iterations = 7, kdf_digest = "d" }
		helpers.assert_eq(Core.openssl_words(format, "encrypt", "/in", "/out", "/p"),
			{ "enc", "-e", "-c", "-k", "-iter", "7", "-md", "d", "-p", "-in", "/in", "-out", "/out", "-pass", "file:/p" })
		helpers.assert_eq(Core.openssl_words(format, "decrypt", nil, "/out", "/p"),
			{ "enc", "-d", "-c", "-k", "-iter", "7", "-md", "d", "-p", "-out", "/out", "-pass", "file:/p" })
	end)
end)
