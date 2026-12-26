--- tests/unit/metrics/engine/privacy/test_purge_erases_bytes.lua

--- ==============================================================================
--- MODULE: A Purge Erases The Bytes
--- DESCRIPTION:
--- After a purge the purged word is in no byte of the store: under the settings
--- the writer opens its connection with, SQLite overwrites what it deletes. A
--- real SQLite runs those settings, the shipped schema and the purge triggers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.writer_fixture")
local Paths = require("core.fs.engine.paths")
local quote = require("core.text.engine.utils_core").shell_quote

local WORD = "qzjwkvpurged"

local PYTHON = [[
import sqlite3, sys
path, settings, schema, media, triggers, word = sys.argv[1:]
db = sqlite3.connect(path, isolation_level=None)
db.executescript(settings)
db.executescript(open(schema, encoding="utf-8").read())
db.executescript(open(media, encoding="utf-8").read())
db.executescript(open(triggers, encoding="utf-8").read())
def insert(table, row):
    columns = db.execute("PRAGMA table_info(%s)" % table).fetchall()
    for column in columns:
        name, kind, needed, default = column[1], column[2], column[3], column[4]
        if needed and default is None and name not in row:
            row[name] = 0 if kind == "INTEGER" else "x"
    names = ",".join(row)
    db.execute("INSERT INTO %s(%s) VALUES(%s)" % (table, names, ",".join("?" * len(row))), list(row.values()))
insert("events_typing", {"device_id": "d", "id": 1, "ts": "2026-03-04 10:00:00.000", "date": "2026-03-04",
    "app": "Editor", "text": (word + " ") * 400})
insert("events_system", {"device_id": "d", "id": 2, "ts": "2026-03-05 10:00:00.000", "date": "2026-03-05",
    "action": "metrics_purge", "metadata_json": '{"utc":"2026-03-05 10:00:00.000"}'})
left = db.execute("SELECT COUNT(*) FROM events_typing").fetchone()[0]
db.close()
print(left, open(path, "rb").read().count(word.encode()))
]]

--- The settings statements the writer runs on the connection it opens.
local function opening_settings()
	local pragmas = {}
	World.run({}, function(writer, world)
		assert(writer.open_db() == true, "the writer must open over a scripted database")
		for _, sql in ipairs(world.sql) do
			if sql:find("^PRAGMA [%w_]+%s*=") then pragmas[#pragmas + 1] = sql end
		end
	end)
	return table.concat(pragmas, "\n")
end

-- An older store: the context row holds typed words, long enough to take pages
-- of its own, which a rewrite frees
local OLD_STORE = [[
import sqlite3, sys
path, settings, word = sys.argv[1:]
db = sqlite3.connect(path, isolation_level=None)
db.execute("CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)")
db.execute("INSERT INTO meta VALUES('ngram_ctx_json', ?)", ('{"Editor":{"cur_word":"' + (word + " ") * 2000 + '"}}',))
db.close()
db = sqlite3.connect(path, isolation_level=None)
db.executescript(settings)
db.close()
print(open(path, "rb").read().count(word.encode()))
]]

--- The statements a start runs to rewrite such a row.
local function rewrite_statements()
	local written = {}
	helpers.with_fresh_modules({ "metrics.adapters.saved_context" }, function()
		local saved_context = helpers.load_with_stubs("metrics.adapters.saved_context")
		local db = {}
		function db:nrows()
			local done = false
			return function()
				if not done then done = true; return { value = '{"Editor":{"cur_word":"' .. WORD .. '"}}' } end
			end
		end
		function db:exec(sql) written[#written + 1] = sql; return 0 end
		assert(saved_context.scrub_all(db, {}), "the scripted row must be rewritten")
	end)
	return table.concat(written, "\n")
end

--- Runs a Python program and answers everything it printed.
local function python(program, arguments)
	local parts = { "python3 -c " .. quote(program) }
	for _, argument in ipairs(arguments) do parts[#parts + 1] = quote(argument) end
	local pipe = assert(io.popen(table.concat(parts, " ") .. " 2>&1"))
	local output = pipe:read("*a")
	pipe:close()
	return output
end

helpers.describe("the rewrite of an older store", function()
	helpers.it("leaves no byte of the words its context row held", function()
		local path = os.tmpname()
		os.remove(path)
		local output = python(OLD_STORE, { path, rewrite_statements(), WORD })
		os.remove(path)
		helpers.assert_eq(output, "0\n", "occurrences of the word in the file")
	end)
end)

helpers.describe("a purge of the history", function()
	helpers.it("leaves no byte of a purged word in the store", function()
		local path = os.tmpname()
		os.remove(path)
		local output = python(PYTHON, { path, opening_settings(), Paths.shared("metrics/data/db/schema.sql"),
			Paths.shared("metrics/data/db/media_schema.sql"), Paths.shared("metrics/data/db/purge_schema.sql"), WORD })
		os.remove(path)
		helpers.assert_eq(output, "0 0\n", "rows left, then occurrences of the word in the file")
	end)
end)
