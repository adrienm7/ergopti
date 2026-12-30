--- tests/unit/updater/engine/install/test_signature_refusals.lua

--- ==============================================================================
--- MODULE: Update Signature Refusals
--- DESCRIPTION:
--- Every way a downloaded bundle's signature can fail ends in a closed refusal
--- with words a person can read: a record that cannot be written, a key that is
--- not the policy's curve, an OpenSSL that cannot be used. The OpenSSL objects
--- one verification allocates are all given back.
--- ==============================================================================

local helpers = require("tests.helpers")

local Json = require("core.text.engine.json")
local Base64 = require("core.lifecycle.engine.compat.base64")

local LIBRARY = "core.network.engine.openssl_library"
local MODULE = "updater.engine.asset_signature"

local function read_vectors()
	local path = helpers.driver_root() .. "/../_shared/tests/corpus/updater/asset_signature_vectors.json"
	local handle = assert(io.open(path, "rb"))
	local raw = handle:read("*a")
	handle:close()
	return Json.decode(raw)
end

local V = read_vectors()

local Signature = helpers.load_module(MODULE)
local Gate = helpers.load_module("updater.engine.signature_gate")

local function record()
	return assert(Signature.record(V.record_header, V.valid.name, V.valid.size, V.valid.sha256))
end

local function policy(overrides)
	local copy = {
		schema_version = 1, algorithm = "ecdsa-p256-sha256", signature_bytes = 64,
		record_header = V.record_header, signature_suffix = ".sig",
		public_key_spki_base64 = V.public_key_spki_base64, enforcement = "required",
	}
	for key, value in pairs(overrides or {}) do copy[key] = value end
	return copy
end

--- Runs the verifier over a substituted OpenSSL owner.
local function with_library(owner, body)
	local real = require(LIBRARY)
	package.loaded[LIBRARY] = owner(real)
	package.loaded[MODULE] = nil
	local ok, failure = pcall(body, require(MODULE))
	package.loaded[LIBRARY] = real
	package.loaded[MODULE] = nil
	if not ok then error(failure, 0) end
end

--- The real library, counting what is allocated and freed; `answers` replaces calls.
local function counting(counts, answers)
	return function(real)
		local proxy = setmetatable({}, { __index = function(_, name)
			return function(...)
				counts[name] = (counts[name] or 0) + 1
				if answers and answers[name] then return answers[name](real, ...) end
				return real.library[name](...)
			end
		end })
		return { ffi = real.ffi, library = proxy, declare = real.declare }
	end
end

local function verify(Module)
	return Module.verify(V.public_key_spki_base64, record(), V.valid.signature_base64)
end

local function gate_over(decoded, evaluate, read_error)
	local lines = {}
	local function log(level)
		return function(tag, format, ...) lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(format, ...) end
	end
	local verifier = evaluate and {
		admit_policy = function(value) return value end,
		evaluate = evaluate,
	} or Signature
	return Gate.new({
		verifier = verifier, read_policy = function() return decoded, read_error end,
		asset_name = V.valid.name, logger = { info = log("info"), warn = log("warn"), error = log("error") },
	}), lines
end

