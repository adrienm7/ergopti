--- tests/unit/diagnostics/adapters/test_foreign_ledger_framing_edges.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Framing And Admission Edges (macOS)
--- DESCRIPTION:
--- Where a quoted string or a comment ends, which short sizes and offsets are
--- admitted, a one byte proved prefix and the stage a late failure names.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.diagnostics.foreign_ledger_reader")

helpers.describe("foreign ledger snapshot: where a string or a comment ends", function()
	for _, case in ipairs({
		{ "an empty string", "x=''\nCOMMIT;\n" },
		{ "a doubled quote inside a string", "'a''x'\nCOMMIT;\n" },
		{ "an empty comment", "--\nCOMMIT;\n" },
	}) do
		helpers.it("commits after " .. case[1], function()
			local status, receipt = Ledger.verify(case[2])
			helpers.assert_eq(status, "ready")
			helpers.assert_eq(receipt.applied_to, #case[2])
		end)
	end

	helpers.it("opens a string that follows a lone dash", function()
		for _, source in ipairs({ "a-'\nCOMMIT;\n", "a'-\nCOMMIT;\n", "a-x'\nCOMMIT;\n" }) do
			local _, receipt = Ledger.verify(source)
			helpers.assert_eq(receipt, { chunk = "", uncommitted = true }, source)
		end
	end)

	helpers.it("keeps a string that opens right after a COMMIT line", function()
		local committed = "a\nCOMMIT;\n"
		local _, receipt = Ledger.verify(committed .. "'\nCOMMIT;\n")
		helpers.assert_eq(receipt.applied_to, #committed)
	end)
end)

helpers.describe("foreign ledger snapshot: small sizes, offsets and prefixes", function()
	helpers.it("admits an empty source and an odd offset", function()
		Ledger.with("", function(adapter)
			local reader = adapter.open("/ledger", 0, 0)
			helpers.assert_eq({ reader.status, reader.active }, { "new", false })
			helpers.assert_true(adapter.close(reader))
			helpers.assert_true(adapter.close(reader), "closing twice stays settled")
			helpers.assert_eq(reader.chunks, {})
		end)
		Ledger.with("abc", function(adapter)
			helpers.assert_eq(adapter.open("/ledger", 3, 1).status, "new")
		end)
	end)

	helpers.it("proves a prefix of one byte and one that is the whole source", function()
		local batch = "a\nCOMMIT;\n"
		for _, prefix in ipairs({ "a", batch }) do
			Ledger.with(batch, function(adapter, _, digest)
				local status, receipt = adapter.advance(adapter.open("/ledger", #batch, #prefix, digest.for_bytes(prefix)))
				helpers.assert_eq(status, "ready")
				if prefix == batch then
					helpers.assert_eq(receipt, { chunk = "", uncommitted = false })
				else
					helpers.assert_eq({ receipt.offset, receipt.chunk }, { 1, batch:sub(2) })
				end
			end)
		end
	end)
end)

helpers.describe("foreign ledger snapshot: the stage of a late failure", function()
	local batch = "a\nCOMMIT;\n"

	helpers.it("reads nothing past the source and names a short second read", function()
		Ledger.with(batch, function(adapter, world)
			local reader = adapter.open("/ledger", #batch, 0)
			local real = reader.handle.read
			reader.handle.read = function(self, count)
				if #world.reads == 1 then return "" end
				return real(self, count)
			end
			local status, stage = adapter.advance(reader)
			helpers.assert_eq({ status, stage }, { "failed", "read" })
			helpers.assert_eq(world.reads, { #batch })
		end)
	end)

	helpers.it("names a digest that cannot be allocated for the second pass", function()
		Ledger.with(batch, function(adapter, world)
			local reader = adapter.open("/ledger", #batch, 0)
			world.no_hash = true
			local status, stage = adapter.advance(reader)
			helpers.assert_eq({ status, stage }, { "failed", "hash" })
			helpers.assert_eq(world.reads, { #batch })
		end)
	end)
end)
