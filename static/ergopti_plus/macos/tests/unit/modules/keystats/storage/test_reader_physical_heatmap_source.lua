--- tests/unit/modules/keystats/storage/test_reader_physical_heatmap_source.lua

--- ==============================================================================
--- MODULE: Regression — the physical heatmap reads physical presses only
--- DESCRIPTION:
--- The metrics window's « physical key use » heatmap drew ngram_keycodes. That
--- table also counts what the Quartz event tap saw after Karabiner remapped a
--- key: with left Command sent as Backspace, Backspace lit up although the user
--- never pressed it, and a stopped physical capture still showed a full map.
---
--- ROOT CAUSE ENCODED:
--- The reader had one keycode slot, `kc`, fed by ngram_keycodes. The physical
--- presses the admitted capture logs (events_system rows whose action is
--- physical_press) never reached the dashboard on their own. Both reads must
--- now return them separately as `kc_physical`, history and today alike, and
--- never borrow a keycode from ngram_keycodes.
--- ==============================================================================

local helpers = require("tests.helpers")

local KC_BACKSPACE = 51
local KC_LEFT_COMMAND = 55
local DAY = "2026-10-17"
local TODAY = "2026-10-18"

--- A read-only SQLite stand-in answering by the table a statement reads.
--- @param seen table Receives every statement, for the filter assertions.
--- @return table sqlite Module shaped like hs.sqlite3.
local function fake_sqlite(seen)
	local function rows_for(sql)
		if sql:find("SELECT DISTINCT date FROM ngram_keycodes", 1, true) then return { { date = DAY } } end
		if sql:find("FROM ngram_keycodes", 1, true) then
			return { { app = "Editor", keycode = KC_BACKSPACE, c = 50 } }
		end
		if sql:find("FROM events_system", 1, true) and sql:find("physical_press", 1, true) then
			return {
				{ app = "Editor", keycode = KC_LEFT_COMMAND, c = 4 },
				-- A row whose metadata lost its keycode names no key.
				{ app = "Editor", keycode = nil, c = 9 },
			}
		end
		return {}
	end
	local sqlite = { OK = 0, OPEN_READONLY = 1 }
	function sqlite.open()
		local db = {}
		function db:exec() return sqlite.OK end
		function db:close() return sqlite.OK end
		function db:nrows(sql)
			seen[#seen + 1] = sql
			local rows, index = rows_for(sql), 0
			return function() index = index + 1; return rows[index] end
		end
		return db
	end
	return sqlite
end

local function load_reader(seen)
	return helpers.load_with_stubs("modules.keystats.sqlite_reader", { sqlite3 = fake_sqlite(seen) })
end

local function physical_statement(seen)
	for _, sql in ipairs(seen) do
		if sql:find("FROM events_system", 1, true) and sql:find("physical_press", 1, true) then return sql end
	end
	return nil
end





-- ==================================
-- ==================================
-- ======= 1/ Separate Source =======
-- ==================================
-- ==================================

helpers.describe("the physical heatmap source", function()
	helpers.it("returns history physical presses apart from the remapped keycodes", function()
		local seen = {}
		local reader = load_reader(seen)
		local history, complete = reader.read_ngrams("/fake/db.sqlite", DAY, DAY, nil, { pause = function() end })
		helpers.assert_true(complete, "the history read must complete")
		helpers.assert_eq(history.kc[tostring(KC_BACKSPACE)].c, 50, "kc keeps the event tap's keycodes")
		helpers.assert_eq(history.kc_physical[tostring(KC_LEFT_COMMAND)].c, 4,
			"the physical presses must reach kc_physical")
		helpers.assert_nil(history.kc_physical[tostring(KC_BACKSPACE)],
			"a keycode only Karabiner sent must never count as a physical press")
		local count = 0
		for _ in pairs(history.kc_physical) do count = count + 1 end
		helpers.assert_eq(count, 1, "a row without a keycode names no key")
	end)

	helpers.it("returns today's physical presses per application", function()
		local seen = {}
		local reader = load_reader(seen)
		local today, complete = reader.read_today_split("/fake/db.sqlite", nil, nil, { "Editor" }, nil, TODAY)
		helpers.assert_true(complete, "the today read must complete")
		helpers.assert_eq(today.Editor.kc_physical[tostring(KC_LEFT_COMMAND)].c, 4)
		helpers.assert_nil(today.Editor.kc_physical[tostring(KC_BACKSPACE)])
		local sql = physical_statement(seen)
		helpers.assert_true(sql ~= nil, "today must read the physical presses")
		helpers.assert_true(sql:find("date >= '" .. TODAY .. "'", 1, true) ~= nil
			and sql:find("date <= '" .. TODAY .. "'", 1, true) ~= nil, "today reads only today: " .. sql)
		helpers.assert_true(sql:find("json_extract(metadata_json, '$.app') IN ('Editor','Unknown')", 1, true) ~= nil,
			"the application filter applies to the physical presses: " .. sql)
	end)
end)