helpers.describe("update signature refusals", function()
	helpers.it("(signature-record) a record is written only from exact values", function()
		local digest = V.valid.sha256
		local cases = {
			{ { nil, "a", 1, digest }, "bad_policy" }, { { "", "a", 1, digest }, "bad_policy" },
			{ { 7, "a", 1, digest }, "bad_policy" }, { { "h", 7, 1, digest }, "bad_name" },
			{ { "h", "a b", 1, digest }, "bad_name" }, { { "h", string.rep("a", 129), 1, digest }, "bad_name" },
			{ { "h", "a", "1", digest }, "bad_size" }, { { "h", "a", -1, digest }, "bad_size" },
			{ { "h", "a", 1.5, digest }, "bad_size" }, { { "h", "a", 1, 7 }, "bad_digest" },
			{ { "h", "a", 1, digest .. "a" }, "bad_digest" }, { { "h", "a", 1, digest:sub(2) }, "bad_digest" },
			{ { "h", "a", 1, string.rep("g", 64) }, "bad_digest" },
			{ { "h", "a", 1, "A" .. digest:sub(2) }, "bad_digest" },
		}
		for _, case in ipairs(cases) do
			local written, reason = Signature.record(case[1][1], case[1][2], case[1][3], case[1][4])
			helpers.assert_nil(written)
			helpers.assert_eq(reason, case[2])
		end
		helpers.assert_eq(Signature.record("h", string.rep("a", 128), 0, digest),
			"h\n" .. string.rep("a", 128) .. "\n0\n" .. digest .. "\n")
	end)

	helpers.it("(signature-der) each half is a minimal unsigned DER integer", function()
		local raw = "\0\0" .. string.rep("\1", 30) .. string.rep("\0", 32)
		helpers.assert_eq(Signature.raw_to_der(raw), "\48\35\2\30" .. string.rep("\1", 30) .. "\2\1\0")
		raw = string.rep("\127", 32) .. string.rep("\0", 31) .. "\128"
		helpers.assert_eq(Signature.raw_to_der(raw), "\48\38\2\32" .. string.rep("\127", 32) .. "\2\2\0\128")
		helpers.assert_nil(Signature.raw_to_der(raw .. "\0"))
		helpers.assert_nil(Signature.raw_to_der(raw:sub(2)))
		helpers.assert_nil(Signature.raw_to_der(nil))
	end)

	helpers.it("(signature-policy) a policy with a missing field is not admitted", function()
		for _, broken in ipairs({
			{ schema_version = 2 }, { algorithm = "ecdsa" }, { signature_bytes = 63 }, { record_header = 1 },
			{ signature_suffix = 1 }, { public_key_spki_base64 = 1 }, { enforcement = "" },
		}) do
			local admitted, reason = Signature.admit_policy(policy(broken))
			helpers.assert_nil(admitted)
			helpers.assert_eq(reason, "bad_policy")
		end
		helpers.assert_eq({ Signature.admit_policy("policy") }, { nil, "bad_policy" })
	end)

	helpers.it("(signature-record) an asset that cannot be signed stops a required policy", function()
		local asset = { name = V.valid.name, size = V.valid.size }
		helpers.assert_eq({ Signature.evaluate(policy(), asset, V.valid.signature_base64) },
			{ "refused", "bad_digest" })
		helpers.assert_eq({ Signature.evaluate(policy({ enforcement = "off" }), asset, V.valid.signature_base64) },
			{ "not_enforced", "bad_digest" })
		-- The public feed asks for "required" whatever the policy says.
		local gate = gate_over(policy({ enforcement = "off" }))
		helpers.assert_eq({ gate.decide(asset, V.valid.signature_base64, nil, true) },
			{ false, "update signature refused: the digest of the downloaded bundle is unusable" })
	end)

	helpers.it("(signature-key) a key that is not a P-256 public key is refused", function()
		-- A real 2048-bit RSA public key in SPKI form.
		local rsa = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAn3yB2sM0Lz7y0pC2B6lq"
		for _, key in ipairs({ "AAAA", rsa, "not base64", false }) do
			local ok, reason = Signature.verify(key, record(), V.valid.signature_base64)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "bad_key")
		end
		with_library(counting({}, { EVP_PKEY_is_a = function() return 0 end }), function(Module)
			helpers.assert_eq({ verify(Module) }, { false, "bad_key" })
		end)
		with_library(counting({}, { EVP_PKEY_get_group_name = function() return 0 end }), function(Module)
			helpers.assert_eq({ verify(Module) }, { false, "bad_key" })
		end)
	end)
end)

