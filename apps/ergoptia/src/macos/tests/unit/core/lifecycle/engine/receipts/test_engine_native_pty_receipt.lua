-- tests/unit/core/lifecycle/engine/receipts/test_engine_native_pty_receipt.lua

--- ==============================================================================
--- MODULE: Native Bootstrap PTY Receipt Exact Contract
--- DESCRIPTION:
--- A bootstrap releases its process ownership only on one exact closed receipt:
--- each accepted shape, then every single deviation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.lifecycle.engine.core.native_pty_receipt")

local Fixture = require("tests.unit.core.lifecycle.engine.receipts.receipt_fixture")

local NONCE, changed = Fixture.NONCE, Fixture.changed
local FIELDS = { "version", "nonce", "state", "group_retired", "guardian_reaped", "pty_eof",
	"handles_closed", "status_valid", "exit_status", "worker_status", "source_admitted" }
local CLOSURES = { "group_retired", "guardian_reaped", "pty_eof", "handles_closed", "status_valid" }

local function proof(changes)
	return changed({ version = 1, nonce = NONCE, state = "retired", group_retired = true, guardian_reaped = true,
		pty_eof = true, handles_closed = true, status_valid = true, exit_status = 0, worker_status = 0,
		source_admitted = true }, changes)
end

local f = Fixture.new(Receipt, FIELDS, proof)
local retired, all_refused = f.retired, f.all_refused

helpers.describe("native PTY receipt bytes (engine-pty-receipt)", f.shared_refusals)

helpers.describe("native PTY retirement receipt (engine-pty-receipt)", function()
	helpers.it("accepts success and a closed failure, up to the largest status", function()
		helpers.assert_eq(retired(proof()), true)
		helpers.assert_eq(retired(proof({ worker_status = 255, exit_status = 255, source_admitted = false })), true)
		helpers.assert_eq(retired(proof({ worker_status = 1, exit_status = 3 })), true)
	end)

	helpers.it("refuses a caller without an exact nonce and an exit byte", function()
		all_refused({
			{ proof({ nonce = "absent" }), { nonce = "absent" } },
			{ proof({ nonce = 36 }), { nonce = 36 } },
			{ proof({ nonce = "" }), { nonce = "" } },
			{ proof({ nonce = "a b" }), { nonce = "a b" } },
			{ proof({ worker_status = 256 }) },
			{ proof({ worker_status = -1 }) },
			{ proof({ worker_status = 1.5 }) },
			{ proof(), { status = "0" } },
		})
	end)

	helpers.it("refuses any missing, unknown or contradicting receipt field", function()
		local cases = {
			{ proof({ extra = true }) },
			{ proof({ source_admitted = "absent" }) },
			{ proof({ version = 2 }) },
			{ proof({ version = "1" }) },
			{ proof({ nonce = "87654321-abcd-4321-abcd-123456789abc" }) },
			{ proof({ state = "pending" }) },
			{ proof({ exit_status = 256, worker_status = 1 }) },
			{ proof({ exit_status = "0", worker_status = 1 }) },
			{ proof({ worker_status = 3 }), { status = 4 } },
			{ proof({ source_admitted = 1, worker_status = 1 }) },
		}
		for _, closure in ipairs(CLOSURES) do
			cases[#cases + 1] = { proof({ [closure] = false, worker_status = 1 }) }
			cases[#cases + 1] = { proof({ [closure] = 1, worker_status = 1 }) }
		end
		all_refused(cases)
	end)

	helpers.it("never reports success without a zero exit from an admitted source", function()
		all_refused({
			{ proof({ exit_status = 1 }) },
			{ proof({ source_admitted = false }) },
		})
	end)
end)
