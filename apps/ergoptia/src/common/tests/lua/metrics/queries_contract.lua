--- common/tests/lua/metrics/queries_contract.lua

--- Exercises the generated named-query renderer (`keystats.queries`) that the
--- macOS and Linux keystats readers render their SQL through: every query
--- renders in both dialects, the two dialects differ only in how a TEXT column
--- is projected, and a misuse fails instead of producing other SQL. The query
--- RESULTS are proven against a SQLite fixture by the JS catalogue test.
--- Registered by the macOS and Linux suites.
local M = {}

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers, vectors_path)
	local Queries = require("metrics.engine.queries")
	local WHERE = " WHERE date >= '2026-10-01'"

	--- Every parameter a query declares: the filter, and for the n-gram
	--- queries the family table and the filter's connective; a ledger row
	--- brings its columns and literals.
	local function params_for(name, where)
		local values = { where = where, table = "ngram_chars", conjunction = where == "" and " WHERE " or " AND ",
			columns = "device_id, id", literals = "'here', 1" }
		local out = {}
		for _, param in ipairs(Queries.params(name)) do out[param] = values[param] end
		return out
	end

	--- The filter-driven reads: no typed slot and a SELECT. Writes and keyed
	--- statements are replayed from the shared vectors below.
	local function reads()
		local out = {}
		for _, name in ipairs(Queries.names()) do
			if #Queries.slots(name) == 0
				and Queries.render(name, "native", params_for(name, "")):sub(1, 7) == "SELECT " then
				out[#out + 1] = name
			end
		end
		return out
	end

	helpers.describe("keystats named queries (shared contract)", function()
		helpers.it("renders every query in both dialects with the caller's filter spliced in", function()
			local names = reads()
			helpers.assert_true(#names > 0, "the catalogue must declare queries")
			for _, name in ipairs(names) do
				for _, dialect in ipairs(Queries.DIALECTS) do
					local sql = Queries.render(name, dialect, params_for(name, WHERE))
					helpers.assert_true(sql:sub(1, 7) == "SELECT ", name .. " renders a SELECT")
					helpers.assert_true(sql:sub(-1) == ";", name .. " renders one terminated statement")
					local count, at = 0, 1
					while true do
						local found = sql:find(WHERE, at, true)
						if not found then break end
						count, at = count + 1, found + #WHERE
					end
					-- A query without a filter parameter (the revision read) has nothing to splice.
					local takes_filter = false
					for _, param in ipairs(Queries.params(name)) do
						if param == "where" then takes_filter = true end
					end
					helpers.assert_true(count >= 1 or not takes_filter, name .. " splices the filter")
					helpers.assert_true(not sql:find("{{", 1, true), name .. " leaves no placeholder")
				end
			end
		end)

		helpers.it("projects TEXT columns raw in-process and through json_quote for the CLI", function()
			for _, name in ipairs(reads()) do
				local native = Queries.render(name, "native", params_for(name, ""))
				local cli = Queries.render(name, "cli_json", params_for(name, ""))
				for _, column in ipairs(Queries.text_columns(name)) do
					helpers.assert_true(cli:find(" AS " .. column .. "_json", 1, true) ~= nil,
						name .. " CLI dialect names " .. column .. "_json")
					helpers.assert_true(not native:find(column .. "_json", 1, true),
						name .. " in-process dialect keeps " .. column)
				end
				if #Queries.text_columns(name) == 0 then
					helpers.assert_eq(cli, native, name .. " has no text column, so one spelling")
				end
			end
		end)

		helpers.it("refuses an unknown name, an unknown dialect and a wrong parameter set", function()
			local function refused(...)
				return not pcall(Queries.render, ...)
			end
			helpers.assert_true(refused("manifest.unknown", "native", { where = "" }), "unknown name")
			helpers.assert_true(refused("manifest.app_day", "templates", { where = "" }), "unknown dialect")
			helpers.assert_true(refused("manifest.app_day", "native", {}), "missing parameter")
			helpers.assert_true(refused("manifest.app_day", "native", { where = 1 }), "non-string parameter")
			helpers.assert_true(refused("manifest.app_day", "native", { where = "", extra = "" }), "undeclared parameter")
		end)

		helpers.it("renders every write vector to the exact SQL the JS reference renders", function()
			local Json = require("core.text.engine.json")
			local handle = assert(io.open(vectors_path, "rb"))
			local decoded = assert(Json.decode(handle:read("*a")))
			handle:close()
			local seen = {}
			for _, vector in ipairs(decoded.vectors) do
				helpers.assert_eq(Queries.render(vector.name, vector.dialect, vector.values), vector.sql,
					vector.name .. " (" .. vector.dialect .. ")")
				seen[vector.name .. "/" .. vector.dialect] = true
			end
			for _, name in ipairs(Queries.names()) do
				if #Queries.slots(name) > 0 or Queries.render(name, "native", params_for(name, "")):sub(1, 7) ~= "SELECT " then
					for _, dialect in ipairs(Queries.DIALECTS) do
						helpers.assert_true(seen[name .. "/" .. dialect], name .. " has a " .. dialect .. " vector")
					end
				end
			end
		end)

		helpers.it("refuses a missing, mistyped or non-finite slot value", function()
			local function refused(values)
				return not pcall(Queries.render, "meta.set", "native", values)
			end
			helpers.assert_true(refused({ key = "k" }), "missing value")
			helpers.assert_true(refused({ key = "k", value = 1 }), "number for a text slot")
			helpers.assert_true(refused({ key = "k", value = "v", extra = "x" }), "undeclared slot")
			helpers.assert_true(refused({ key = "k", value = "v", other = "x" }), "undeclared slot")
			local tried = 0
			for _, name in ipairs(Queries.names()) do
				local values, number = params_for(name, ""), nil
				for _, slot in ipairs(Queries.slots(name)) do
					values[slot.name] = slot.kind == "s" and "text" or 1
					if slot.kind ~= "s" then number = slot.name end
				end
				if number then
					tried = tried + 1
					helpers.assert_true(pcall(Queries.render, name, "native", values), name .. " takes a number")
					for _, wrong in ipairs({ "1", 0 / 0, math.huge, -math.huge }) do
						values[number] = wrong
						local ok, err = pcall(Queries.render, name, "native", values)
						helpers.assert_true(not ok and tostring(err):find(number .. " must be a finite number", 1, true) ~= nil,
							name .. " " .. tostring(wrong))
					end
				end
			end
			helpers.assert_true(tried > 0, "some query writes a number")
		end)

		helpers.it("splices a filter holding pattern characters verbatim", function()
			local tricky = " WHERE app = '%1 {{where}} %%'"
			local sql = Queries.render("manifest.titles", "native", { where = tricky })
			helpers.assert_true(sql:find(tricky, 1, true) ~= nil, "the filter reaches the SQL unchanged")
		end)
	end)
end

return M
