--- tests/unit/core/lifecycle/engine/receipts/test_engine_receipt_inherited_fields.lua

--- ==============================================================================
--- MODULE: Receipt Fields That Are Only Inherited
--- DESCRIPTION:
--- A receipt proves what it holds itself. A field its decoded table only answers
--- through a metatable is missing, whether or not another key takes its place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cleanup = require("core.lifecycle.engine.core.managed_ollama_cleanup_receipt")
local Pty = require("core.lifecycle.engine.core.native_pty_receipt")

local NONCE = "12345678-abcd-4321-abcd-123456789abc"
local ORIGINAL = "ABCDEF12-abcd-4321-abcd-123456789abc"
local OPERATION, COMMIT, HASH = string.rep("a1", 16), string.rep("b2", 20), string.rep("c3", 32)

--- Bytes that name each field of a proof once.
local function bytes(proof)
	local parts = {}
	for field in pairs(proof) do parts[#parts + 1] = '"' .. field .. '":0' end
	return "{" .. table.concat(parts, ",") .. "}"
end

--- The proof without its state, which a metatable still answers.
--- @param extra string|nil Key put in the place of the state.
local function inheriting(proof, extra)
	local own = {}
	for field, value in pairs(proof) do own[field] = value end
	own.state = nil
	if extra then own[extra] = true end
	return setmetatable(own, { __index = { state = proof.state } })
end

local READERS = {
	{ "the cleanup receipt", "unknown", { version = 1, nonce = NONCE, original_nonce = ORIGINAL, original_worker_status = 78,
		operation = OPERATION, authority_sha256 = HASH, window_sha256 = HASH, state = "retired", worker_status = 0,
		request_reaped = true, daemon_operation_retired = true, source_admitted = true, listener_bound = true },
		function(raw, decode)
			return Cleanup.receive(raw, decode, { nonce = NONCE, original_nonce = ORIGINAL, operation = OPERATION,
				authority_sha256 = HASH, window_sha256 = HASH }, 0) == "retired"
		end },
	{ "the original pending receipt", "unknown", { version = 1, nonce = ORIGINAL, state = "pending", worker_status = 78,
		source_admitted = true, listener_bound = true, request_reaped = true, daemon_operation_retired = false,
		operation = OPERATION, source_commit = COMMIT, binary_sha256 = HASH, asset_sha256 = HASH },
		function(raw, decode) return Cleanup.original_pending(raw, decode, ORIGINAL) ~= nil end },
	{ "the bootstrap receipt", nil, { version = 1, nonce = NONCE, state = "retired", group_retired = true, guardian_reaped = true,
		pty_eof = true, handles_closed = true, status_valid = true, exit_status = 0, worker_status = 0, source_admitted = true },
		function(raw, decode) return Pty.retired(raw, decode, NONCE, 0) end },
}

helpers.describe("receipt fields that are only inherited (engine-receipt-inherited)", function()
	for _, case in ipairs(READERS) do
		helpers.it("do not complete " .. case[1], function()
			local proof, read = case[3], case[4]
			helpers.assert_eq(read(bytes(proof), function() return proof end), true, "the whole proof")
			helpers.assert_eq(read(bytes(proof), function() return inheriting(proof, case[2]) end), false)
		end)
	end
end)
