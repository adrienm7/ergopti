--- _shared/tests/lua/settings_unused_keys/kept_bytes_mutation_contract.lua

--- ==============================================================================
--- MODULE: Unused Key Kept Bytes Contract
--- DESCRIPTION:
--- The bytes a removal keeps around what it cuts, and the refusal it answers
--- when the content cannot be scanned again between two of its passes.
--- ==============================================================================

local Engine = require("settings.engine.migration.unused_keys")

local BOM = "\239\187\191"

--- One listed key of a plain section.
local function listed(section, key) return { section = section, key = key, path = { section, key } } end

--- Runs body while the scan fails from its `from`-th call on.
local function with_failing_scan(from, body)
	local genuine, calls = Engine.scan_records, 0
	Engine.scan_records = function(source)
		calls = calls + 1
		if calls >= from then return nil, "the scan refused" end
		return genuine(source)
	end
	local ok, failure = pcall(body)
	Engine.scan_records = genuine
	assert(ok, failure)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local eq = helpers.assert_eq
	helpers.describe("unused keys (kept bytes and late refusals)", function()
		helpers.it("keeps the byte-order mark when the emptied header carried it", function()
			local only = { section = "old", key = "x", kind = "section", path = { "old", "x" } }
			eq({ Engine.remove_from_source(BOM .. "[old]\n# note\nx = 1\n[a]\nk = 1\n", { only }) },
				{ BOM .. "# note\n[a]\nk = 1\n", 1 })
		end)

		helpers.it("answers the refused scan of a second pass instead of raising", function()
			with_failing_scan(2, function()
				eq({ Engine.remove_from_source("[a]\nold = 1\n", { listed("a", "old") }) }, { nil, "the scan refused" })
			end)
			with_failing_scan(2, function()
				local rows = { section = "a", key = "rows", path = { "a", "rows" } }
				eq({ Engine.remove_from_source("[[a.rows]]\nx = 1\n", { rows }) }, { nil, "the scan refused" })
			end)
		end)

		helpers.it("refuses, without raising, when the pass after a table array cannot scan", function()
			with_failing_scan(3, function()
				local rows = { section = "a", key = "rows", path = { "a", "rows" } }
				eq({ Engine.remove_from_source("[a]\nold = 1\n[[a.rows]]\nx = 1\n", { rows, listed("a", "old") }) },
					{ nil, "the scan refused" })
			end)
		end)

		helpers.it("refuses, without raising, when the pass after the whole roots cannot scan", function()
			local source = "[gone]\na = 1\n[kept]\nstale = 2\n"
			local preview = Engine.find({ path = "/c", whole_unread_roots = true,
				collect = function(_, mark) mark("kept", "used") end,
				read = function() return source, "ok" end })
			eq(#preview.keys, 2, "one whole root and one leaf")
			with_failing_scan(1, function()
				eq({ Engine.remove_from_source(source, preview.keys) }, { nil, "the scan refused" })
			end)
		end)

		helpers.it("names a copy of a path that ends in a separator", function()
			eq(Engine.backup_path("folder/", "s"), "folder/.backup-s")
			eq(Engine.backup_path("/x.d/", "s"), "/x.d/.backup-s", "a dot of the folder is no extension")
		end)

		helpers.it("touches nothing before any mark, the whole document included", function()
			eq(Engine.new_consumption().touches({}), false)
		end)
	end)
end