helpers.describe("update signature refusals", function()
	helpers.it("(signature-key) every name of the P-256 curve is accepted, no other", function()
		local ffi = require("ffi")
		local function named(curve)
			return counting({}, { EVP_PKEY_get_group_name = function(_, _, group, _, length)
				ffi.copy(group, curve)
				length[0] = #curve
				return 1
			end })
		end
		for curve, accepted in pairs({ prime256v1 = true, secp256r1 = true, ["P-256"] = true,
			secp384r1 = false, prime256v = false }) do
			with_library(named(curve), function(Module)
				helpers.assert_eq((verify(Module)), accepted, curve)
			end)
		end
	end)

	-- The decoder is strict today; the verifier still refuses a text that is not
	-- the canonical spelling, whatever a decoder tolerates.
	helpers.it("(signature-canonical) only the canonical spelling of a signature or key is accepted", function()
		local name = "core.lifecycle.engine.compat.base64"
		local real = require(name)
		package.loaded[name] = { encode = real.encode,
			decode = function(text) return real.decode((text:gsub("%s", ""))) end }
		package.loaded[MODULE] = nil
		local ok, failure = pcall(function()
			local Lenient = require(MODULE)
			local function refusal(key, signature) return { Lenient.verify(key, record(), signature) } end
			helpers.assert_eq(refusal(V.public_key_spki_base64, V.valid.signature_base64), { true })
			helpers.assert_eq(refusal(V.public_key_spki_base64, V.valid.signature_base64 .. " "),
				{ false, "malformed_signature" })
			helpers.assert_eq(refusal(V.public_key_spki_base64 .. " ", V.valid.signature_base64), { false, "bad_key" })
			helpers.assert_eq(refusal(nil, V.valid.signature_base64), { false, "bad_key" })
		end)
		package.loaded[name] = real
		package.loaded[MODULE] = nil
		helpers.assert_true(ok, tostring(failure))
	end)

	helpers.it("(signature-key) a curve name OpenSSL failed to report is not trusted", function()
		local ffi = require("ffi")
		with_library(counting({}, { EVP_PKEY_get_group_name = function(_, _, group, _, length)
			ffi.copy(group, "prime256v1")
			length[0] = 10
			return 0
		end }), function(Module)
			helpers.assert_eq({ verify(Module) }, { false, "bad_key" })
		end)
	end)

	helpers.it("(signature-words) a policy refused without a reason is called invalid", function()
		local gate = Gate.new({
			verifier = { admit_policy = function() return nil end, evaluate = function() return "verified" end },
			read_policy = function() return {} end, asset_name = "a",
			logger = { info = function() end, warn = function() end, error = function() end },
		})
		helpers.assert_eq({ gate.decide({}, nil, nil) },
			{ false, "update signature policy invalid: the signing policy file is invalid" })
	end)

	helpers.it("(signature-native) without a usable OpenSSL nothing is accepted", function()
		local owners = {
			function(real) return { library = real.library, declare = real.declare } end,
			function(real) return { ffi = real.ffi, declare = real.declare } end,
			function(real) return { ffi = real.ffi, library = real.library, declare = function() return false end } end,
		}
		for _, owner in ipairs(owners) do
			with_library(owner, function(Module)
				helpers.assert_eq({ verify(Module) }, { false, "no_native" })
			end)
		end
	end)
end)

