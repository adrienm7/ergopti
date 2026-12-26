-- tests/unit/core/lifecycle/engine/test_engine_native_pty_receipt.lua

--- ==============================================================================
--- MODULE: Native Bootstrap PTY Receipt Exact Contract
--- DESCRIPTION:
--- A bootstrap releases its process ownership only on one exact closed receipt:
--- each accepted shape, then every single deviation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.lifecycle.engine.core.native_pty_receipt")

local NONCE = "12345678-abcd-4321-abcd-123456789abc"
local FIELDS = { "version", "nonce", "state", "group_retired", "guardian_reaped", "pty_eof",
	"handles_closed", "status_valid", "exit_status", "worker_status", "source_admitted" }
local CLOSURES = { "group_retired", "guardian_reaped", "pty_eof", "handles_closed", "status_valid" }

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

local function proof(changes)
	return changed({ version = 1, nonce = NONCE, state = "retired", group_retired = true, guardian_reaped = true,
		pty_eof = true, handles_closed = true, status_valid = true, exit_status = 0, worker_status = 0,
		source_admitted = true }, changes)
end

local function retired(value, changes)
	local args = changed({ raw = raw_of(), decode = function() return value end, nonce = NONCE,
		status = type(value) == "table" and value.worker_status or 0 }, changes)
	return Receipt.retired(args.raw, args.decode, args.nonce, args.status)
end

local function all_refused(cases)
	for index, case in ipairs(cases) do
		helpers.assert_eq(retired(case[1], case[2]), false, "case " .. index)
	end
end

helpers.describe("native PTY retirement receipt (engine-pty-receipt)", function()
	helpers.it("accepts success and a closed failure, up to the largest receipt and status", function()
		helpers.assert_eq(retired(proof()), true)
		helpers.assert_eq(retired(proof({ worker_status = 255, exit_status = 255, source_admitted = false })), true)
		helpers.assert_eq(retired(proof({ worker_status = 1, exit_status = 3 })), true)
		local raw = raw_of() .. string.rep(" ", 4096 - #raw_of())
		helpers.assert_eq(Receipt.maximum_bytes, 4096)
		helpers.assert_eq(retired(proof(), { raw = raw }), true)
	end)

	helpers.it("refuses receipt bytes that are absent, oversized or escaped", function()
		local bytes = raw_of()
		all_refused({
			{ proof(), { raw = "absent" } },
			{ proof(), { raw = 12 } },
			{ proof(), { raw = bytes .. string.rep(" ", 4097 - #bytes) } },
			{ proof(), { raw = "\\" .. bytes } },
			{ proof(), { raw = bytes .. "\\" } },
		})
	end)

	helpers.it("refuses a caller without a plain decoder, an exact nonce and an exit byte", function()
		local callable = setmetatable({}, { __call = function() return proof() end })
		all_refused({
			{ proof(), { decode = callable } },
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

	helpers.it("refuses bytes that do not name every field exactly once", function()
		local twice, without = {}, {}
		for index, name in ipairs(FIELDS) do
			twice[#twice + 1] = name
			if index ~= 1 then without[#without + 1] = name end
		end
		twice[#twice + 1] = "version"
		all_refused({
			{ proof(), { raw = raw_of(twice) } },
			{ proof(), { raw = raw_of(without) } },
			{ proof(), { raw = (raw_of():gsub('"version":', 'x_version":')) } },
			{ proof(), { raw = (raw_of():gsub('"version":', '"version" ')) } },
		})
	end)

	helpers.it("refuses a decoder that raises or answers something else than a table", function()
		all_refused({
			{ proof(), { decode = function() error("malformed") end } },
			{ 7 }, { "proof" }, { false },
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
