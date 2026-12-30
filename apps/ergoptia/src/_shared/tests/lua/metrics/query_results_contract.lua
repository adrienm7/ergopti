--- _shared/tests/lua/metrics/query_results_contract.lua

--- Runs every filter-driven query of the keystats catalogue on a real SQLite
--- holding the shared fixture, and compares the rows with query_results.json. The
--- Windows suite and the JS catalogue test compare the same file: the renderer
--- contract proves the text of a query, this one what a driver reads with it.
local M = {}

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
--- @param env table { shared = function(relative) path, dialect = "native"|"cli_json",
---   with_store = function(script, body) body(rows) }: `script` builds the store and
---   `rows(sql)` returns decoded rows, SQL NULL being absent.
function M.register(helpers, env)
	local Json = require("core.text.engine.json")
	local Queries = require("metrics.engine.queries")

	local function read(relative)
		local file = assert(io.open(env.shared(relative), "rb"))
		local text = file:read("*a")
		file:close()
		return text
	end

	--- The rows as sorted lines: neither their order nor their columns' matters.
	local function canonical(rows)
		local lines = {}
		for _, row in ipairs(rows) do
			local cells = {}
			for column, value in pairs(row) do
				if not Json.is_null(value) then
					cells[#cells + 1] = column .. "=" .. (type(value) == "number" and string.format("%.6f", value)
						or string.format("%q", tostring(value)))
				end
			end
			table.sort(cells)
			lines[#lines + 1] = table.concat(cells, " ")
		end
		table.sort(lines)
		return lines
	end

	--- Gives back the text columns the command line dialect quotes.
	local function decode_texts(name, rows)
		for _, row in ipairs(rows) do
			for _, column in ipairs(Queries.text_columns(name)) do
				local quoted = row[column .. "_json"]
				row[column .. "_json"] = nil
				-- An array around it: a bare JSON string is no document for every codec.
				if quoted ~= nil then row[column] = Json.decode("[" .. quoted .. "]")[1] end
			end
		end
		return rows
	end

	helpers.describe("keystats query results (shared contract)", function()
		local expected = assert(Json.decode_lossless(read("tests/corpus/keystats/query_results.json")))
		local script = table.concat({ read("metrics/data/db/schema.sql"), read("metrics/data/db/media_schema.sql"),
			read("tests/corpus/keystats/query_fixture.sql") }, "\n")

		helpers.it("returns the expected rows of every query and filter (keystats-query-catalogue)", function()
			env.with_store(script, function(rows_of)
				local compared = 0
				for name, filters in pairs(expected.queries) do
					for filter, where in pairs(expected.filters) do
						local available = { where = where, table = "ngram_chars",
							conjunction = where == "" and " WHERE " or " AND " }
						local params = {}
						for _, param in ipairs(Queries.params(name)) do params[param] = available[param] end
						local rows = rows_of(Queries.render(name, env.dialect, params))
						if env.dialect == "cli_json" then rows = decode_texts(name, rows) end
						helpers.assert_eq(canonical(rows), canonical(filters[filter][env.dialect]), name .. " (" .. filter .. ")")
						compared = compared + #rows
					end
				end
				helpers.assert_true(compared > 0, "the fixture gives rows to compare")
			end)
		end)
	end)
end

return M