helpers.describe("update signature refusals", function()
	helpers.it("(signature-native) each key and digest context allocated is freed", function()
		local ffi = require("ffi")
		local function run(answers, expected, key)
			local counts = {}
			with_library(counting(counts, answers), function(Module)
				helpers.assert_eq((Module.verify(key or V.public_key_spki_base64, record(),
					V.valid.signature_base64)), expected)
			end)
			return counts
		end
		local counts = run(nil, true)
		helpers.assert_eq({ counts.EVP_PKEY_free, counts.EVP_MD_CTX_new, counts.EVP_MD_CTX_free }, { 1, 1, 1 })
		counts = run({ EVP_PKEY_is_a = function() return 0 end }, false)
		helpers.assert_eq(counts.EVP_PKEY_free, 1, "a key of another kind")
		local extended = Base64.encode(assert(Base64.decode(V.public_key_spki_base64)) .. "x")
		counts = run(nil, false, extended)
		helpers.assert_eq(counts.EVP_PKEY_free, 1, "a key with trailing bytes")
		counts = run({ EVP_DigestVerifyInit = function() return 0 end }, false)
		helpers.assert_eq({ counts.EVP_PKEY_free, counts.EVP_MD_CTX_free }, { 1, 1 })
		helpers.assert_nil(counts.EVP_DigestVerify, "no verification on a context that refused")
		counts = run({ EVP_MD_CTX_new = function() return ffi.cast("void *", nil) end,
			EVP_DigestVerifyInit = function() error("a null context was initialized") end }, false)
		helpers.assert_nil(counts.EVP_MD_CTX_free, "nothing to free")
	end)

	helpers.it("(signature-words) every refusal reaches the user in words", function()
		local words = {
			no_signature = "the release publishes no signature for the bundle",
			malformed_signature = "the published signature is malformed",
			bad_key = "the verification key of the signing policy is unusable",
			no_native = "OpenSSL is not available to verify the signature",
			mismatch = "the signature does not match the downloaded bundle",
			bad_policy = "the signing policy file is invalid",
			required_without_key = "the signing policy requires a signature but holds no key",
			bad_name = "the bundle name cannot be signed",
			bad_size = "the size of the downloaded bundle is unknown",
			bad_digest = "the digest of the downloaded bundle is unusable",
			new_reason = "new_reason",
		}
		for reason, text in pairs(words) do
			local gate, lines = gate_over({}, function() return "refused", reason end)
			helpers.assert_eq({ gate.decide({}, "signature", nil) }, { false, "update signature refused: " .. text })
			helpers.assert_eq(lines[1], "error updater.signature Update refused: " .. text .. ".")
		end
	end)

	helpers.it("(signature-words) an unreadable policy says why it is refused", function()
		local gate = gate_over(nil, nil, nil)
		helpers.assert_eq({ gate.decide({}, nil, nil) },
			{ false, "update signature policy invalid: the signing policy file is invalid" })
		gate = gate_over(nil, nil, "disk gone")
		helpers.assert_eq({ gate.decide({}, nil, nil) }, { false, "update signature policy invalid: disk gone" })
		gate = gate_over({ schema_version = 9 })
		helpers.assert_eq({ gate.decide({}, nil, nil) },
			{ false, "update signature policy invalid: the signing policy file is invalid" })
		gate = gate_over(policy({ public_key_spki_base64 = "", enforcement = "off" }))
		helpers.assert_eq({ gate.decide({}, nil, nil, true) }, { false, "update signature refused: the signing policy "
			.. "holds no key, so a release read from the public feed cannot be verified" })
		helpers.assert_true(gate.max_body_bytes >= 89 and gate.max_body_bytes <= 4096,
			"a published signature is read up to 4 KiB, no more")
	end)
end)

helpers.describe("update signature refusals", function()
	helpers.it("(signature-gate) refuses to be built without its dependencies", function()
		local log = { info = function() end, warn = function() end, error = function() end }
		local complete = { verifier = Signature, read_policy = function() end, asset_name = "a", logger = log }
		helpers.assert_true(Gate.new(complete).decide ~= nil)
		for _, missing in ipairs({ "verifier", "read_policy", "asset_name", "logger" }) do
			local deps = {}
			for name, value in pairs(complete) do deps[name] = value end
			deps[missing] = nil
			local ok, reason = pcall(Gate.new, deps)
			helpers.assert_eq(ok, false, missing)
			helpers.assert_contains(reason, "signature_gate: bad dependencies")
		end
		local ok, reason = pcall(Gate.new, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "signature_gate: bad dependencies")
	end)
end)

helpers.describe("update signature refusals", function()
	helpers.it("(signature-alphabet) text that is not Base64 never reaches the decoder", function()
		local name = "core.lifecycle.engine.compat.base64"
		local real, seen = package.loaded[name], {}
		package.loaded[name] = { encode = real.encode,
			decode = function(text) seen[#seen + 1] = text; return real.decode(text) end }
		package.loaded[MODULE] = nil
		local fresh = require(MODULE)
		local answer = { fresh.verify("aaaa", record(), "not base64!") }
		package.loaded[name] = real
		package.loaded[MODULE] = nil
		helpers.assert_eq(answer, { false, fresh.REFUSALS.malformed_signature })
		helpers.assert_eq(seen, {})
	end)
end)
