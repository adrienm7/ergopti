--- tests/unit/core/crypto/test_crypto_digest_refusals.lua

--- ==============================================================================
--- MODULE: Native Digest Refusals
--- DESCRIPTION:
--- Every step of the hs.hash chain that can refuse or answer something that is
--- not a SHA-256 digest must give "", never a partial or foreign value: the
--- result is compared with stored hashes.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.crypto.crypto", "core.logger.engine.logger", "hs" }
local DIGEST = ("0123456789abcdef"):rep(4)

local function with_hash(hash, body)
	helpers.with_fresh_modules(MODULES, function()
		local errors = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, message) errors[#errors + 1] = { tag, message } end
		package.loaded["core.logger.engine.logger"] = logger
		local previous = rawget(_G, "hs")
		_G.hs = { hash = hash }
		local ok, err = xpcall(function() body(require("core.crypto.crypto"), errors) end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

--- A hash module whose digest object answers `value`; `broken` names the step
--- that answers nothing.
local function native(value, broken, seen)
	return { new = function(algorithm)
		if seen then seen.algorithm = algorithm end
		if broken == "new" then return nil end
		return { append = function(context, data)
			if seen then seen.data = data end
			if broken == "append" then return nil end
			return { finish = function()
				if broken == "finish" then return nil end
				return { value = function() return value end }
			end }
		end }
	end }
end

helpers.describe("crypto digest", function()
	helpers.it("hashes the exact bytes with SHA256 and lower-cases the answer", function()
		local seen = {}
		with_hash(native(DIGEST:upper(), nil, seen), function(Crypto)
			helpers.assert_eq(Crypto.sha256("a\0b"), DIGEST)
			helpers.assert_eq(seen, { algorithm = "SHA256", data = "a\0b" })
		end)
	end)

	local refused = {
		{ "no hash module", nil }, { "no constructor", {} }, { "no context", native(DIGEST, "new") },
		{ "a refused append", native(DIGEST, "append") }, { "a refused finish", native(DIGEST, "finish") },
		{ "no value", native(nil) }, { "a numeric value", native(7) }, { "63 characters", native(DIGEST:sub(2)) },
		{ "65 characters", native(DIGEST .. "0") }, { "a non-hex character", native("g" .. DIGEST:sub(2)) },
	}
	for _, case in ipairs(refused) do
		helpers.it("answers an empty string for " .. case[1], function()
			with_hash(case[2], function(Crypto, errors)
				helpers.assert_eq(Crypto.sha256("text"), "")
				helpers.assert_eq(Crypto.sha256_bytes("text"), "")
				helpers.assert_eq(errors, {}, "a clean refusal is not an unexpected error")
			end)
		end)
	end

	helpers.it("hashes nothing that is not a string", function()
		local seen = {}
		with_hash(native(DIGEST, nil, seen), function(Crypto)
			for _, value in ipairs({ 5, false, {} }) do
				helpers.assert_eq(Crypto.sha256(value), "")
				helpers.assert_eq(Crypto.sha256_bytes(value), "")
			end
			helpers.assert_eq(Crypto.sha256(nil), "")
			helpers.assert_eq(seen, {})
		end)
	end)
end)

helpers.describe("crypto digest: a raising native hash", function()
	local raising = { new = function() error("native") end }

	helpers.it("logs one line under the adapter's tag from each entry point", function()
		with_hash(raising, function(Crypto, errors)
			helpers.assert_eq(Crypto.sha256("text"), "")
			helpers.assert_eq(Crypto.sha256_bytes("text"), "")
			helpers.assert_eq(#errors, 2)
			for index, line in ipairs(errors) do
				helpers.assert_eq(line[1], "core.crypto.crypto", "line " .. index)
				helpers.assert_true(line[2] ~= "", "line " .. index)
			end
		end)
	end)
end)

return true
