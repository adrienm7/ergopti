--- tests/unit/metrics/engine/storage/test_export_rollover_facts.lua

--- ==============================================================================
--- MODULE: Typing Ledger Facts: Ids, Rollovers And Refusals
--- DESCRIPTION:
--- What the ledger scan answers about a device's typing rows: which ids are
--- committed, where each day's id range ends, and which shapes it refuses to
--- read rather than reset a counter on a guess.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
local Export = helpers.load_with_stubs("metrics.engine.reader.export")

local ROLL = "-- ROLL\n"

local function is_rollover(text) return text:find("^%-%- ROLL") ~= nil end

local function insert(id, device)
	return "INSERT OR IGNORE INTO events_typing (device_id, id, app) VALUES ('" .. (device or "d") .. "', "
		.. id .. ", 'x');\n"
end

local function batch(body) return "BEGIN TRANSACTION;\n" .. body .. "COMMIT;\n" end

local function facts_of(ledger, collect)
	return Export._typing_rollover_boundaries(ledger, "'d'", collect ~= false, is_rollover)
end

helpers.describe("typing ledger facts", function()
	helpers.it("answers the committed ids and each rollover's last id", function()
		local ledger = batch(insert(1) .. insert(2)) .. ROLL .. batch(insert(3)) .. ROLL .. ROLL
			.. batch(insert(4)) .. "BEGIN TRANSACTION;\n" .. insert(9)
		local facts = facts_of(ledger)
		helpers.assert_eq(facts.ids, { [1] = true, [2] = true, [3] = true, [4] = true })
		helpers.assert_eq(facts.max_id, 4, "a torn batch is not committed")
		helpers.assert_eq(facts.cutoffs, { 2, 3 }, "one cutoff per id range")
		helpers.assert_eq(facts.has_markers, true)
		helpers.assert_eq(facts.unreadable, false)
		helpers.assert_nil(facts.regression)
		helpers.assert_eq(next(facts_of(ledger, false).ids), nil, "ids are collected only on request")
	end)

	helpers.it("counts a torn tail's rollover only when the tail starts with it", function()
		local done = batch(insert(1))
		local rolled = facts_of(done .. ROLL)
		helpers.assert_eq({ rolled.has_markers, rolled.cutoffs }, { true, { 1 } })
		local torn = facts_of(done .. "BEGIN TRANSACTION;\n" .. ROLL)
		helpers.assert_eq(torn.has_markers, false)
	end)

	helpers.it("ignores a rollover inside a transaction or a typed text", function()
		local facts = facts_of("BEGIN TRANSACTION;\n" .. ROLL .. insert(1) .. "COMMIT;\n"
			.. "SELECT 'a\n" .. ROLL .. "';\n")
		helpers.assert_eq(facts.has_markers, false)
		helpers.assert_eq(facts.ids, { [1] = true })
	end)

	helpers.it("withdraws every reset when ids restart after a rollover", function()
		local head = batch(insert(5)) .. ROLL
		local facts = facts_of(head .. batch(insert(5) .. insert(6)))
		helpers.assert_eq(facts.cutoffs, {})
		helpers.assert_eq({ facts.regression.id, facts.regression.bound }, { 5, 5 })
		helpers.assert_eq(facts.ids, { [5] = true, [6] = true })
		local torn = facts_of(head .. "BEGIN TRANSACTION;\n" .. insert(5))
		helpers.assert_nil(torn.regression, "an uncommitted restart proves nothing")
		helpers.assert_eq(torn.cutoffs, { 5 })
	end)

	helpers.it("ignores rows of other tables and other statements", function()
		local facts = facts_of(batch("INSERT INTO events_system (a) VALUES (1),(2);\n"
			.. "UPDATE events_typing SET id = 1;\nINSERT OR REPLACE INTO events_typing (device_id, id, app) VALUES "
			.. "( 'd' , 7 , 'a(b;c)');\n"))
		helpers.assert_eq(facts.unreadable, false)
		helpers.assert_eq(facts.ids, { [7] = true })
	end)

end)

