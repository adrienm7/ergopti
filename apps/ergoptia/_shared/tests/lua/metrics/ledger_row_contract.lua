--- _shared/tests/lua/metrics/ledger_row_contract.lua

--- ==============================================================================
--- MODULE: Ledger Row Format Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/keystats/ledger_row_vectors.json on the shared
--- Lua rule, for both Lua drivers; the Windows suite replays the same file on
--- its AHK mirror. Holds the segmentation, the rows' dates, the control-token spelling, the
--- compact keystroke metadata and the bytes a keystroke costs in events_json.
--- ==============================================================================

local M = {}

-- LuaJIT, which runs the Linux suite, has no built-in utf8 library.
local utf8_lib = (type(utf8) == "table" and utf8.codes and utf8.char) and utf8
	or require("core.lifecycle.engine.compat.utf8")

--- Expands the corpus runs into the keys the rule reads.
--- @param runs table Array of { text|token, gap_ms, context, at }.
--- @return table keys Array of { token, gap_ms, context }.
local function expand(runs)
	local keys = {}
	for _, run in ipairs(runs) do
		if run.token then
			keys[#keys + 1] = { token = run.token, gap_ms = run.gap_ms, context = run.context, at = run.at }
		else
			for _, code in utf8_lib.codes(run.text) do
				keys[#keys + 1] = { token = utf8_lib.char(code), gap_ms = run.gap_ms, context = run.context }
			end
		end
	end
	return keys
end

--- Sorted "key=value" pairs of a flat table, comparable as one string.
local function flat(value)
	local parts = {}
	for key, item in pairs(value) do parts[#parts + 1] = tostring(key) .. "=" .. tostring(item) end
	table.sort(parts)
	return table.concat(parts, ",")
end

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
--- @param env table { vectors = decoded ledger_row_vectors.json, encode = the driver's events_json encoder }
function M.register(helpers, env)
	local RowFormat = require("metrics.engine.journal.row_format")
	local vectors = env.vectors

	helpers.describe("ledger row format", function()
		helpers.it("runs the corpus format", function()
			helpers.assert_eq(RowFormat.FORMAT_VERSION, vectors.format_version)
		end)

		helpers.it("cuts every corpus sequence into its rows", function()
			for _, vector in ipairs(vectors.segment) do
				helpers.assert_eq(table.concat((RowFormat.segment(expand(vector.runs))), ","),
					table.concat(vector.rows, ","), vector.name)
			end
		end)

		helpers.it("dates every row by its first key and cuts it at midnight", function()
			for _, vector in ipairs(vectors.dated) do
				local sizes, dates = RowFormat.segment(expand(vector.runs))
				helpers.assert_eq(table.concat(sizes, ","), table.concat(vector.rows, ","), vector.name)
				helpers.assert_eq(table.concat(dates, ","), table.concat(vector.dates, ","), vector.name)
			end
		end)

		helpers.it("records every control character as its marker", function()
			for _, vector in ipairs(vectors.tokens) do
				helpers.assert_eq(RowFormat.canonical_token(vector.raw), vector.token, vector.raw)
			end
		end)

		helpers.it("keeps only the compact metadata", function()
			for _, vector in ipairs(vectors.meta) do
				local compact = RowFormat.compact_meta(vector["in"])
				helpers.assert_eq(flat(compact), flat(vector.out), vector.name)
				helpers.assert_eq(#RowFormat.unknown_meta_keys(compact), 0, vector.name)
			end
		end)

		helpers.it("holds a keystroke under the events_json bytes bound", function()
			local events = {}
			for _, run in ipairs(vectors.bytes.runs) do
				local meta = RowFormat.compact_meta(run.meta)
				if run.token then
					events[#events + 1] = { run.token, run.delay, meta }
				else
					for _, code in utf8_lib.codes(run.text) do
						events[#events + 1] = { utf8_lib.char(code), run.delay, meta }
					end
				end
			end
			local bytes = #env.encode(events)
			local bound = RowFormat.MAX_EVENTS_JSON_BYTES_PER_KEYSTROKE * #events
			helpers.assert_true(bytes <= bound,
				string.format("%d bytes for %d keystrokes exceed %d", bytes, #events, bound))
		end)
	end)
end

return M
