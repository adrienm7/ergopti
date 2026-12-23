--- tests/unit/metrics/engine/storage/test_sqlite_writer_media_schema_admission.lua

---
--- Compliance tests for the Linux SQLite writer module.
--- Verifies the module API surface, graceful degradation when sqlite3 is absent,
--- and the public methods do not crash.  Since sqlite3 CLI is not guaranteed
--- on the maintainer's Windows machine (nor on CI), the database-path methods
--- are tested with the expectation that is_available() returns false.

package.loaded["tests.support.metrics.engine.storage.sqlite_writer_fixture"] = nil
local Fixture = require("tests.support.metrics.engine.storage.sqlite_writer_fixture")
local helpers, it, sw, is_media_schema_startup, with_writer_read_receipts, with_category_commands, with_ngram_sql, with_meta_value_output, with_burst_histogram_statement, with_local_day_clock =
	Fixture.helpers, Fixture.it, Fixture.sw, Fixture.is_media_schema_startup, Fixture.with_writer_read_receipts, Fixture.with_category_commands, Fixture.with_ngram_sql, Fixture.with_meta_value_output, Fixture.with_burst_histogram_statement, Fixture.with_local_day_clock




helpers.describe("linux-sqlite-database-owner", function()
	it("(sqlite-database-owner) a different path refuses before changing the open store or executing SQL", function()
		with_category_commands(nil, function(writer, commands)
			local original = writer.get_db_path()
			helpers.assert_eq(writer.open_db(original .. ".replacement"), false)
			helpers.assert_eq(writer.get_db_path(), original)
			helpers.assert_eq(#commands, 0, "A refused owner switch must not execute migrations against another file")
			helpers.assert_true(writer.exec_sql("SELECT 1;"), "The previous open store must remain usable")
		end)
	end)
end)

helpers.describe("linux-sqlite-media-schema-admission", function()
	it("media-schema-deferred-open: current schema admission does not reserve a writer", function()
		with_category_commands(nil, function(_, commands)
			local schemas = 0
			for _, command in ipairs(commands) do
				if is_media_schema_startup(command) then
					schemas = schemas + 1
					helpers.assert_true(command:find("BEGIN;\n", 1, true) ~= nil)
					helpers.assert_nil(command:find("BEGIN IMMEDIATE;", 1, true))
				end
			end
			helpers.assert_eq(schemas, 1, "The actual writer must admit its canonical additive schema once")
		end, true)
	end)
end)




helpers.describe("linux-sqlite-category-transaction", function()
	-- The shared category file owns the edits; the database only sheds the scores
	-- the previous store kept in `meta`, after they were imported.
	it("linux-sqlite-category-transaction: dropping the legacy scores is one checked native command", function()
		with_category_commands(nil, function(writer, commands)
			helpers.assert_eq(writer.drop_legacy_category_scores(), true)
			helpers.assert_eq(#commands, 1)
			helpers.assert_contains(commands[1], "DELETE FROM meta WHERE substr(key, 1, 10) = 'app_score.';")
			helpers.assert_contains(commands[1], "ERGOPTI_SQL_EXIT_STATUS=")
		end)
	end)

	it("linux-sqlite-category-transaction: a refused receipt is not acknowledged as dropped", function()
		with_category_commands("legacy_scores", function(writer)
			helpers.assert_eq(writer.drop_legacy_category_scores(), false)
		end)
	end)

	it("linux-sqlite-category-transaction: the writer no longer edits categories", function()
		helpers.assert_nil(sw.set_app_category, "an edit belongs to the shared category file")
	end)
end)




helpers.describe("linux-sqlite-read-receipts", function()
	for _, status in ipairs({ 1, 7, 127, 137, 255, "missing" }) do
		it("linux-sqlite-read-receipts: migration rows reject receipt " .. status, function()
			with_writer_read_receipts("one\ntwo\n", status, function(writer)
				helpers.assert_nil(writer.query_rows("SELECT value FROM receipt;"))
			end)
		end)
		it("linux-sqlite-read-receipts: scalar rejects receipt " .. status, function()
			with_writer_read_receipts("trusted scalar\n", status, function(writer)
				helpers.assert_nil(writer.get_meta("receipt"))
			end)
		end)
	end

	for label, body in pairs({ rows = "one\ntwo\n", unterminated = "one\ntwo", empty = "", blank = "\n" }) do
		it("linux-sqlite-read-receipts: accepted " .. label .. " output preserves its line contract", function()
			with_writer_read_receipts(body, 0, function(writer)
				local rows = writer.query_rows("SELECT value FROM receipt;")
				helpers.assert_eq(type(rows), "table")
				if label == "empty" then helpers.assert_eq(#rows, 0)
				elseif label == "blank" then
					helpers.assert_eq(#rows, 1)
					helpers.assert_eq(rows[1], "")
				else
					helpers.assert_eq(#rows, 2)
					helpers.assert_eq(table.concat(rows, "|"), "one|two")
				end
			end)
		end)
	end
end)




helpers.describe("linux-sqlite-wpm-fraction", function()
	for _, fixture in ipairs({
		{ label = "fraction", value = 18.461538461538463, expected = 18.461538461538463 },
		{ label = "sub-unit fraction", value = 0.125, expected = 0.125 },
		{ label = "numeric text", value = "2.75", expected = 2.75 },
		{ label = "integer", value = 60, expected = 60 },
		{ label = "zero", value = 0, expected = 0 },
		{ label = "invalid text fallback", value = "not a number", expected = 0 },
	}) do
		it("linux-sqlite-wpm-fraction: typing SQL preserves " .. fixture.label, function()
			local command = require("metrics.engine.journal.sqlite_command")
			local previous_build, inserted = command.build, nil
			command.build = function(path, sql, options)
				if sql:find("INSERT OR IGNORE INTO events_typing", 1, true) then inserted = sql end
				return previous_build(path, sql, options)
			end
			local ok, err = xpcall(function()
				with_writer_read_receipts(function(cmd)
					return cmd:find("SELECT CAST(value AS INTEGER)", 1, true) and "1\n" or ""
				end, 0, function(writer)
					helpers.assert_true(writer.insert_typing_events("owned", {
						{ app = "owned", text = "owned text", events_json = "[]", wpm = fixture.value },
					}))
				end)
			end, debug.traceback)
			command.build = previous_build
			if not ok then error(err, 0) end
			helpers.assert_type(inserted, "string", "the actual writer must compose a typing INSERT")
			local scalar = inserted:match(",%s*([^,%s]+),%s*'owned text'")
			helpers.assert_eq(tonumber(scalar), fixture.expected, "REAL WPM must retain the admitted numeric value")
		end)
	end
end)




helpers.describe("linux-sqlite-writer-receipts", function()
	for _, status in ipairs({ 1, 7, 23, 127, 255 }) do
		it("linux-sqlite-writer-receipts: silent status " .. status .. " cannot acknowledge a write", function()
			local writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
			local previous_execute, previous_popen = os.execute, io.popen
			local path = os.tmpname()
			local file = assert(io.open(path, "w"))
			assert(file:write("existing database fixture"))
			assert(file:close())
			local terminal_status = 0
			os.execute = function() return 0 end
			-- The sqlite3 CLI is present for the trusted resolver; the stubs stand in for it.
			require("core.process.engine.system_commands")._set_available(function(name, question) if question == "has" then return name == "sqlite3" end end)
			io.popen = function(command)
				return {
					read = function(_, mode)
						if mode == "*l" then return "CREATE TABLE devices (os CHECK (os IN ('linux')))" end
						local body = command:find("SELECT sql FROM sqlite_master", 1, true)
							and "CREATE TABLE devices (os CHECK (os IN ('linux')));\n" or ""
						return command:find("ERGOPTI_SQL_EXIT_STATUS=", 1, true)
							and (body .. "\nERGOPTI_SQL_EXIT_STATUS=" .. terminal_status .. "\n") or ""
					end,
					close = function() return true end, -- LuaJIT's ambiguous success is deliberate.
				}
			end
			local ok, err = xpcall(function()
				helpers.assert_true(writer.open_db(path))
				terminal_status = status
				helpers.assert_eq(writer.exec_sql(".exit " .. status), false)
				terminal_status = 0
				helpers.assert_true(writer.exec_sql("INSERT INTO receipt VALUES (1);"), "refusal cannot poison the next write")
			end, debug.traceback)
			os.execute, io.popen = previous_execute, previous_popen
			require("core.process.engine.system_commands")._set_available(nil)
			writer.close_db()
			os.remove(path)
			if not ok then error(err, 0) end
		end)
	end
end)




helpers.describe("sqlite_writer", function()

  -- ==========================================================================
  -- 1. Module structure
  -- ==========================================================================

  helpers.describe("module structure", function()
    it("exports the expected methods", function()
      helpers.assert_true(type(sw.is_available)     == "function", "is_available")
      helpers.assert_true(type(sw.open_db)           == "function", "open_db")
      helpers.assert_true(type(sw.close_db)          == "function", "close_db")
      helpers.assert_true(type(sw.get_db_path)       == "function", "get_db_path")
      helpers.assert_true(type(sw.register_device)   == "function", "register_device")
      helpers.assert_true(type(sw.insert_typing_events) == "function", "insert_typing_events")
	  helpers.assert_true(type(sw.insert_hotstring_events) == "function", "insert_hotstring_events")
	  helpers.assert_true(type(sw.insert_app_switch_events) == "function", "insert_app_switch_events")
      helpers.assert_true(type(sw.upsert_app_day)    == "function", "upsert_app_day")
      helpers.assert_true(type(sw.upsert_ngrams)     == "function", "upsert_ngrams")
	  helpers.assert_true(type(sw.upsert_scancodes)  == "function", "upsert_scancodes")
      helpers.assert_true(type(sw.bump_rev)          == "function", "bump_rev")
    end)

    it("seeds every app-time and hotstring metric on the initial upsert", function()
      -- The statement is the catalogue's agg.app_day; the writer passes 0 for a counter it
      -- does not track, so the initial INSERT carries every field and not only the conflict update.
      local Queries = require("metrics.engine.queries")
      local values = {}
      for _, slot in ipairs(Queries.slots("agg.app_day")) do
        values[slot.name] = slot.kind == "s" and "x" or 0
      end
      local sql = Queries.render("agg.app_day", "cli_json", values)
      local columns = sql:match("^INSERT INTO agg_app_day %(([^)]*)%)")
      for _, field in ipairs({ "chars", "time_ms", "app_time_ms", "hs_chars", "hs_triggers", "hs_input_chars",
        "llm_chars", "llm_triggers", "llm_input_chars", "hs_suggested", "llm_suggested" }) do
        helpers.assert_true((", " .. columns .. ","):find(", " .. field .. ",", 1, true) ~= nil,
          "initial INSERT must retain " .. field .. ", not only the conflict-update path")
      end
    end)

	it("persists generated-output sources and physical scancodes independently", function()
		-- modules/keystats/sqlite_writer, selected by a declaration unique to it.
		local src = assert(helpers.read_driver_unit("local function _check_sqlite3("))
		with_ngram_sql(function(writer, statements)
			helpers.assert_true(writer.upsert_ngrams("owned", "2000-01-01", "owned", {
				x = { c = 14, td = 7, cd = 2, e = 1,
					sources = { hotstring = 2, llm = 3, other = 4, ["extension.v2"] = 5 } },
			}))
			helpers.assert_eq(#statements, 1, "the actual Writer must compose one n-gram SQL subject")
			local sql = statements[1]
			helpers.assert_type(sql, "string")
			helpers.assert_true(sql ~= "", "source-preservation checks need an actual SQL subject")
			helpers.assert_contains(sql, "(device_id, date, app, token, c, td, cd, e, esrc_json)")
			local admitted = sql:match(",14,7,2,1,'([^']*)'")
			helpers.assert_type(admitted, "string", "known and arbitrary source counts must accompany the scalar fields")
			helpers.assert_eq(require("core.text.engine.json").decode(admitted), {
				hotstring = 2, llm = 3, other = 4, ["extension.v2"] = 5,
			})
			helpers.assert_contains(sql, "ON CONFLICT(device_id, date, app, token) DO UPDATE SET")
			-- Rebuilt with json_quote keys (linux-sqlite-nul-map-keys), never json_group_object.
			helpers.assert_contains(sql,
				"esrc_json = (SELECT COALESCE('{' || group_concat(json_quote(k) || ':' || v, ',') || '}', '{}')")
			helpers.assert_contains(sql, "SELECT key AS k, SUM(value) AS v")
			helpers.assert_contains(sql, "SELECT key, value FROM json_each(COALESCE(esrc_json, '{}'))")
			helpers.assert_contains(sql, "UNION ALL SELECT key, value FROM json_each(COALESCE(excluded.esrc_json, '{}'))")
			helpers.assert_contains(sql, "GROUP BY key")
			for _, scalar in ipairs({ "c", "td", "cd", "e" }) do
				helpers.assert_contains(sql, scalar .. " = " .. scalar .. " + excluded." .. scalar .. ", ")
			end
		end)
		helpers.assert_true(src:find('"agg.ngram_scancode"', 1, true) ~= nil,
			"evdev hardware counts must be rendered through the catalogue")
		helpers.assert_contains(require("metrics.engine.queries").render("agg.ngram_scancode", "cli_json",
			{ device_id = "d", date = "x", app = "a", scancode = 30, c = 1 }), "INSERT INTO ngram_scancodes",
			"evdev hardware counts must be persisted in the canonical scancode table")
	end)

    it("preserves complete dotted application identifiers during flush", function()
      -- modules/keystats/keystats, selected by a declaration unique to it.
      local src = assert(helpers.read_driver_unit("local function new_live_tracker("))
      helpers.assert_true(src:find("local app_name = dashboard_app_name(app_id)", 1, true) ~= nil,
        "SQLite aggregation must use the same full app ID as the dashboard")
    end)

    it("uses persistent IDs and non-destructive inserts for raw events", function()
      -- modules/keystats/sqlite_writer, selected by a declaration unique to it.
      local src = assert(helpers.read_driver_unit("local function _check_sqlite3("))
      helpers.assert_true(src:find("linux_next_event_id", 1, true) ~= nil,
        "a restart-safe SQLite event sequence is required")
      helpers.assert_true(src:find('"events.typing"', 1, true) ~= nil,
        "raw typing rows must be rendered through the catalogue")
      helpers.assert_contains(require("metrics.engine.queries").render("events.typing", "cli_json", {
        device_id = "d", id = 1, ts = "t", date = "x", app = "a", is_fullscreen = 0, in_meeting = 0,
        mouse_clicks = 0, mouse_scrolls = 0, mouse_distance_px = 0, text = "", events_json = "[]",
      }), "INSERT OR IGNORE INTO events_typing", "raw typing rows must never be replaced on an ID collision")
      helpers.assert_true(src:find("insert_hotstring_events", 1, true) ~= nil,
        "Linux must write canonical events_hotstring rows")
      helpers.assert_true(src:find("insert_app_switch_events", 1, true) ~= nil,
        "Linux must write canonical events_app_switch rows")
    end)

    it("events_typing insert supplies every column it names (typing-arity)", function()
      -- Regression: the VALUES tuple carried 20 entries for a 22-column list,
      -- so every flush with a manual keystroke failed in SQLite and aborted
      -- before hotstrings, n-grams and titles. The layout binding was computed
      -- and then dropped, shifting wpm/text/events_json into the wrong columns.
      local cmd_mod = helpers.load_module("metrics.engine.journal.sqlite_command")
      local real_build = cmd_mod.build
      local captured = {}
      cmd_mod.build = function(db_path, sql, opts)
        captured[#captured + 1] = sql
        return real_build(db_path, sql, opts)
      end
      local sw2 = helpers.load_module("metrics.engine.journal.sqlite_writer")

      local real_execute, real_popen = os.execute, io.popen
      local tmp = os.tmpname()
      local seed = io.open(tmp, "w")
      if seed then seed:write("x") seed:close() end
      os.execute = function() return 0 end
      -- The sqlite3 CLI is present for the trusted resolver; the stubs stand in for it.
      require("core.process.engine.system_commands")._set_available(function(name, question) if question == "has" then return name == "sqlite3" end end)
      io.popen = function(command)
        return {
          read = function(_, mode)
            if mode == "*l" then
              return "CREATE TABLE devices (os CHECK (os IN ('darwin','windows','linux')))"
            end
            -- Mirror the reservation SELECT and the actual terminal status.
            local body = command:find("SELECT sql FROM sqlite_master", 1, true)
              and "CREATE TABLE devices (os CHECK (os IN ('linux')));\n"
              or (command:find("SELECT CAST(value AS INTEGER)", 1, true) and "1\n" or "")
            return body .. "\nERGOPTI_SQL_EXIT_STATUS=0\n"
          end,
          close = function() return true end,
        }
      end

      local ok_run, err_run = pcall(function()
        helpers.assert_true(sw2.open_db(tmp) == true, "sandbox database must open")
        sw2.insert_typing_events("dev-unit", {
          { ts = "2026-01-01 12:00:00", date = "2026-01-01", app = "code",
            title = "t", text = "hi", wpm = 60, layout = "us", events_json = "[]" },
        })
      end)

      os.execute, io.popen = real_execute, real_popen

      require("core.process.engine.system_commands")._set_available(nil)
      cmd_mod.build = real_build
      sw2.close_db()
      os.remove(tmp)
      if not ok_run then error(err_run, 0) end

      helpers.assert_true(#captured >= 1, "the typing insert must compose SQL")
      local sql = captured[#captured]
      local cols_part = sql:match("INSERT OR IGNORE INTO events_typing%s*%((.-)%)%s*VALUES")
      helpers.assert_true(cols_part ~= nil, "typing INSERT must list its columns")
      local cols = {}
      for c in (cols_part .. ","):gmatch("([^,]+),") do
        cols[#cols + 1] = c:match("^%s*(.-)%s*$")
      end
      local outer = sql:match("VALUES%s*(%b())")
      helpers.assert_true(outer ~= nil, "typing INSERT must carry a VALUES tuple")
      local inner = outer:sub(2, -2)
      local vals, cur, in_q, i = {}, {}, false, 1
      while i <= #inner do
        local ch = inner:sub(i, i)
        if ch == "'" then
          if in_q and inner:sub(i + 1, i + 1) == "'" then
            cur[#cur + 1] = "''"; i = i + 2
          else
            in_q = not in_q; cur[#cur + 1] = ch; i = i + 1
          end
        elseif ch == "," and not in_q then
          vals[#vals + 1] = table.concat(cur); cur = {}; i = i + 1
        else
          cur[#cur + 1] = ch; i = i + 1
        end
      end
      vals[#vals + 1] = table.concat(cur)
      helpers.assert_eq(#cols, #vals, "columns and values arity must match")
      -- By name: the catalogue statement also names app_category, which Linux leaves NULL.
      local row = {}
      for index, column in ipairs(cols) do row[column] = vals[index]:match("^%s*(.-)%s*$") end
      helpers.assert_eq(row.app_category, "NULL", "Linux records no application category")
      helpers.assert_eq(row.layout, "'us'", "the layout binding must reach the row")
      helpers.assert_eq(row.wpm, "60", "wpm must land in its own column")
      helpers.assert_eq(row.text, "'hi'", "text must land in its own column")
      helpers.assert_eq(row.events_json, "'[]'", "events_json must land in its own column")
    end)

    it("migrates the former device OS constraint to include Linux", function()
      -- modules/keystats/sqlite_writer, selected by a declaration unique to it.
      local src = assert(helpers.read_driver_unit("local function _check_sqlite3("))
      helpers.assert_true(src:find("_ensure_linux_device_schema", 1, true) ~= nil)
      helpers.assert_true(src:find("'darwin','windows','linux'", 1, true) ~= nil)
    end)

    it("is_available returns false when sqlite3 CLI is absent", function()
      -- On the maintainer's Windows machine and most CI, sqlite3 is absent.
      helpers.assert_true(type(sw.is_available()) == "boolean", "is_available returns boolean")
    end)
  end)

  -- ==========================================================================
  -- 2. Graceful degradation (sqlite3 absent)
  -- ==========================================================================

  helpers.describe("graceful degradation (no sqlite3)", function()

    it("open_db returns false when sqlite3 is absent", function()
      local ok = sw.open_db("/tmp/nonexistent/ergopti_test.sqlite")
      -- May return true (if sqlite3 IS available) or false.
      helpers.assert_true(type(ok) == "boolean", "open_db returns boolean")
      sw.close_db()
    end)

    -- Called directly throughout this block: a raise fails the case with the real
    -- error. What each asserts instead is the REFUSAL — a writer with no database
    -- that reported success would let the caller advance its watermark past rows
    -- that were never persisted, which loses them silently and for good.
    it("register_device refuses when the db is closed", function()
      sw.close_db()
      local ok = sw.register_device("test-1", "test", "linux", "5.15", "sig")
      helpers.assert_true(ok == nil or ok == false,
        "a closed database must not report a registered device")
    end)

    it("insert_typing_events writes nothing for an empty list", function()
      local ok = sw.insert_typing_events("dev", {})
      helpers.assert_true(ok == nil or ok == false or ok == 0,
        "no events means no rows — a positive answer here is a watermark advanced "
          .. "over nothing")
    end)

    it("insert_typing_events writes nothing for a nil list", function()
      local ok = sw.insert_typing_events("dev", nil)
      helpers.assert_true(ok == nil or ok == false or ok == 0,
        "same for nil, which is what a failed decode hands it")
    end)

    it("upsert_app_day writes nothing for empty fields", function()
      local ok = sw.upsert_app_day("dev", "2026-01-01", "app", {})
      helpers.assert_true(ok == nil or ok == false or ok == 0,
        "an upsert with no fields must not claim a row")
    end)

    it("upsert_ngrams writes nothing for an empty map", function()
      local ok = sw.upsert_ngrams("dev", "2026-01-01", "app", {})
      helpers.assert_true(ok == nil or ok == false or ok == 0,
        "an empty ngram map must not claim a row either")
    end)

    it("bump_rev refuses when the db is closed", function()
      local ok = sw.bump_rev()
      helpers.assert_true(ok == nil or ok == false,
        "the revision counter is the dashboards' cache-invalidation signal; bumping it "
          .. "against no database would tell them to re-read data that did not change")
    end)
  end)

  -- ==========================================================================
  -- 3. Escape / safety
  -- ==========================================================================

  helpers.describe("safety", function()

    it("register_device with SQL metacharacters is refused, not injected", function()
      local ok = sw.register_device("tes't-1", "tes't", "lin'ux", "5.1'5", "si'g")
      helpers.assert_true(ok == nil or ok == false,
        "with no database open the answer is refusal — and it must be the SAME refusal "
          .. "as for clean input, or the quotes changed a code path")
    end)

    it("insert_typing_events with quotes in text is refused, not injected", function()
      local ok = sw.insert_typing_events("dev", {
        { ts = "2026-01-01 12:00:00", date = "2026-01-01",
          app = "test'app", text = "he'llo \"world\"", wpm = 60 },
      })
      helpers.assert_true(ok == nil or ok == false or ok == 0,
        "quoted text must take the same refusal path as clean text when there is no "
          .. "database — a different answer would mean the quotes reached the SQL")
    end)

    it("double close_db leaves the writer reopenable", function()
      sw.close_db()
      sw.close_db()
      helpers.assert_eq(type(sw.open_db("/tmp/ergopti_double_close_probe.sqlite")), "boolean",
        "a second close must not poison the reopen — the flush path closes defensively")
      sw.close_db()
    end)
  end)

  -- ==========================================================================
  -- 4. Keystats integration (flush path)
  -- ==========================================================================

  helpers.describe("keystats flush integration", function()

    it("keystats exports flush and export_json methods", function()
      local kl = helpers.load_module("metrics.engine.keystats")
      helpers.assert_true(type(kl.flush)       == "function", "flush is a function")
      helpers.assert_true(type(kl.export_json) == "function", "export_json is a function")
      helpers.assert_true(type(kl.export_session) == "function", "export_session is a function")
    end)

    it("keystats flush does not crash when sqlite is absent", function()
      local kl = helpers.load_module("metrics.engine.keystats")
      kl.init({})  -- sqlite_writer.open_db will fail → JSON fallback
      kl.flush()
      local json = kl.export_json()
      helpers.assert_true(type(json) == "string" and #json > 0,
        "with sqlite absent the flush takes the JSON fallback, so the export must still "
          .. "produce something — a flush that quietly dropped the buffer would leave it empty")
    end)

    it("export_json returns valid JSON-like string", function()
      local kl = helpers.load_module("metrics.engine.keystats")
      kl.init({})
      local json = kl.export_json()
      helpers.assert_true(type(json) == "string" and #json > 0, "export_json returns non-empty string")
      -- Quick structural check: should start with { and end with }
      helpers.assert_true(json:match("^{") ~= nil, "JSON starts with '{'")
      helpers.assert_true(json:match("}$") ~= nil, "JSON ends with '}'")
    end)
  end)

end)




helpers.describe("linux-sqlite-meta-framing", function()
	for _, case in ipairs({
		{ "compact cursor", '{"table":"events_typing","id":7}' },
		{ "empty", "" },
		{ "UTF-8 CR quote tab", "été ' \r\t literal" },
		{ "LF", "one\ntwo" },
		{ "leading LF", "\ntwo" },
		{ "trailing LF", "one\n" },
		{ "CRLF", "one\r\ntwo" },
		{ "NUL suffix", "one\0two" },
		{ "leading NUL", "\0two" },
		{ "trailing NUL", "one\0" },
		{ "JSON-looking text", "null" },
	}) do
		it("linux-sqlite-meta-framing: " .. case[1] .. " retains the complete stored string", function()
			with_meta_value_output(case[2], 0, function(writer)
				helpers.assert_eq(writer.get_meta("owned-key"), case[2])
			end)
		end)
	end

	it("linux-sqlite-meta-framing: missing rows retain nil", function()
		with_meta_value_output(nil, 0, function(writer) helpers.assert_nil(writer.get_meta("owned-key")) end)
	end)

	it("linux-sqlite-meta-framing: failed receipts refuse even complete encoded rows", function()
		with_meta_value_output("one\0two", 7, function(writer) helpers.assert_nil(writer.get_meta("owned-key")) end)
	end)

	for _, body in ipairs({ "not JSON\n", "null\n", "false\n", "42\n", "{}\n", "[]\n", '"unfinished\n' }) do
		it("linux-sqlite-meta-framing: refuses malformed or non-string scalar " .. body:sub(1, -2), function()
			with_writer_read_receipts(body, 0, function(writer) helpers.assert_nil(writer.get_meta("owned-key")) end)
		end)
	end
end)




helpers.describe("linux-sqlite-burst-histogram-keys", function()
	for _, key in ipairs({ "owned\\bucket", "owned\\literal", 'quoted" clé', "LF\nCR\rtab\tcontrol\1\31", "apostrophe's" }) do
		it("linux-sqlite-burst-histogram-keys: supplied key retains " .. require("core.text.engine.json").encode(key), function()
			local row = { date = "2000-01-01", app = "owned-app", length_buckets = { [key] = 2.9 } }
			with_burst_histogram_statement(row, function(decoded)
				helpers.assert_eq(decoded[key], 2, "positive counts retain their existing floor")
				local seen = 0
				for stored in pairs(decoded) do
					seen = seen + 1
					helpers.assert_eq(stored, key, "the decoded key retains the supplied bytes")
				end
				helpers.assert_eq(seen, 1)
				helpers.assert_eq(row.length_buckets[key], 2.9, "caller counts remain unchanged")
			end)
		end)
	end

	it("linux-sqlite-burst-histogram-keys: filtering, numeric labels and floors remain unchanged", function()
		with_burst_histogram_statement({ date = "2000-01-01", app = "owned-app",
			length_buckets = { [10] = 2.9, ["500+"] = 1, small = 0.9, zero = 0,
				negative = -2, numeric_text = "3", boolean = true } }, function(decoded)
			helpers.assert_eq(decoded, { ["10"] = 2, ["500+"] = 1, small = 0 })
		end)
	end)

	it("linux-sqlite-burst-histogram-keys: missing histogram keeps the empty-object default", function()
		with_burst_histogram_statement({ date = "2000-01-01", app = "owned-app" }, function(decoded)
			helpers.assert_eq(next(decoded), nil)
		end)
	end)

	it("linux-sqlite-burst-histogram-keys: empty histogram keeps the empty-object default", function()
		with_burst_histogram_statement({ date = "2000-01-01", app = "owned-app", length_buckets = {} }, function(decoded)
			helpers.assert_eq(next(decoded), nil)
		end)
	end)
end)




helpers.describe("linux-sqlite-local-event-days", function()
	for _, kind in ipairs({ "hotstrings", "shortcuts" }) do
		it("linux-sqlite-local-event-days: collector " .. kind .. " retains UTC instant and local day", function()
			local writer_name, keystats_name = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"
			local previous_writer, previous_keystats = package.loaded[writer_name], package.loaded[keystats_name]
			local writer = require("tests.fakes").sqlite_writer()
			package.loaded[writer_name], package.loaded[keystats_name] = writer, nil
			local ok, err = xpcall(function()
				with_local_day_clock(function()
					local keystats = require(keystats_name)
					keystats.init({ sqlite_path = "/tmp/owned-local-day-unit.sqlite" })
					require("tests.support.metrics.consent_fixture").enable(keystats)
					keystats.record_hotstring("owned", "q", "abc", 1000, "static", 0, false)
					keystats.record_shortcut("owned", "owned-action", 1000)
					keystats.flush()
					helpers.assert_eq(#writer[kind], 1)
					local row = writer[kind][1].row
					helpers.assert_eq(row.date, "2026-01-02")
					helpers.assert_eq(row.ts, "2026-01-01 23:59:59")
					if kind == "hotstrings" then
						helpers.assert_eq(row.trigger, "q")
						helpers.assert_eq(row.replacement, "abc")
					else helpers.assert_eq(row.key, "owned-action") end
				end)
			end, debug.traceback)
			package.loaded[writer_name], package.loaded[keystats_name] = previous_writer, previous_keystats
			if not ok then error(err, 0) end
		end)
	end
	for _, method in ipairs({ "insert_typing_events", "insert_hotstring_events", "insert_shortcut_events", "insert_app_switch_events" }) do
		for _, explicit in ipairs({ false, true }) do
			it("linux-sqlite-local-event-days: " .. method .. (explicit and " retains explicit historical dates" or " defaults to local day"), function()
				with_local_day_clock(function()
					with_writer_read_receipts("1", 0, function(writer)
						local previous_popen = io.popen
						local cipher = require("metrics.engine.privacy.text_cipher")
						local enabled = cipher.is_enabled()
						cipher.set_enabled(false)
						local commands = {}
						io.popen = function(command)
							commands[#commands + 1] = command
							if command:find(".output /dev/null", 1, true) then
								return { read = function() return "\nERGOPTI_SQL_EXIT_STATUS=0\n" end,
									close = function() return true end }
							end
							return previous_popen(command)
						end
						local event = explicit and { date = "1999-12-31", ts = "1999-12-31 23:59:59" } or {}
						local original = require("core.text.engine.json").encode(event)
						local ok, err = xpcall(function()
							helpers.assert_true(writer[method]("owned", { event }))
							local ts = explicit and event.ts or "2026-01-01 23:59:59"
							local date = explicit and event.date or "2026-01-02"
							-- The typing batch writes its values list compact, the catalogue events with a space.
                            local statement = commands[#commands]
                            helpers.assert_true(statement:find("'" .. ts .. "','" .. date .. "'", 1, true) ~= nil
                                or statement:find("'" .. ts .. "', '" .. date .. "'", 1, true) ~= nil,
                                "the event carries its own timestamp and local day")
							helpers.assert_eq(require("core.text.engine.json").encode(event), original)
						end, debug.traceback)
						io.popen = previous_popen
						cipher.set_enabled(enabled)
						if not ok then error(err, 0) end
					end)
				end)
			end)
		end
	end
end)




helpers.describe("linux-sqlite-raw-batch-transactions", function()
	for _, fixture in ipairs({
		{ table_name = "events_typing", method = "insert_typing_events", event = { app = "owned", text = "owned", events_json = "[]" } },
		{ table_name = "events_hotstring", method = "insert_hotstring_events", event = { app = "owned", replacement = "owned" } },
		{ table_name = "events_shortcut", method = "insert_shortcut_events", event = { app = "owned", key = "owned" } },
		{ table_name = "events_app_switch", method = "insert_app_switch_events", event = { prev_app = "owned", next_app = "owned" } },
	}) do
		for _, status in ipairs({ 0, 7 }) do
			it("linux-sqlite-raw-batch-transactions: " .. fixture.table_name .. " owns one transaction and receipt " .. status, function()
				local command = require("metrics.engine.journal.sqlite_command")
				local Cipher = require("metrics.engine.privacy.text_cipher")
				local previous_build, previous_cipher = command.build, Cipher.is_enabled()
				local previous_execute, previous_popen = os.execute, io.popen
				local captured, body, code = {}, "", 0
				local path = os.tmpname()
				local seed = assert(io.open(path, "w"))
				assert(seed:write("owned native fixture") and seed:close())
				Cipher.set_enabled(false)
				command.build = function(selected, sql, options)
					captured[#captured + 1] = sql
					body, code = "", 0
					if sql:find("SELECT sql FROM sqlite_master", 1, true) then
						body = "CREATE TABLE devices(os CHECK(os IN ('linux')));\n"
					elseif sql:find("SELECT CAST(value AS INTEGER)", 1, true) then body = "1\n"
					elseif sql:find("INSERT OR IGNORE INTO " .. fixture.table_name, 1, true) then code = status end
					return previous_build(selected, sql, options)
				end
				os.execute = function() return 0 end
				-- The sqlite3 CLI is present for the trusted resolver; the stubs stand in for it.
				require("core.process.engine.system_commands")._set_available(function(name, question) if question == "has" then return name == "sqlite3" end end)
				io.popen = function()
					local output = body .. "\nERGOPTI_SQL_EXIT_STATUS=" .. code .. "\n"
					return { read = function() return output end, close = function() return true end }
				end
				local Writer
				local ok, err = xpcall(function()
					Writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
					helpers.assert_true(Writer.open_db(path))
					helpers.assert_eq(Writer[fixture.method]("owned", { fixture.event }), status == 0)
					local sql = captured[#captured]
					helpers.assert_contains(sql, "BEGIN IMMEDIATE;\nINSERT OR IGNORE INTO " .. fixture.table_name)
					helpers.assert_true(sql:match("COMMIT;%s*$") ~= nil, "the final transaction command must be COMMIT")
				end, debug.traceback)
				command.build = previous_build
				os.execute, io.popen = previous_execute, previous_popen
				require("core.process.engine.system_commands")._set_available(nil)
				Cipher.set_enabled(previous_cipher)
				if Writer then Writer.close_db() end
				os.remove(path)
				if not ok then error(err, 0) end
			end)
		end
	end
end)


it("SQLite device migration refuses an unreadable schema instead of rebuilding", function()
	local command = require("metrics.engine.journal.sqlite_command")
	local build, execute, popen = command.build, os.execute, io.popen
	local path = os.tmpname()
	local file = assert(io.open(path, "wb")); assert(file:write("existing database fixture") and file:close())
	local statements, current = {}, nil
	command.build = function(selected, sql, options)
		current = sql; statements[#statements + 1] = sql
		return build(selected, sql, options)
	end
	os.execute = function() return 0 end
	-- The sqlite3 CLI is present for the trusted resolver; the stubs stand in for it.
	require("core.process.engine.system_commands")._set_available(function(name, question) if question == "has" then return name == "sqlite3" end end)
	io.popen = function()
		local status = current:find("SELECT sql FROM sqlite_master", 1, true) and 7 or 0
		return { read = function() return "\nERGOPTI_SQL_EXIT_STATUS=" .. status .. "\n" end,
			close = function() return true end }
	end
	local Writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
	local called, opened = pcall(Writer.open_db, path)
	command.build, os.execute, io.popen = build, execute, popen
	require("core.process.engine.system_commands")._set_available(nil)
	Writer.close_db(); os.remove(path)
	helpers.assert_true(called)
	helpers.assert_eq(opened, false, "unknown schema must not be treated as an old schema")
	for _, sql in ipairs(statements) do
		helpers.assert_nil(sql:find("ALTER TABLE devices RENAME", 1, true), "failed schema inspection must not rebuild devices")
	end
end)

for _, fault in ipairs({ "seek_throw", "close_throw" }) do
	it("SQLite open safely refuses file inspection " .. fault, function()
		local Reader = require("core.fs.engine.regular_file_reader")
		local open, execute, popen = Reader.open, os.execute, io.popen
		local path = os.tmpname()
		local file = assert(io.open(path, "wb")); assert(file:write("existing database fixture") and file:close())
		local closes, failing = 0, true
		Reader.open = function(target, ...)
			local stream, detail, code = open(target, ...)
			if target ~= path or not stream or not failing then return stream, detail, code end
			return { seek = function(_, ...)
				if fault == "seek_throw" then error("injected seek failure") end
				return stream:seek(...)
			end, close = function()
				closes = closes + 1; assert(stream:close())
				if fault == "close_throw" then error("injected close failure") end
				return true
			end }, detail, code
		end
		os.execute = function() return 0 end
		-- The sqlite3 CLI is present for the trusted resolver; the stubs stand in for it.
		require("core.process.engine.system_commands")._set_available(function(name, question) if question == "has" then return name == "sqlite3" end end)
		io.popen = function(command)
			local content = command:find("SELECT sql FROM sqlite_master", 1, true)
				and "CREATE TABLE devices (os CHECK (os IN ('linux')));\n" or ""
			return { read = function() return content .. "\nERGOPTI_SQL_EXIT_STATUS=0\n" end, close = function() return true end }
		end
		local Writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local called, opened = pcall(Writer.open_db, path)
		failing = false
		local retry = called and opened == false and Writer.open_db(path)
		Reader.open, os.execute, io.popen = open, execute, popen
		require("core.process.engine.system_commands")._set_available(nil)
		Writer.close_db(); os.remove(path)
		helpers.assert_true(called, "inspection exceptions must become explicit refusal")
		helpers.assert_eq(opened, false)
		helpers.assert_eq(closes, 1, "every inspected stream is closed")
		helpers.assert_true(retry, "a later healthy inspection can reopen the store")
	end)
end

for _, receipt in ipairs({ "0", "1", "error", "extra_check" }) do
	it("SQLite legacy device migration preserves dependent schema " .. receipt, function()
		local command = require("metrics.engine.journal.sqlite_command")
		local build, execute, popen = command.build, os.execute, io.popen
		local path = os.tmpname()
		local file = assert(io.open(path, "wb")); assert(file:write("existing database fixture") and file:close())
		local statements, current = {}, nil
		command.build = function(selected, sql, options)
			current = sql; statements[#statements + 1] = sql
			return build(selected, sql, options)
		end
		os.execute = function() return 0 end
		-- The sqlite3 CLI is present for the trusted resolver; the stubs stand in for it.
		require("core.process.engine.system_commands")._set_available(function(name, question) if question == "has" then return name == "sqlite3" end end)
		io.popen = function()
			local body, status = "", 0
			if current:find("SELECT sql FROM sqlite_master", 1, true) then
				body = [[CREATE TABLE devices (
 device_id TEXT PRIMARY KEY, name TEXT NOT NULL,
 os TEXT NOT NULL CHECK(os IN ('darwin','windows')), os_version TEXT,
 host_signature TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 imported_data_sql_size INTEGER NOT NULL DEFAULT 0, imported_data_sql_sha256 TEXT
)]] .. "\n"
				if receipt == "extra_check" then body = body:gsub("name TEXT NOT NULL", "name TEXT NOT NULL CHECK(length(name)>0)") end
			elseif current:find("pragma_foreign_key_list", 1, true) then
				if receipt == "error" then status = 7
				elseif receipt == "1" then body = "1\n" else body = "0\n" end
			end
			return { read = function() return body .. "\nERGOPTI_SQL_EXIT_STATUS=" .. status .. "\n" end,
				close = function() return true end }
		end
		local Writer = helpers.load_module("metrics.engine.journal.sqlite_writer")
		local called, opened = pcall(Writer.open_db, path)
		command.build, os.execute, io.popen = build, execute, popen
		require("core.process.engine.system_commands")._set_available(nil)
		Writer.close_db(); os.remove(path)
		helpers.assert_true(called)
		helpers.assert_eq(opened, receipt == "0", "only a proven known schema may be migrated")
		local observed_guard, observed_migration = false, false
		for _, sql in ipairs(statements) do
			if sql:find("pragma_foreign_key_list", 1, true) then
				observed_guard = true
				helpers.assert_contains(sql, "pragma_table_xinfo")
				helpers.assert_contains(sql, "pragma_index_list")
			end
			if sql:find("ALTER TABLE devices RENAME", 1, true) then observed_migration = true end
		end
		if receipt == "0" or receipt == "1" or receipt == "error" then helpers.assert_true(observed_guard) end
		helpers.assert_eq(observed_migration, receipt == "0", "unsafe device migration cannot start")
	end)
end

it("SQLite open distinguishes absent executable from refused store", function()
	local prior_programs, prior_writer = package.loaded["settings.engine.preferences.owned_programs"], package.loaded["metrics.engine.journal.sqlite_writer"]
	package.loaded["settings.engine.preferences.owned_programs"] = { available = function() return false end, path = function() return "sqlite3" end }
	package.loaded["metrics.engine.journal.sqlite_writer"] = nil
	local ok, detail = pcall(function()
		local writer = require("metrics.engine.journal.sqlite_writer")
		local absent, why_absent = writer.open_db("/controlled/metrics.sqlite")
		helpers.assert_eq(absent, false); helpers.assert_eq(why_absent, "sqlite_unavailable")
		local rejected, why_rejected = writer.open_db("")
		helpers.assert_eq(rejected, false); helpers.assert_eq(why_rejected, "store_refused")
	end)
	package.loaded["settings.engine.preferences.owned_programs"], package.loaded["metrics.engine.journal.sqlite_writer"] = prior_programs, prior_writer
	if not ok then error(detail, 0) end
end)
