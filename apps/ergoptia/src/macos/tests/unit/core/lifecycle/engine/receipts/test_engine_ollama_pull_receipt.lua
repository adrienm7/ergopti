-- tests/unit/core/lifecycle/engine/receipts/test_engine_ollama_pull_receipt.lua

--- ==============================================================================
--- MODULE: Managed Ollama Pull Receipt Exact Contract
--- DESCRIPTION:
--- A pull releases its daemon work only on one exact retirement proof: each
--- accepted shape, then every single deviation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.lifecycle.engine.core.managed_ollama_pull_receipt")

local Fixture = require("tests.unit.core.lifecycle.engine.receipts.receipt_fixture")

local NONCE, changed = Fixture.NONCE, Fixture.changed
local OPERATION, COMMIT = string.rep("a1", 16), string.rep("b2", 20)
local BINARY, ASSET = string.rep("c3", 32), string.rep("d4", 32)

local FIELDS = { "version", "nonce", "state", "worker_status", "source_admitted", "listener_bound",
	"request_reaped", "daemon_operation_retired", "operation", "source_commit", "binary_sha256", "asset_sha256" }

local function admitted(changes)
	return changed({ version = 1, nonce = NONCE, state = "retired", worker_status = 0, source_admitted = true,
		listener_bound = true, request_reaped = true, daemon_operation_retired = true, operation = OPERATION,
		source_commit = COMMIT, binary_sha256 = BINARY, asset_sha256 = ASSET }, changes)
end

local function refused_before_submission(changes)
	return changed(admitted({ worker_status = 1, source_admitted = false, listener_bound = false, operation = "",
		source_commit = "", binary_sha256 = "", asset_sha256 = "" }), changes)
end

local f = Fixture.new(Receipt, FIELDS, admitted)
local retired, all_refused = f.retired, f.all_refused

helpers.describe("pull receipt bytes (engine-pull-receipt)", f.shared_refusals)

helpers.describe("pull retirement receipt (engine-pull-receipt)", function()
	helpers.it("accepts an admitted proof and a refusal made before submission", function()
		helpers.assert_eq(retired(admitted()), true)
		helpers.assert_eq(retired(admitted({ worker_status = 255 })), true)
		helpers.assert_eq(retired(admitted({ worker_status = 3, operation = "" })), true)
		helpers.assert_eq(retired(refused_before_submission()), true)
	end)

	helpers.it("refuses a callback status outside the exit byte, matched by the proof or not", function()
		all_refused({
			{ admitted({ worker_status = 256 }) }, { admitted({ worker_status = -1 }) },
			{ admitted({ worker_status = 1.5 }) }, { admitted(), { status = "0" } },
			{ admitted({ worker_status = 3 }), { status = 4 } },
		})
	end)

	helpers.it("refuses a caller without an exact operation nonce", function()
		local punctuated = NONCE:sub(1, 35) .. "!"
		all_refused({
			{ admitted({ nonce = "absent" }), { nonce = "absent" } },
			{ admitted({ nonce = 36 }), { nonce = 36 } },
			{ admitted({ nonce = NONCE:sub(1, 35) }), { nonce = NONCE:sub(1, 35) } },
			{ admitted({ nonce = punctuated }), { nonce = punctuated } },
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

end)

helpers.describe("pull retirement provenance (engine-pull-receipt)", function()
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
