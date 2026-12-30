--- _shared/tests/lua/metrics/transfer/row_format_edge_contract.lua

--- ==============================================================================
--- MODULE: Ledger Row Edges Contract
--- DESCRIPTION:
--- What the shared corpus of ledger rows does not reach: the limits of a row
--- decision, what is refused, and the metadata a reader never needs.
--- ==============================================================================

local M = {}

local Rows = require("metrics.engine.journal.row_format")

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local function raises(why, fn, ...)
		local ok, failure = pcall(fn, ...)
		helpers.assert_true(not ok and tostring(failure):find(why, 1, true) ~= nil,
			why .. " expected, got " .. tostring(failure))
	end

	helpers.describe("metrics.engine.journal.row_format: the limits of a row", function()
		helpers.it("calls a row full from its size on, and takes only a count", function()
			helpers.assert_eq(Rows.is_full(0), false)
			helpers.assert_eq(Rows.is_full(Rows.MAX_EVENTS - 1), false)
			helpers.assert_eq(Rows.is_full(Rows.MAX_EVENTS), true)
			for _, count in ipairs({ -1, "3", false }) do raises("count must be a non-negative number", Rows.is_full, count) end
		end)

		helpers.it("never cuts before the first key of a row", function()
			local long = Rows.IDLE_CUT_MS
			for _, count in ipairs({ 0, -1 }) do
				helpers.assert_eq(Rows.cuts_before(count, long, "2026-01-01", "2026-01-02"), false, count)
			end
			helpers.assert_eq(Rows.cuts_before(nil, long, "a", "b"), false)
			helpers.assert_eq(Rows.cuts_before(1, long, "a", "a"), true)
			helpers.assert_eq(Rows.cuts_before(1, long - 1, "a", "a"), false)
			helpers.assert_eq(Rows.cuts_before(1, 0, "a", "b"), true)
			helpers.assert_eq(Rows.cuts_before(1, nil, nil, nil), false)
		end)

		helpers.it("dates a row by the day of its first key, to the day only", function()
			local sizes, dates = Rows.segment({
				{ token = "a", gap_ms = 0, at = "2026-01-02 10:00:00.000" },
				{ token = "b", gap_ms = 1, at = "2026-01-02 23:00:00.000" },
				{ token = "c", gap_ms = 1, at = "2026-01-03 00:00:00.000" },
			})
			helpers.assert_eq(sizes, { 2, 1 })
			helpers.assert_eq(dates, { "2026-01-02 10:00:00.000", "2026-01-03 00:00:00.000" })
			local undated_sizes, undated = Rows.segment({ { token = "a", gap_ms = 0 } })
			helpers.assert_eq({ undated_sizes, undated }, { { 1 }, { "" } })
			helpers.assert_eq({ Rows.segment({}) }, { {}, {} })
		end)

		helpers.it("compares the whole date and nothing past it", function()
			local function sizes(first, second)
				return (Rows.segment({ { token = "a", gap_ms = 0, at = first }, { token = "b", gap_ms = 0, at = second } }))
			end
			helpers.assert_eq(sizes("2026-05-05 10:00:00.000", "3026-05-05 10:00:00.000"), { 1, 1 })
			helpers.assert_eq(sizes("2026-05-05 10:00:00.000", "2026-05-05T10:00:01.000"), { 2 })
		end)

		helpers.it("opens no empty row when the context changes after a closing key", function()
			local sizes = Rows.segment({ { token = "\n", gap_ms = 0, context = "a" }, { token = "b", gap_ms = 0, context = "c" } })
			helpers.assert_eq(sizes, { 1, 1 })
		end)

		helpers.it("refuses keys it cannot cut", function()
			raises("row_format.segment: keys must be an array", Rows.segment, "abc")
			raises("row_format.segment: key 2 has no token", Rows.segment, { { token = "a" }, { token = 4 } })
		end)
	end)

	helpers.describe("metrics.engine.journal.row_format: the metadata kept", function()
		helpers.it("keeps a source only on a generated key that names one", function()
			helpers.assert_eq(Rows.compact_meta({ s = true, st = "llm" }), { s = 1, st = "llm" })
			helpers.assert_eq(Rows.compact_meta({ s = 1, st = "" }), { s = 1 })
			helpers.assert_eq(Rows.compact_meta({ s = 1, st = 7 }), { s = 1 })
			helpers.assert_eq(Rows.compact_meta({ s = false, st = "llm" }), {})
			helpers.assert_eq(Rows.compact_meta({ erase = 1 }), {})
			helpers.assert_eq(Rows.compact_meta({ erase = true }), {})
			helpers.assert_eq(Rows.compact_meta(nil), {})
			helpers.assert_eq(Rows.compact_meta("meta"), {})
		end)

		helpers.it("names the keys outside the schema, sorted", function()
			helpers.assert_eq(Rows.unknown_meta_keys({ s = 1, zeta = 1, alpha = 2, [3] = true, kc = 0 }),
				{ "3", "alpha", "zeta" })
			helpers.assert_eq(Rows.unknown_meta_keys(nil), {})
			helpers.assert_eq(Rows.unknown_meta_keys("abc"), {})
		end)
	end)
end

return M