helpers.describe("typing ledger refusals", function()
	local refused = {
		{ row = "INSERT OR FAIL INTO events_typing (device_id, id, app) VALUES ('d', 1, 'a');\n",
			why = "unrecognised INSERT header" },
		{ row = "INSERT INTO events_typing (id, device_id) VALUES (1, 'd');\n", why = "unrecognised INSERT header" },
		{ row = "INSERT INTO main.events_typing (device_id, id, app) VALUES ('d', 1, 'a');\n",
			why = "unrecognised INSERT header" },
		{ row = "INSERT INTO\n", why = "unrecognised INSERT header" },
		{ row = "INSERT INTO events_typing (device_id, id, app) VALUES ('d', 1, 'a'),('d', 2, 'b');\n",
			why = "multi-row typing INSERT" },
		{ row = insert(1, "other"), why = "unreadable typing device or id" },
		{ row = insert("-1"), why = "unreadable typing device or id" },
		{ row = insert("1.5"), why = "unreadable typing device or id" },
		{ row = "INSERT INTO events_typing (device_id, id, app) VALUES ('d' 1, 'x');\n",
			why = "unreadable typing device or id" },
		{ row = "/* " .. insert(1) .. "*/\n", why = "block comment" },
	}
	for index, case in ipairs(refused) do
		helpers.it("refuses unreadable shape " .. index .. " once a rollover depends on it", function()
			local head = batch(insert(1)) .. ROLL
			local facts, reason = facts_of(head .. batch(case.row))
			helpers.assert_nil(facts)
			helpers.assert_true(reason:find(case.why, 1, true) ~= nil, reason)
			local at = tonumber(reason:match("at byte (%d+)%)"))
			helpers.assert_true(at > #head, "the byte named is inside the refused batch")
			local markerless = facts_of(batch(case.row))
			helpers.assert_eq(markerless.unreadable, true, "without a rollover the ledger is still read")
		end)
	end

	helpers.it("still reads a committed ledger whose torn tail is unreadable", function()
		local facts = facts_of(batch(insert(1)) .. ROLL .. "INSERT INTO\n")
		helpers.assert_eq(facts.unreadable, false)
		helpers.assert_eq(facts.cutoffs, { 1 })
	end)

	helpers.it("calls the pace once per scanned slice", function()
		local paces = 0
		local ledger = batch("-- " .. string.rep("x", 40000) .. "\n")
		Export._typing_rollover_boundaries("SELECT " .. string.rep("1", 40000) .. ";\n", "'d'", false,
			is_rollover, function() paces = paces + 1 end)
		helpers.assert_eq(paces, 2)
		helpers.assert_eq(pcall(Export._typing_rollover_boundaries, ledger, "'d'", false, nil), false)
		helpers.assert_eq(pcall(Export._typing_rollover_boundaries, ledger, "'d'", false, is_rollover, 1), false)
	end)
end)

--- Loads the export module over a scripted running application.
local function categories(info, path)
	local module
	helpers.with_fresh_modules({ "metrics.engine.reader.export", "platform.focus.running_application",
		"core.i18n.engine.i18n" }, function()
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["platform.focus.running_application"] = { by_name = function()
			return { path = function() return path end }
		end }
		module = helpers.load_with_stubs("metrics.engine.reader.export", {
			application = { infoForBundlePath = function() return info end },
		})
	end)
	return module
end

helpers.describe("app category names", function()
	helpers.it("translates a known category and capitalizes an unknown one", function()
		for raw, label in pairs({
			["public.app-category.social-networking"] = "app_category.social",
			["public.app-category.developer-tools"] = "app_category.development",
			["public.app-category.healthcare-fitness"] = "app_category.health",
			["public.app-category.board-games"] = "app_category.games",
			["public.app-category.garden-tools"] = "Garden tools",
		}) do
			local Module = categories({ LSApplicationCategoryType = raw }, "/Applications/A.app")
			helpers.assert_eq(Module.get_native_app_category("A"), label)
		end
	end)

	helpers.it("falls back to the general label when the bundle says nothing usable", function()
		for _, info in ipairs({ { LSApplicationCategoryType = "" }, { LSApplicationCategoryType = 3 }, {} }) do
			local Module = categories(info, "/Applications/A.app")
			helpers.assert_eq(Module.get_native_app_category("A"), "metrics_apps.general_category")
			helpers.assert_eq(Module.get_native_app_category("A"), "metrics_apps.general_category")
		end
		helpers.assert_eq(categories(nil, "/A.app").get_native_app_category("A"), "metrics_apps.general_category")
		helpers.assert_eq(categories({}, nil).get_native_app_category("A"), "metrics_apps.general_category")
		helpers.assert_eq(categories({}, "/A.app").get_native_app_category(7), "metrics_apps.general_category")
	end)
end)
