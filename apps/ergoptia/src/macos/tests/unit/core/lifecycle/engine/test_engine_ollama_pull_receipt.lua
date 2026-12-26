-- tests/unit/core/lifecycle/engine/test_engine_ollama_pull_receipt.lua

--- ==============================================================================
--- MODULE: Managed Ollama Pull Receipt Exact Contract
--- DESCRIPTION:
--- A pull releases its daemon work only on one exact retirement proof: each
--- accepted shape, then every single deviation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.lifecycle.engine.core.managed_ollama_pull_receipt")

local NONCE = "12345678-abcd-4321-abcd-123456789abc"
local OPERATION, COMMIT = string.rep("a1", 16), string.rep("b2", 20)
local BINARY, ASSET = string.rep("c3", 32), string.rep("d4", 32)

local FIELDS = { "version", "nonce", "state", "worker_status", "source_admitted", "listener_bound",
	"request_reaped", "daemon_operation_retired", "operation", "source_commit", "binary_sha256", "asset_sha256" }

-- Exact receipt bytes name every field once; the injected decoder supplies the values.
local function raw_of(names)
	local parts = {}
	for _, name in ipairs(names or FIELDS) do parts[#parts + 1] = '"' .. name .. '":0' end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function changed(base, changes)
	for key, change in pairs(changes or {}) do
		if change == "absent" then base[key] = nil else base[key] = change end
	end
	return base
end

local function admitted(changes)
	return changed({ version = 1, nonce = NONCE, state = "retired", worker_status = 0, source_admitted = true,
		listener_bound = true, request_reaped = true, daemon_operation_retired = true, operation = OPERATION,
		source_commit = COMMIT, binary_sha256 = BINARY, asset_sha256 = ASSET }, changes)
end

local function refused_before_submission(changes)
	return changed(admitted({ worker_status = 1, source_admitted = false, listener_bound = false, operation = "",
		source_commit = "", binary_sha256 = "", asset_sha256 = "" }), changes)
end

local function retired(proof, changes)
	local args = changed({ raw = raw_of(), decode = function() return proof end, nonce = NONCE,
		status = type(proof) == "table" and proof.worker_status or 0 }, changes)
	return Receipt.retired(args.raw, args.decode, args.nonce, args.status)
end

local function all_refused(cases)
	for index, case in ipairs(cases) do
		helpers.assert_eq(retired(case[1], case[2]), false, "case " .. index)
	end
end

helpers.describe("pull retirement receipt (engine-pull-receipt)", function()
	helpers.it("accepts an admitted proof and a refusal made before submission", function()
		helpers.assert_eq(retired(admitted()), true)
		helpers.assert_eq(retired(admitted({ worker_status = 255 })), true)
		helpers.assert_eq(retired(admitted({ worker_status = 3, operation = "" })), true)
		helpers.assert_eq(retired(refused_before_submission()), true)
		local raw = raw_of() .. string.rep(" ", Receipt.maximum_bytes - #raw_of())
		helpers.assert_eq(retired(admitted(), { raw = raw }), true)
	end)

	helpers.it("refuses a callback status outside the exit byte, matched by the proof or not", function()
		all_refused({
			{ admitted({ worker_status = 256 }) }, { admitted({ worker_status = -1 }) },
			{ admitted({ worker_status = 1.5 }) }, { admitted(), { status = "0" } },
			{ admitted({ worker_status = 3 }), { status = 4 } },
		})
	end)

	helpers.it("refuses receipt bytes that are absent, oversized or escaped", function()
		local escaped = raw_of()
		all_refused({
			{ admitted(), { raw = "absent" } },
			{ admitted(), { raw = 12 } },
			{ admitted(), { raw = escaped .. string.rep(" ", Receipt.maximum_bytes + 1 - #escaped) } },
			{ admitted(), { raw = "\\" .. escaped } },
			{ admitted(), { raw = escaped .. "\\" } },
		})
	end)

	helpers.it("refuses a caller without a plain decoder and an exact operation nonce", function()
		local callable = setmetatable({}, { __call = function() return admitted() end })
		local punctuated = NONCE:sub(1, 35) .. "!"
		all_refused({
			{ admitted(), { decode = callable } },
			{ admitted({ nonce = "absent" }), { nonce = "absent" } },
			{ admitted({ nonce = 36 }), { nonce = 36 } },
			{ admitted({ nonce = NONCE:sub(1, 35) }), { nonce = NONCE:sub(1, 35) } },
			{ admitted({ nonce = punctuated }), { nonce = punctuated } },
		})
	end)

	helpers.it("refuses bytes that do not name every field exactly once", function()
		local twice, without, unquoted, bare = {}, {}, raw_of(), raw_of()
		for index, name in ipairs(FIELDS) do
			twice[#twice + 1] = name
			if index ~= 1 then without[#without + 1] = name end
		end
		twice[#twice + 1] = "version"
		unquoted = unquoted:gsub('"version":', 'x_version":')
		bare = bare:gsub('"version":', '"version" ')
		all_refused({
			{ admitted(), { raw = raw_of(twice) } },
			{ admitted(), { raw = raw_of(without) } },
			{ admitted(), { raw = unquoted } },
			{ admitted(), { raw = bare } },
		})
	end)

	helpers.it("refuses a decoder that raises or answers something else than a table", function()
		all_refused({
			{ admitted(), { decode = function() error("malformed") end } },
			{ 7 }, { "proof" }, { false },
		})
	end)

	helpers.it("refuses any missing, unknown or contradicting proof field", function()
		all_refused({
			{ admitted({ extra = true }) },
			{ admitted({ source_commit = "absent" }) },
			{ admitted({ version = 2 }) },
			{ admitted({ nonce = "87654321-abcd-4321-abcd-123456789abc" }) },
			{ admitted({ state = "pending" }) },
			{ admitted({ source_admitted = 1 }) },
			{ refused_before_submission({ listener_bound = 0 }) },
			{ admitted({ listener_bound = "yes" }) },
			{ admitted({ request_reaped = false }) },
			{ admitted({ daemon_operation_retired = false }) },
		})
	end)

	helpers.it("refuses an admitted source without its listener and exact provenance", function()
		local cases = { { admitted({ listener_bound = false }) } }
		for field, length in pairs({ source_commit = 40, binary_sha256 = 64, asset_sha256 = 64 }) do
			for _, value in ipairs({ "", string.rep("a", length - 1), string.rep("a", length + 1),
				string.rep("z", length), string.rep("A", length), length }) do
				cases[#cases + 1] = { admitted({ [field] = value }) }
			end
		end
		for _, operation in ipairs({ "a", string.rep("z", 32), string.rep("a", 33), 32 }) do
			cases[#cases + 1] = { admitted({ worker_status = 3, operation = operation }) }
		end
		all_refused(cases)
	end)

	helpers.it("refuses a proof without admission that still names daemon work", function()
		all_refused({
			{ refused_before_submission({ listener_bound = true }) },
			{ refused_before_submission({ operation = OPERATION }) },
			{ refused_before_submission({ source_commit = COMMIT }) },
			{ refused_before_submission({ binary_sha256 = BINARY }) },
			{ refused_before_submission({ asset_sha256 = ASSET }) },
		})
	end)

	helpers.it("never reports success without an admitted operation", function()
		all_refused({
			{ refused_before_submission({ worker_status = 0 }) },
			{ admitted({ operation = "" }) },
		})
	end)
end)
