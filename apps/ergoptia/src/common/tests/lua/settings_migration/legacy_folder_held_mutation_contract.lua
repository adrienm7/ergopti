--- common/tests/lua/settings_migration/legacy_folder_held_mutation_contract.lua

--- ==============================================================================
--- MODULE: Legacy Folder Held Entries Contract
--- DESCRIPTION:
--- Which entries go back when a report holds several, which removed folders are
--- recreated for them, and where a path inside or beside a former folder is.
--- ==============================================================================

local Migration = require("settings.engine.migration.legacy_folder_migration_core")
local Rows = require("settings.engine.migration.legacy_folder_rows")

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local eq = helpers.assert_eq
	helpers.describe("legacy folder held entries", function()
		helpers.it("answers nothing below a folder for the folder itself or a sibling", function()
			eq({ Rows.below("/h/old", "/h/old") == nil, Rows.below("/h/old/", "/h/old") == nil,
				Rows.below("/h/older", "/h/old") == nil, Rows.below("/h/old/a", "/h/old") }, { true, true, true, "/a" })
		end)

		helpers.it("moves back one entry and recreates only the folder it needs", function()
			local first, second = { from = "/h/a/x", to = "/h/new/x" }, { from = "/h/b/y", to = "/h/new/y" }
			local report = { moved = { first, second }, backed_up = {}, kept = {}, removed = { "/h/other", "/h/b" } }
			local made = {}
			Rows.move_back(report, second, { make_dir = function(dir) made[#made + 1] = dir; return true end,
				rename = function() return true end })
			eq({ made, report.removed, report.kept }, { { "/h/b" }, { "/h/other" }, {} })
			eq({ report.moved, report.restored }, { { first }, { { from = "/h/new/y", to = "/h/b/y" } } })
		end)

		helpers.it("sends a former folder on once a single entry left it", function()
			local step = { from_dir = "/h/old", to_dir = "/h/new" }
			local report = { moved = { { from = "/h/old/x", to = "/h/new/x" } }, backed_up = {}, kept = {}, removed = {} }
			local relocated, holder = Migration.relocated(report, "/h/old", { step })
			eq({ relocated, rawequal(holder, step) }, { "/h/new", true })
		end)

		helpers.it("sends a former folder on although its emptied remains could not be removed", function()
			local step = { from_dir = "/h/old", to_dir = "/h/new" }
			local report = { moved = { { from = "/h/old/x", to = "/h/new/x" } }, backed_up = {}, removed = {},
				kept = { { from = "/h/old", to = "/h/old", reason = "remove_failed" } } }
			eq({ Migration.relocated(report, "/h/old", { step }) }, { "/h/new", step })
		end)

		helpers.it("leaves a former folder nothing left, and names one no more that only its emptied remains hold", function()
			local step = { from_dir = "/h/old", to_dir = "/h/new" }
			local removed = { moved = {}, backed_up = {}, kept = {}, removed = { "/h/other" } }
			eq({ Migration.relocated(removed, "/h/old", { step }) }, {})
		end)

		helpers.it("follows an empty former folder the system would not remove", function()
			local step = { from_dir = "/h/old", to_dir = "/h/new" }
			local report = { moved = {}, backed_up = {}, removed = {},
				kept = { { from = "/h/old", to = "/h/old", reason = "remove_failed" } } }
			local rule = { key = "K", old = { "/h/old" }, new = "/h/new", source = "/h/old" }
			eq({ (Migration.relocated(report, "/h/old/", { step })), Migration.settle_rewrites({ rule }, report) },
				{ "/h/new", { rule } })
			report.kept[2] = { from = "/h/old/x", to = "/h/new/x", reason = "rename_failed" }
			eq({ Migration.relocated(report, "/h/old", { step }) == nil, Migration.settle_rewrites({ rule }, report) }, { true, {} })
		end)

		helpers.it("reads no value from a string with an unknown escape", function()
			eq(Migration.paths_value('K = "\\q00000041"\n', "K") == nil, true)
			eq(Migration.paths_value('K = "\\U00000041"\n', "K"), "A")
		end)
	end)
end
