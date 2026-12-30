-- tests/unit/core/lifecycle/engine/receipts/receipt_fixture.lua

--- ==============================================================================
--- MODULE: Retirement Receipt Fixture
--- DESCRIPTION:
--- The refusals every exact retirement receipt owes, over a reader with one
--- proof table, its field names and an injected decoder.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.NONCE = "12345678-abcd-4321-abcd-123456789abc"

--- Applies changes to a proof; the value "absent" removes the field.
function M.changed(base, changes)
	for key, change in pairs(changes or {}) do
		if change == "absent" then base[key] = nil else base[key] = change end
	end
	return base
end

--- Binds the refusals to one receipt module.
--- @param receipt table Module exposing retired(raw, decode, nonce, status) and maximum_bytes.
--- @param fields table Every field name, the first one being "version".
--- @param proof function (changes) -> an accepted proof table.
function M.new(receipt, fields, proof)
	local f = {}

	--- Exact receipt bytes name every field once; the decoder supplies the values.
	function f.raw_of(names)
		local parts = {}
		for _, name in ipairs(names or fields) do parts[#parts + 1] = '"' .. name .. '":0' end
		return "{" .. table.concat(parts, ",") .. "}"
	end

	function f.retired(value, changes)
		local args = M.changed({ raw = f.raw_of(), decode = function() return value end, nonce = M.NONCE,
			status = type(value) == "table" and value.worker_status or 0 }, changes)
		return receipt.retired(args.raw, args.decode, args.nonce, args.status)
	end

	function f.all_refused(cases)
		for index, case in ipairs(cases) do
			helpers.assert_eq(f.retired(case[1], case[2]), false, "case " .. index)
		end
	end

	--- The bytes, the decoder and the one-key-each rules, inside the caller's describe.
	function f.shared_refusals()
		helpers.it("accepts bytes up to the maximum size", function()
			local raw = f.raw_of() .. string.rep(" ", receipt.maximum_bytes - #f.raw_of())
			helpers.assert_eq(receipt.maximum_bytes, 4096)
			helpers.assert_eq(f.retired(proof(), { raw = raw }), true)
		end)

		helpers.it("refuses receipt bytes that are absent, oversized or escaped", function()
			local bytes = f.raw_of()
			f.all_refused({
				{ proof(), { raw = "absent" } },
				{ proof(), { raw = 12 } },
				{ proof(), { raw = bytes .. string.rep(" ", 4097 - #bytes) } },
				{ proof(), { raw = "\\" .. bytes } },
				{ proof(), { raw = bytes .. "\\" } },
			})
		end)

		helpers.it("refuses bytes that do not name every field exactly once", function()
			local twice, without = {}, {}
			for index, name in ipairs(fields) do
				twice[#twice + 1] = name
				if index ~= 1 then without[#without + 1] = name end
			end
			twice[#twice + 1] = fields[1]
			f.all_refused({
				{ proof(), { raw = f.raw_of(twice) } },
				{ proof(), { raw = f.raw_of(without) } },
				{ proof(), { raw = (f.raw_of():gsub('"version":', 'x_version":')) } },
				{ proof(), { raw = (f.raw_of():gsub('"version":', '"version" ')) } },
			})
		end)

		helpers.it("refuses a decoder that is not a plain function, raises or answers no table", function()
			local callable = setmetatable({}, { __call = function() return proof() end })
			f.all_refused({
				{ proof(), { decode = callable } },
				{ proof(), { decode = function() error("malformed") end } },
				{ 7 }, { "proof" }, { false },
			})
		end)
	end

	return f
end

return M
